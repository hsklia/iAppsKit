import Foundation
@main struct Contract {
    @MainActor static func main() throws {
        let expected = CommandLine.arguments.contains("--test-import")
        check(IAppsKitProduct.allowsTestImport == expected, "Build flag controls manual import")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let ipa = folder.appendingPathComponent("PublicFixture.IPA")
        try Data([0]).write(to: ipa)
        check(IAppsKitProduct.permitsManualFile(ipa) == expected, "IPA file policy")
        check(!IAppsKitProduct.permitsManualFile(URL(string:"https://example.com/App.ipa")!), "Remote links cannot become manual files")
        check(!IAppsKitProduct.permitsManualFile(folder.appendingPathComponent("secret.p12")), "Signing material is not an import")
        let app = AppDelegate()
        check(app.open(ipa) == expected, "Real app-delegate file entry obeys build gate")
        check(!app.open(folder.appendingPathComponent("fixture.plist")), "Pairing files are not a consumer import")
        for host in ["source","install","pairing","certificate","unknown"] {
            check(!URLHandler.shared.handle(URL(string:"iappskit://\(host)?url=https%3A%2F%2Fexample.com%2FApp.ipa")!), "Public legacy route is disabled: \(host)")
        }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        check(IAppsKitProduct.remaining(now, now: now) == "نیاز به تمدید", "Zero remaining is expired")
        check(IAppsKitProduct.remaining(now.addingTimeInterval(1), now: now) == "۱ ساعت", "Partial hours round up")
        check(IAppsKitProduct.remaining(now.addingTimeInterval(86400), now: now) == "۱ روز", "Exact day boundary")
        check(IAppsKitProduct.remaining(now.addingTimeInterval(86401), now: now) == "۲ روز", "Partial days round up")
        check(IAppsKitProduct.number(123) == "۱۲۳", "Persian numerals")
        print("PASS: consumer entrypoints, rejected legacy routes, expiry boundaries and Persian numerals; test import = \(expected)")
    }
    static func check(_ value: Bool, _ message: String) { if !value { print("FAIL: " + message); exit(1) } }
}
