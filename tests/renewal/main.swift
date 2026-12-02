import Foundation
@main struct Checks {
    @MainActor static func main() async {
        if CommandLine.arguments.contains("--resume") {
            let previous = KitRenewalReport(started:Date(),origin:.background,outcome:.running)
            UserDefaults.standard.set(try! JSONEncoder().encode(previous),forKey:"iapps.renewal.report")
            assert(IAppsKitAutoRefresh.shared.report?.outcome == .interrupted)
            assert(IAppsKitAutoRefresh.shared.report?.finished != nil)
            print("PASS: process interruption is persisted as incomplete, never success")
            return
        }
        let now=Date()
        assert(KitRenewalPolicy.needsRefresh(expiry:now.addingTimeInterval(86400),refreshed:now.addingTimeInterval(-86400),now:now))
        assert(!KitRenewalPolicy.needsRefresh(expiry:now.addingTimeInterval(5*86400),refreshed:now.addingTimeInterval(-86400),now:now))
        assert(!KitRenewalPolicy.needsRefresh(expiry:now,refreshed:now,now:now))
        assert(KitRenewalPolicy.nextRequest(now:now,earliestExpiry:nil,failures:1).timeIntervalSince(now)==900)
        assert(KitRenewalPolicy.nextRequest(now:now,earliestExpiry:nil,failures:999).timeIntervalSince(now)==21600)
        assert(!KitRenewalPolicy.advanced(before:now,after:now,now:now))
        let service=IAppsKitAutoRefresh.shared
        let db=DatabaseManager.shared.persistentContainer.context
        assert(IAppsKitAutoRefresh.identifier == "ir.iapps.fixture.TEAM.renewal")
        service.register();service.register()
        assert(BGTaskScheduler.shared.registrations==1)
        let empty = await service.refresh(origin:.background)
        assert(empty.outcome == .failed)
        db.apps=[InstalledApp("fixture.one")]
        fixtureReady=false
        IAppsKitCompanion.shared.interactiveConnectionAllowed=false
        do { try await IAppsKitCompanion.shared.ensureConnected();fatalError("Headless operation must defer") } catch {}
        assert(UIApplication.shared.helperOpens==0)
        IAppsKitCompanion.shared.interactiveConnectionAllowed=true
        var report=await service.refresh(origin:.background)
        assert(report.outcome == .connectionRequired && AppManager.shared.attempts==0)
        fixtureReady=true;AuthManager.shared.hasStoredXcodeToken=false
        report=await service.refresh(origin:.background)
        assert(report.outcome == .accountRequired)
        UIApplication.shared.isProtectedDataAvailable=false
        report=await service.refresh(origin:.background)
        assert(report.outcome == .locked)
        AuthManager.shared.hasStoredXcodeToken=true
        // After-first-unlock Keychain and database can remain available while locked.
        report=await service.refresh(origin:.background)
        assert(report.outcome == .renewed && report.renewed==1)
        assert(IAppsKitCompanion.shared.interactiveConnectionAllowed)
        UIApplication.shared.isProtectedDataAvailable=true
        let checks=readinessChecks
        report=await service.refresh(origin:.background)
        assert(report.outcome == .upToDate && readinessChecks==checks)
        AppManager.shared.mode = .unchanged
        report=await service.refresh(origin:.shortcut)
        assert(report.outcome == .upToDate && report.renewed==0)
        db.apps=[InstalledApp("fixture.one"),InstalledApp("fixture.two")]
        AppManager.shared.mode = .partial
        report=await service.refresh(origin:.shortcut)
        assert(report.outcome == .partial && report.renewed==1 && report.failed==1)
        AppManager.shared.mode = .missing
        report=await service.refresh(origin:.shortcut)
        assert(report.outcome == .partial && report.failed==2)
        AppManager.shared.mode = .delayed
        let previous=AppManager.shared.attempts
        let attempt=Task { await service.refresh(origin:.shortcut) }
        for _ in 0..<100 { if AppManager.shared.attempts > previous && service.running { break };await Task.yield() }
        let collision=await service.refresh(origin:.shortcut)
        assert(collision.outcome == .failed)
        attempt.cancel();report=await attempt.value
        assert(report.outcome == .interrupted && !service.running)
        assert(AppManager.shared.latest?.wasCancelled == true)
        let task=BGTask()
        db.apps=[InstalledApp("fixture.expiring")]
        BGTaskScheduler.shared.handler?(task)
        for _ in 0..<100 { if task.expirationHandler != nil { break };await Task.yield() }
        task.expirationHandler?()
        for _ in 0..<100 { if !task.completions.isEmpty { break };await Task.yield() }
        assert(task.completions == [false])
        let earlier=Date().addingTimeInterval(30)
        let queued=BGAppRefreshTaskRequest(identifier:IAppsKitAutoRefresh.identifier);queued.earliestBeginDate=earlier
        try! BGTaskScheduler.shared.submit(queued)
        await service.schedule()
        assert(service.requestedAfter == earlier)
        await service.schedule(afterAttempt:true)
        assert(service.requestedAfter! > earlier)
        assert(BGTaskScheduler.shared.submitted.count==1)
        service.setEnabled(false);await service.schedule()
        assert(BGTaskScheduler.shared.submitted.isEmpty)
        let data=UserDefaults.standard.data(forKey:"iapps.renewal.report")!
        let text=String(decoding:data,as:UTF8.self)
        assert(!text.contains("fixture.") && !text.contains("password") && !text.contains("token"))
        print("PASS: actual renewal service: registration once, locked/AFU, account/VPN gates, expiry verification, partial/missing/duplicate results, overlap, cancellation, task expiration, disable and safe durable report")
    }
}
