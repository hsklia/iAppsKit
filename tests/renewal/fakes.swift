import Foundation
protocol ObservableObject {}
@propertyWrapper struct Published<Value> { var wrappedValue: Value }
struct ChangePublisher { func send() {} }
extension IAppsKitAutoRefresh { var objectWillChange: ChangePublisher { ChangePublisher() } }
final class UserDefaults {
    static let standard = UserDefaults()
    var isBackgroundRefreshEnabled = true
    private var values: [String:Any] = [:]
    func integer(forKey key: String) -> Int { values[key] as? Int ?? 0 }
    func data(forKey key: String) -> Data? { values[key] as? Data }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
}
@MainActor final class UIApplication {
    static let shared = UIApplication()
    var isProtectedDataAvailable = true
    enum State { case active,background }
    var applicationState = State.active
    var helperOpens = 0
    func canOpenURL(_ url:URL) -> Bool { true }
    func open(_ url:URL) async -> Bool { helperOpens += 1;return false }
}
final class AuthManager { static let shared = AuthManager(); var hasStoredXcodeToken = true }
final class BGAppRefreshTaskRequest {
    let identifier: String; var earliestBeginDate: Date?
    init(identifier: String) { self.identifier = identifier }
}
@MainActor final class BGTask {
    var expirationHandler: (() -> Void)?
    var completions: [Bool] = []
    func setTaskCompleted(success: Bool) { completions.append(success) }
}
@MainActor final class BGTaskScheduler {
    static let shared = BGTaskScheduler()
    var registrations = 0
    var submitted: [BGAppRefreshTaskRequest] = []
    var handler: ((BGTask)->Void)?
    func register(forTaskWithIdentifier: String, using: DispatchQueue?, launchHandler: @escaping (BGTask)->Void) -> Bool { registrations += 1; handler = launchHandler; return true }
    func submit(_ request: BGAppRefreshTaskRequest) throws { submitted.removeAll { $0.identifier == request.identifier }; submitted.append(request) }
    func pendingTaskRequests() async -> [BGAppRefreshTaskRequest] { submitted }
    func cancel(taskRequestWithIdentifier: String) { submitted.removeAll { $0.identifier == taskRequestWithIdentifier } }
}
final class FakeContext {
    var apps: [InstalledApp] = []
    func perform<T>(_ body: ()->T) async -> T { body() }
    func refreshAllObjects() {}
}
final class Container {
    let context = FakeContext()
    func newBackgroundContext() -> FakeContext { context }
}
final class DatabaseManager {
    static let shared = DatabaseManager()
    let persistentContainer = Container()
    func start() async throws {}
}
final class InstalledApp {
    let bundleIdentifier: String
    var expirationDate: Date
    var refreshedDate: Date
    init(_ id: String, days: Double = 2) { bundleIdentifier=id;expirationDate=Date().addingTimeInterval(days*86400);refreshedDate=Date().addingTimeInterval(-86400) }
    static func fetchAppsForRefreshingAll(in context: FakeContext) -> [InstalledApp] { context.apps }
}
final class RefreshGroup {
    let dbContext: FakeContext
    var activeTask: Task<Void,Never>?
    var completionHandler: (([String:Result<InstalledApp,Error>])->Void)?
    var wasCancelled = false
    init(dbContext:FakeContext) { self.dbContext=dbContext }
    func cancel() { wasCancelled=true;activeTask?.cancel() }
}
enum FixtureError:Error { case failed }
enum BackgroundServiceManager { static func ensureBackgroundServicesStarted() {} }
var fixtureReady = true
var readinessChecks = 0
func isMinimuxerReady() async -> Result<Bool,Error> { readinessChecks += 1; return .success(fixtureReady) }
final class AppManager {
    static let shared = AppManager()
    enum Mode { case advance, unchanged, partial, missing, delayed }
    var mode = Mode.advance
    var attempts = 0
    var latest:RefreshGroup?
    func refresh(_ apps: [InstalledApp], presentingViewController: Any?, dbContext: FakeContext, group: RefreshGroup) {
        attempts += 1;latest=group
        group.activeTask = Task {
            if self.mode == .delayed {
                do { try await Task.sleep(nanoseconds:60_000_000_000) }
                catch { return }
            }
            var results:[String:Result<InstalledApp,Error>] = [:]
            for (index,app) in apps.enumerated() {
                if self.mode == .missing { continue }
                if self.mode == .partial && index == 1 { results[app.bundleIdentifier] = .failure(FixtureError.failed);continue }
                if self.mode != .unchanged { app.expirationDate = Date().addingTimeInterval(7*86400) }
                results[app.bundleIdentifier] = .success(app)
            }
            group.completionHandler?(results)
            group.completionHandler?(results) // A duplicate callback must not double-resume.
        }
    }
}

struct OperationError:Error { static func invalidVPN(reason:String) -> Self { Self() } }
