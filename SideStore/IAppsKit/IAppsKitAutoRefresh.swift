@preconcurrency import UIKit
import BackgroundTasks
import Combine
import CoreData
import UserNotifications

/// Kit owns renewal; the host only keeps the already-authorized local tunnel up.
@MainActor final class IAppsKitAutoRefresh: ObservableObject {
    static let shared = IAppsKitAutoRefresh()
    static var identifier: String { Bundle.main.bundleIdentifier! + ".renewal" }
    private let defaults = UserDefaults.standard
    private var registered = false
    private var group: RefreshGroup?
    @Published private(set) var running = false
    @Published private(set) var report: KitRenewalReport?
    @Published private(set) var requestedAfter: Date?
    @Published private(set) var schedulingUnavailable = false
    var enabled: Bool { defaults.isBackgroundRefreshEnabled }
    private var failures: Int {
        get { defaults.integer(forKey: "iapps.renewal.failures") }
        set { defaults.set(newValue, forKey: "iapps.renewal.failures") }
    }

    private init() {
        if let data = defaults.data(forKey: "iapps.renewal.report") {
            report = try? JSONDecoder().decode(KitRenewalReport.self, from: data)
        }
        if report?.outcome == .running {
            report?.outcome = .interrupted
            report?.finished = Date()
            failures += 1
            persist()
        }
    }

    func register() {
        guard !registered else { return }
        registered = true
        schedulingUnavailable = !BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.identifier, using: .main) { task in
            Task { @MainActor in self.handle(task) }
        }
        Task { await schedule() }
    }

    func setEnabled(_ value: Bool) {
        objectWillChange.send()
        defaults.isBackgroundRefreshEnabled = value
        if !value && report?.origin == .background { group?.cancel() }
        Task { await schedule() }
    }

    func schedule(afterAttempt: Bool = false) async {
        guard registered else { return }
        guard enabled else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.identifier)
            requestedAfter = nil
            persist()
            return
        }
        do {
            try await DatabaseManager.shared.start()
            let context = DatabaseManager.shared.persistentContainer.newBackgroundContext()
            let expiry = await context.perform {
                InstalledApp.fetchAppsForRefreshingAll(in: context).map(\.expirationDate).min()
            }
            let pending = await BGTaskScheduler.shared.pendingTaskRequests()
            guard enabled else {
                BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.identifier)
                requestedAfter = nil
                return
            }
            let proposed = KitRenewalPolicy.nextRequest(now: Date(), earliestExpiry: expiry, failures: failures)
            let existing = pending.first { $0.identifier == Self.identifier }?.earliestBeginDate
            // Opening Kit must not continually postpone an already queued attempt.
            let date = afterAttempt ? proposed : min(proposed, existing ?? proposed)
            let request = BGAppRefreshTaskRequest(identifier: Self.identifier)
            request.earliestBeginDate = date
            // Submit replaces the pending request for this same identifier.
            try BGTaskScheduler.shared.submit(request)
            requestedAfter = date
            schedulingUnavailable = false
            persist()
        } catch {
            requestedAfter = nil
            schedulingUnavailable = true
            persist()
        }
    }

    private func handle(_ task: BGTask) {
        let completion = KitBackgroundCompletion(task)
        // Leave a retry queued even if iOS expires this execution before cleanup.
        let retry = BGAppRefreshTaskRequest(identifier: Self.identifier)
        retry.earliestBeginDate = Date().addingTimeInterval(60 * 60)
        if enabled { try? BGTaskScheduler.shared.submit(retry) }
        let work = Task { @MainActor in
            let result = await refresh(origin: .background)
            await schedule(afterAttempt: true)
            completion.finish(result.outcome == .renewed || result.outcome == .upToDate)
        }
        let timeout = Task { @MainActor in
            do { try await Task.sleep(nanoseconds: 25_000_000_000) }
            catch { return }
            work.cancel()
            completion.finish(false)
        }
        task.expirationHandler = {
            Task { @MainActor in
                work.cancel()
                timeout.cancel()
                completion.finish(false)
            }
        }
        Task { await work.value; timeout.cancel() }
    }

    func refresh(origin: KitRenewalReport.Origin) async -> KitRenewalReport {
        let started = Date()
        // Do not replace the active attempt or claim a concurrent attempt succeeded.
        guard !running else {
            return KitRenewalReport(started: started, finished: Date(), origin: origin, outcome: .failed)
        }
        running = true
        let previousInteraction = IAppsKitCompanion.shared.interactiveConnectionAllowed
        IAppsKitCompanion.shared.interactiveConnectionAllowed = false
        report = KitRenewalReport(started: started, origin: origin, outcome: .running)
        persist()
        defer {
            running = false; group = nil
            IAppsKitCompanion.shared.interactiveConnectionAllowed = previousInteraction
        }
        func finish(_ outcome: KitRenewalReport.Outcome, renewed: Int = 0, failed: Int = 0) -> KitRenewalReport {
            let result = KitRenewalReport(started: started, finished: Date(), origin: origin,
                                         outcome: outcome, renewed: renewed, failed: failed)
            report = result
            failures = [.renewed, .upToDate].contains(outcome) ? 0 : min(6, failures + 1)
            persist()
            return result
        }
        if origin == .background && !enabled { return finish(.interrupted) }
        do {
            try Task.checkCancellation()
            try await DatabaseManager.shared.start()
            // Never launch the helper, ask for credentials, or change VPN configuration here.
            guard AuthManager.shared.hasStoredXcodeToken else {
                return finish(UIApplication.shared.isProtectedDataAvailable ? .accountRequired : .locked)
            }
            let context = DatabaseManager.shared.persistentContainer.newBackgroundContext()
            let all = await context.perform { InstalledApp.fetchAppsForRefreshingAll(in: context) }
            // An authenticated Kit must have its own installed-app record. An
            // empty/unreadable store is not evidence that all apps are current.
            guard !all.isEmpty else { return finish(.failed) }
            let before = await context.perform {
                all.filter {
                    origin == .shortcut || KitRenewalPolicy.needsRefresh(expiry: $0.expirationDate, refreshed: $0.refreshedDate, now: started)
                }
            }
            guard !before.isEmpty else { return finish(.upToDate) }
            let expiry = await context.perform { Dictionary(uniqueKeysWithValues: before.map { ($0.bundleIdentifier, $0.expirationDate) }) }
            BackgroundServiceManager.ensureBackgroundServicesStarted()
            guard case .success(true) = await isMinimuxerReady() else { return finish(.connectionRequired) }
            try Task.checkCancellation()
            let currentGroup = RefreshGroup(dbContext: context)
            group = currentGroup
            let pending = KitRefreshCompletion(currentGroup)
            let results: [String: Result<InstalledApp, Error>] = try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    pending.start(continuation)
                    pending.begin {
                        currentGroup.completionHandler = { pending.finish(.success($0)) }
                        AppManager.shared.refresh(before, presentingViewController: nil, dbContext: context, group: currentGroup)
                    }
                }
            } onCancel: { pending.cancel() }
            try Task.checkCancellation()
            let verified = await context.perform { () -> (Int, Int) in
                context.refreshAllObjects()
                let current = Dictionary(uniqueKeysWithValues: InstalledApp.fetchAppsForRefreshingAll(in: context).map { ($0.bundleIdentifier, $0.expirationDate) })
                var renewed = 0
                var failed = 0
                for (id, old) in expiry {
                    guard case .success? = results[id], let new = current[id], new > Date() else { failed += 1; continue }
                    if KitRenewalPolicy.advanced(before: old, after: new, now: Date()) { renewed += 1 }
                }
                return (renewed, failed)
            }
            try Task.checkCancellation()
            return finish(verified.1 > 0 ? .partial : (verified.0 > 0 ? .renewed : .upToDate), renewed: verified.0, failed: verified.1)
        } catch {
            let result = finish(Task.isCancelled ? .interrupted : .failed)
            // Cancellation must reach the underlying pipeline before another attempt starts.
            await group?.activeTask?.value
            return result
        }
    }

    private func persist() {
        if let report, let data = try? JSONEncoder().encode(report) { defaults.set(data, forKey: "iapps.renewal.report") }
        #if os(iOS)
        // Public diagnostics contain dates, fixed outcomes and counts only. Never
        // export the app container, Apple session, app IDs or signing material.
        let status = KitRenewalStatus(enabled: enabled, report: report,
            requestedAfter: requestedAfter, schedulingUnavailable: schedulingUnavailable)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let directory = try? FileManager.default.url(for: .documentDirectory, in: .userDomainMask,
                                                       appropriateFor: nil, create: true),
           let data = try? encoder.encode(status) {
            try? data.write(to: directory.appendingPathComponent("iapps-renewal-status.json"), options: .atomic)
        }
        #endif
    }
}

