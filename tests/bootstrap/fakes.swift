import Foundation

enum TestFailure: Error { case rebind, network, invalidCertificate }
enum PairingProtocol { case rppairing }
struct OperationError: Error { static func invalidParameters(_ reason: String) -> Self { Self() } }

final class TestState {
    static let shared = TestState()
    var switches = 0
    var restorations = 0
    var diskIdentity = 2
    var loadedIdentity = 1
    var failRebind = false
    var failNetwork = false
    var onRestore: (() throws -> Void)?
    var trace = [String]()
    func reset() {
        switches = 0; restorations = 0; diskIdentity = 2; loadedIdentity = 1
        failRebind = false; failNetwork = false; onRestore = nil; trace = []
        PairingFileManager.shared.exists = true
        PairingFileManager.shared.preferredProtocol = nil
        AppBootManager.shared.needsPairingPrompt = true
        AuthManager.shared.currentAppleID = nil
        AuthManager.shared.adsid = nil; AuthManager.shared.xcodeToken = nil
        CertificateManager.shared.active = nil
        AnisetteConfigManager.shared.anisetteIdentifier = ""
        AnisetteConfigManager.shared.anisetteAdiBlob = ""
    }
}

final class PairingFileManager {
    static let shared = PairingFileManager()
    var exists = true
    var preferredProtocol: PairingProtocol?
    func hasPairingFile(for mode: PairingProtocol) -> Bool { exists }
}
final class AppBootManager {
    static let shared = AppBootManager()
    var needsPairingPrompt = true
}
func minimuxerSwitchPairingProtocol(to mode: PairingProtocol) async throws {
    let state = TestState.shared
    state.switches += 1; state.trace.append("reload pairing")
    if state.failRebind { throw TestFailure.rebind }
    state.loadedIdentity = state.diskIdentity
}

struct FakeCertificate { let serialNumber = "synthetic-certificate" }
final class CertificateManager {
    static let shared = CertificateManager()
    var active: FakeCertificate?
    static func parse(_ data: Data, password: String) throws -> FakeCertificate {
        guard data == Data([1, 2, 3]) else { throw TestFailure.invalidCertificate }
        return FakeCertificate()
    }
    func setActiveCertificate(_ value: FakeCertificate) throws { active = value }
    func loadActiveCertificate() throws -> FakeCertificate? { active }
}
final class AuthManager {
    static let shared = AuthManager()
    var currentAppleID: String?
    var adsid: String?
    var xcodeToken: String?
    func restoreBootstrapTeam(identifier: String) async throws {
        let state = TestState.shared
        state.restorations += 1; state.trace.append("restore account")
        try await Task.sleep(nanoseconds: 30_000_000)
        if state.failNetwork { throw TestFailure.network }
        if let work = state.onRestore { state.onRestore = nil; try work() }
    }
}
final class AnisetteConfigManager {
    static let shared = AnisetteConfigManager()
    var anisetteIdentifier = ""
    var anisetteAdiBlob = ""
}
final class AnisetteServersManager {
    static let shared = AnisetteServersManager()
    func useBootstrapServer(_ server: String) async throws {}
}
final class AnisetteDataManager {
    static let shared = AnisetteDataManager()
    func clearCache() {}
}
extension UserDefaults {
    var isPairingReset: Bool { get { bool(forKey: "fixture.reset") } set { set(newValue, forKey: "fixture.reset") } }
    var useOnDeviceAnisette: Bool { get { false } set {} }
    var disableAnisetteRotation: Bool { get { true } set {} }
    var customAnisetteClientInfo: String { get { "" } set {} }
    var customAnisetteUserAgent: String { get { "" } set {} }
}
