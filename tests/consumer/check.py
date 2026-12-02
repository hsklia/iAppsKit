from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[2]
# Compile the actual production app-delegate entry and URL handler unchanged,
# replacing UIKit/device collaborators only. No Apple, accounts or real IPA.
s=(root/'AltStore/AppDelegate.swift').read_text();a=s.index('    func open(_ url: URL) -> Bool');b=s.index('{',a);depth=1;e=b+1
while depth:
    depth+=(s[e]=='{')-(s[e]=='}');e+=1
entry=s[a:e]
router=(root/'SideStore/DeepLinks/URLHandler.swift').read_text().replace('@preconcurrency import UIKit','import Foundation')
fakes='''
import Foundation
func debugLog(_ message: @autoclosure () -> String) {}
@MainActor final class UIApplication {
    enum State { case active, inactive }
    static let shared = UIApplication(); var applicationState = State.active
}
extension FileManager { func uniqueTemporaryURL() -> URL { temporaryDirectory.appendingPathComponent(UUID().uuidString) } }
@MainActor final class IAppsKitCompanion { static let shared = IAppsKitCompanion(); func receive(_ url: URL) -> Bool { false } }
@MainActor final class FileImportHandler { static let shared = FileImportHandler(); func handle(fileURL: URL) -> Bool { IAppsKitProduct.permitsManualFile(fileURL) } }
@MainActor final class AppDelegate {
static let appBackupDidFinish = Notification.Name("fixture.backup")
static let appBackupResultKey = "result"
static let importAppDeepLinkNotification = Notification.Name("fixture.import")
static let importAppDeepLinkURLKey = "url"
var pendingImportIPAURL: URL?
'''+entry+'\n}\n'
with tempfile.TemporaryDirectory(prefix='kit-consumer-contract-') as directory:
    p=Path(directory);(p/'Services.swift').write_text(fakes);(p/'Router.swift').write_text(router)
    for enabled in [False,True]:
        binary=p/('test' if enabled else 'production')
        command=['swiftc','-parse-as-library','-swift-version','5',str(root/'SideStore/IAppsKit/IAppsKitProduct.swift'),str(p/'Services.swift'),str(p/'Router.swift'),str(root/'tests/consumer/main.swift'),'-o',str(binary)]
        if enabled: command += ['-D','IAPPS_KIT_TEST_IMPORT']
        subprocess.run(command,check=True)
        subprocess.run([str(binary),*(['--test-import'] if enabled else [])],check=True)