/// Background task expiration and normal completion can race; complete exactly once.
@MainActor private final class KitBackgroundCompletion {
    private var task: BGTask?
    init(_ task: BGTask) { self.task = task }
    func finish(_ success: Bool) {
        guard let task else { return }
        self.task = nil
        task.expirationHandler = nil
        task.setTaskCompleted(success: success)
    }
}

/// Cancellation resumes the caller even if a network callback has not returned yet.
private final class KitRefreshCompletion: @unchecked Sendable {
    private let lock = NSRecursiveLock()
    private let group: RefreshGroup
    private var continuation: CheckedContinuation<[String: Result<InstalledApp, Error>], Error>?
    private var result: Result<[String: Result<InstalledApp, Error>], Error>?
    private var didFinish = false
    private var isCancelled = false
    func begin(_ work: () -> Void) {
        lock.lock(); defer { lock.unlock() }
        guard !isCancelled else { return }
        work()
    }
    init(_ group: RefreshGroup) { self.group = group }
    func start(_ continuation: CheckedContinuation<[String: Result<InstalledApp, Error>], Error>) {
        lock.lock(); self.continuation = continuation; let result = self.result; lock.unlock()
        if let result { finish(result) }
    }
    func finish(_ result: Result<[String: Result<InstalledApp, Error>], Error>) {
        lock.lock()
        guard !didFinish else { lock.unlock(); return }
        guard let continuation else { self.result = result; lock.unlock(); return }
        didFinish = true; self.continuation = nil; lock.unlock()
        continuation.resume(with: result)
    }
    func cancel() {
        lock.lock(); isCancelled = true; lock.unlock()
        group.cancel()
        finish(.failure(CancellationError()))
    }
}
