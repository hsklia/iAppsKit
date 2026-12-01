#!/usr/bin/env python3
"""Exercise the real readiness entrypoint with a stopped peer and fake OS services.

No UIKit, device, account or network is involved. The production function body is
compiled unchanged; only its external services are replaced by deterministic fakes.
"""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
source = (root / 'SideStore/Core/DeviceApi/MinimuxerWrapper.swift').read_text()
start = source.index('public func ensureMinimuxerReady()')
body = source.index('{', start)
depth = 1
end = body + 1
while depth:
    depth += (source[end] == '{') - (source[end] == '}')
    end += 1
function = source[start:end]
fakes = r'''
import Foundation
struct OperationError: Error {
    static func invalidVPN(reason: String) -> Self { Self() }
}
struct PeerError: Error { var asOperationError: OperationError { .invalidVPN(reason: "peer off") } }
final class TestState {
    static let shared = TestState()
    var ready = false
    var foreground = true
    var cellular = false
    var trace = [String]()
    func reset(ready: Bool = false, foreground: Bool = true, cellular: Bool = false) {
        self.ready = ready; self.foreground = foreground; self.cellular = cellular; trace = []
    }
}
final class CellularRefreshManager {
    static let shared = CellularRefreshManager()
    var isEnabled: Bool { TestState.shared.cellular }
}
extension UserDefaults { var enableEMPforWireguard: Bool { false } }
@MainActor final class IAppsKitCompanion {
    static let shared = IAppsKitCompanion()
    func ensureConnected() async throws {
        let s = TestState.shared
        s.trace.append("connection")
        if s.ready { return }
        guard s.foreground else { throw OperationError.invalidVPN(reason: "foreground required") }
        s.trace.append("open helper")
        s.ready = true
    }
}
func isMinimuxerReady() async -> Result<Bool, PeerError> {
    TestState.shared.trace.append("probe")
    return TestState.shared.ready ? .success(true) : .failure(PeerError())
}
func withRemotePairingRetry<T>(_ work: () async throws -> T) async rethrows -> T { try await work() }
'''
driver = r'''
import Foundation
@main struct Test {
    @MainActor static func main() async {
        let s = TestState.shared
        s.reset()
        do { try await ensureMinimuxerReady() }
        catch { fail("Stopped VPN fails before the helper connection request") }
        check(s.trace == ["connection", "open helper", "probe"], "Connection must precede the first device probe")
        s.reset(ready: true)
        do { try await ensureMinimuxerReady() } catch { fail("A ready peer must continue") }
        check(!s.trace.contains("open helper"), "Ready peer must not switch apps")
        s.reset(foreground: false)
        do { try await ensureMinimuxerReady(); fail("Background must defer when VPN is off") }
        catch {}
        check(s.trace == ["connection"], "Background failure must not open helper or probe")
        s.reset(cellular: true)
        do { try await ensureMinimuxerReady() } catch { fail("Existing cellular mode must remain independent") }
        check(s.trace.isEmpty, "Cellular mode must not start the local helper")
        print("PASS: stopped VPN, ready peer, background deferral and cellular-mode preflight")
    }
    static func check(_ ok: Bool, _ message: String) { if !ok { fail(message) } }
    static func fail(_ message: String) -> Never { print("FAIL: " + message); exit(1) }
}
'''
with tempfile.TemporaryDirectory(prefix='kit-preflight-') as directory:
    path = Path(directory)
    (path / 'Services.swift').write_text(fakes + '\n' + function)
    (path / 'Test.swift').write_text(driver)
    subprocess.run(['swiftc', '-swift-version', '5', str(path/'Services.swift'), str(path/'Test.swift'), '-o', str(path/'test')], check=True)
    subprocess.run([str(path/'test')], check=True)
