import Foundation

@main struct BootstrapChecks {
    static func check(_ condition: @autoclosure () -> Bool, _ label: String) {
        guard condition() else { print("FAIL: " + label); exit(1) }
    }
    static func payload(token: String = "synthetic-initial", email: String = "owner@example.test") throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "schema": 1, "bundleID": "ir.iapps.kit.TESTTEAM01", "teamID": "TESTTEAM01",
            "email": email, "adsid": "synthetic-dsid", "xcodeToken": token,
            "certificateData": Data([1, 2, 3]).base64EncodedString(), "certificatePassword": "synthetic",
            "anisetteIdentifier": Data(repeating: 1, count: 16).base64EncodedString(),
            "anisetteAdiBlob": Data([4, 5, 6]).base64EncodedString(),
            "anisetteServer": "https://new.ani.sidestore.io",
        ], options: [.sortedKeys])
    }
    static func main() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("handoff.json")
        let state = TestState.shared
        func reset() { state.reset(); try? FileManager.default.removeItem(at: file) }
        func exists() -> Bool { FileManager.default.fileExists(atPath: file.path) }

        reset()
        AuthManager.shared.currentAppleID = "owner@example.test"
        try payload().write(to: file)
        try await IAppsKitBootstrap(fileURL: file).restoreIfNeeded()
        check(state.loadedIdentity == state.diskIdentity, "Already-running Kit must replace its cached pairing")
        check(state.trace == ["reload pairing", "restore account"], "Pairing must reload before account restoration finishes")
        check(!AppBootManager.shared.needsPairingPrompt, "A transferred pairing must clear the obsolete setup warning")
        check(!exists(), "Successful hand-off must be consumed")

        reset()
        let boot = IAppsKitBootstrap(fileURL: file)
        try payload().write(to: file)
        async let first: Void = boot.restoreIfNeeded()
        async let second: Void = boot.restoreIfNeeded()
        async let third: Void = boot.restoreIfNeeded()
        _ = try await (first, second, third)
        check(state.switches == 1 && state.restorations == 1, "Concurrent foreground/launch/install must coalesce")

        reset()
        let delayed = Task { try await Task.sleep(nanoseconds: 100_000_000); try payload().write(to: file) }
        try await IAppsKitBootstrap(fileURL: file).restoreIfNeeded(waitForHandoff: true)
        try await delayed.value
        check(state.loadedIdentity == 2 && !exists(), "Late delivery must recover without restarting Kit")

        reset()
        let start = ContinuousClock.now
        try await IAppsKitBootstrap(fileURL: file).restoreIfNeeded()
        check(start.duration(to: .now) < .seconds(1), "Normal no-payload launch must not wait for hand-off")
        check(state.switches == 0 && state.restorations == 0, "Valid existing state must remain untouched without new payload")

        reset()
        try payload().write(to: file)
        PairingFileManager.shared.exists = false
        do { try await IAppsKitBootstrap(fileURL: file).restoreIfNeeded(); check(false, "Missing pairing must fail") }
        catch {}
        check(exists() && state.switches == 0 && AuthManager.shared.xcodeToken == nil, "Missing pairing must preserve retry data and avoid account writes")

        reset()
        try payload().write(to: file)
        state.failRebind = true
        do { try await IAppsKitBootstrap(fileURL: file).restoreIfNeeded(); check(false, "Failed rebind must fail") }
        catch {}
        check(exists() && state.restorations == 0 && AuthManager.shared.xcodeToken == nil, "Failed rebind must keep hand-off and avoid account writes")

        reset()
        try payload().write(to: file)
        state.failNetwork = true
        let retryable = IAppsKitBootstrap(fileURL: file)
        do { try await retryable.restoreIfNeeded(); check(false, "Network failure must remain retryable") }
        catch {}
        check(exists() && state.loadedIdentity == 2, "Apple network failure must not leave cached pairing in use")
        state.failNetwork = false
        try await retryable.restoreIfNeeded()
        check(!exists() && state.restorations == 2, "A failed restoration task must allow a fresh retry")

        reset()
        AuthManager.shared.currentAppleID = "different@example.test"
        try payload().write(to: file)
        do { try await IAppsKitBootstrap(fileURL: file).restoreIfNeeded(); check(false, "Existing account switch must be refused") }
        catch {}
        check(exists() && state.switches == 0 && state.restorations == 0, "Account mismatch must have no pairing/account side effects")

        reset()
        try payload().write(to: file)
        state.onRestore = { try payload(token: "synthetic-newer").write(to: file, options: .atomic) }
        let replacement = IAppsKitBootstrap(fileURL: file)
        try await replacement.restoreIfNeeded()
        check(exists(), "An older restoration must not delete a newly delivered payload")
        try await replacement.restoreIfNeeded()
        check(!exists() && AuthManager.shared.xcodeToken == "synthetic-newer", "The newer hand-off must be consumed on retry")

        reset()
        let waiting = Task { try await IAppsKitBootstrap(fileURL: file).restoreIfNeeded(waitForHandoff: true) }
        try await Task.sleep(nanoseconds: 30_000_000)
        waiting.cancel()
        do { try await waiting.value; check(false, "Cancelled hand-off wait must stop") }
        catch is CancellationError {}
        check(state.switches == 0 && state.restorations == 0, "Cancellation must not mutate account or pairing")

        print("PASS: existing Kit cache, late delivery, coalescing, no-payload fast path, retry preservation, account guard, replacement and cancellation")
    }
}
