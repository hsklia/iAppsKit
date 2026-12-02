@preconcurrency import UIKit

/// Foreground fallback for a stopped local VPN. Background refresh never opens UI.
@MainActor final class IAppsKitCompanion {
    static let shared = IAppsKitCompanion()
    var interactiveConnectionAllowed = true
    private var request: UUID?
    private var outcome: CompanionLink.Status?
    private var task: Task<Void, Error>?
    func receive(_ url: URL) -> Bool {
        guard let link = CompanionLink(url: url, callback: true), link.request == request else { return false }
        outcome = link.status
        return true
    }
    func ensureConnected() async throws {
        if case .success(true) = await isMinimuxerReady() { return }
        guard interactiveConnectionAllowed else { throw unavailable }
        if let task { return try await task.value }
        let work = Task { try await self.connect() }
        task = work
        defer { task = nil }
        try await work.value
    }
    private func connect() async throws {
        guard UIApplication.shared.applicationState == .active else { throw unavailable }
        let id = UUID(); request = id; outcome = nil
        defer { request = nil; outcome = nil }
        let url = CompanionLink(request: id).url
        guard UIApplication.shared.canOpenURL(url), await UIApplication.shared.open(url) else { throw unavailable }
        let deadline = Date().addingTimeInterval(90)
        while Date() < deadline {
            try Task.checkCancellation()
            if outcome == .cancelled { throw CancellationError() }
            if outcome == .failed { throw unavailable }
            // A matching callback alone is insufficient: verify the real device peer.
            if outcome == .ready, case .success(true) = await isMinimuxerReady() { return }
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        throw unavailable
    }
    private var unavailable: Error {
        OperationError.invalidVPN(reason: "Open MeloHarbor, enable the local connection, then return to iApps Kit and retry. Background refresh needs this connection to stay available.")
    }
}
