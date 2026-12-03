// iApps-owned bootstrap hand-off. This file is private app data, never a URL.
import Foundation
import SideSign
import CoreData
import MinimuxerCommon

actor IAppsKitBootstrap {
    static let shared = IAppsKitBootstrap()
    private struct Payload: Decodable {
        let schema: Int
        let bundleID: String
        let teamID: String
        let email: String
        let adsid: String
        let xcodeToken: String
        let certificateData: Data
        let certificatePassword: String
        let anisetteIdentifier: String
        let anisetteAdiBlob: String
        let anisetteServer: URL
    }
    private var task: Task<Void, Error>?
    private let file: URL
    init(fileURL: URL? = nil) {
        self.file = fileURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("iapps-kit-bootstrap.json")
    }
    func restoreIfNeeded(waitForHandoff: Bool = false) async throws {
        if let task { return try await task.value }
        // An already-installed Kit can resume before House Arrest finishes
        // delivering the new files. Only the launch-time invalid-pairing gate
        // waits briefly; normal launches/operations with no hand-off stay fast.
        if waitForHandoff {
            for _ in 0..<20 {
                try Task.checkCancellation()
                if FileManager.default.fileExists(atPath: file.path) { break }
                try await Task.sleep(nanoseconds: 250_000_000)
                if let task { return try await task.value }
            }
        }
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        if let task { return try await task.value }
        let work = Task { try await self.restore() }
        task = work
        defer { task = nil }
        try await work.value
    }
    private func restore() async throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        guard let size = attributes[.size] as? NSNumber, size.intValue <= 524_288,
              attributes[.type] as? FileAttributeType == .typeRegular else { throw failure }
        let data = try Data(contentsOf: file)
        let p = try JSONDecoder().decode(Payload.self, from: data)
        guard p.schema == 1, p.bundleID == Bundle.main.bundleIdentifier,
              p.bundleID == "ir.iapps.kit." + p.teamID,
              p.teamID.range(of: "^[A-Z0-9]{10}$", options: .regularExpression) != nil,
              !p.email.isEmpty, p.email.utf8.count <= 320, !p.adsid.isEmpty, !p.xcodeToken.isEmpty,
              !p.certificateData.isEmpty, p.certificateData.count <= 131_072,
              Data(base64Encoded: p.anisetteIdentifier)?.count == 16,
              let adi = Data(base64Encoded: p.anisetteAdiBlob), !adi.isEmpty, adi.count <= 131_072,
              p.anisetteServer.scheme == "https", p.anisetteServer.user == nil,
              p.anisetteServer.password == nil, p.anisetteServer.fragment == nil,
              p.anisetteServer.query == nil, p.anisetteServer.port == nil,
              ["new.ani.sidestore.io", "win.ani.sidestore.io", "mac-ani.jkcoxson.com",
               "ani.jkcoxson.com", "ani.iloader.app", "ani3.stikstore.app", "ani2.stikstore.app", "anisette.lillq.me"].contains(p.anisetteServer.host?.lowercased() ?? "")
        else { throw failure }
        // Never silently switch a recovery installation to another Apple account.
        if let existing = AuthManager.shared.currentAppleID,
           existing.caseInsensitiveCompare(p.email) != .orderedSame { throw failure }
        let cert = try CertificateManager.parse(p.certificateData, password: p.certificatePassword)
        // The file on disk can be new while minimuxer still holds the old key
        // in memory. Rebind before clearing the hand-off or allowing operations.
        guard PairingFileManager.shared.hasPairingFile(for: .rppairing) else { throw failure }
        PairingFileManager.shared.preferredProtocol = .rppairing
        UserDefaults.standard.isPairingReset = false
        try await minimuxerSwitchPairingProtocol(to: .rppairing)
        AppBootManager.shared.needsPairingPrompt = false
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: file.path)
        var privateFile = file
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try privateFile.setResourceValues(values)
        AuthManager.shared.currentAppleID = p.email
        AuthManager.shared.adsid = p.adsid
        AuthManager.shared.xcodeToken = p.xcodeToken
        AnisetteConfigManager.shared.anisetteIdentifier = p.anisetteIdentifier
        AnisetteConfigManager.shared.anisetteAdiBlob = p.anisetteAdiBlob
        try CertificateManager.shared.setActiveCertificate(cert)
        guard AuthManager.shared.currentAppleID == p.email,
              AuthManager.shared.adsid == p.adsid, AuthManager.shared.xcodeToken == p.xcodeToken,
              AnisetteConfigManager.shared.anisetteIdentifier == p.anisetteIdentifier,
              AnisetteConfigManager.shared.anisetteAdiBlob == p.anisetteAdiBlob,
              try CertificateManager.shared.loadActiveCertificate()?.serialNumber == cert.serialNumber
        else { throw failure }
        let defaults = UserDefaults.standard
        defaults.useOnDeviceAnisette = false
        defaults.disableAnisetteRotation = true
        try await AnisetteServersManager.shared.useBootstrapServer(p.anisetteServer.absoluteString)
        defaults.customAnisetteClientInfo = "<MacBookPro18,3> <Mac OS X;26.6;25F84> <com.apple.AuthKit/1 (com.apple.akd/1.0)>"
        defaults.customAnisetteUserAgent = "AuthKit/1 (Macintosh; OS X 26.6) (com.apple.akd/1.0)"
        AnisetteDataManager.shared.clearCache()
        // Only read Apple account/team data here. No registration, revoke or profile creation.
        try await AuthManager.shared.restoreBootstrapTeam(identifier: p.teamID)
        // A later recovery may replace this path while Apple is responding.
        // Never remove a newer hand-off after completing an older import.
        if try Data(contentsOf: file) == data {
            try FileManager.default.removeItem(at: file)
        }
    }
    private var failure: Error {
        OperationError.invalidParameters("iApps Kit setup could not be restored. Keep this app installed, connect with MeloHarbor and retry setup using the same Apple account.")
    }
}
