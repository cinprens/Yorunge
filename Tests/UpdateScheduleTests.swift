import Foundation

@main @MainActor struct UpdateScheduleTests {
    static func main() async {
        let suite="local.yorunge.updates.tests."+UUID().uuidString
        let defaults=UserDefaults(suiteName:suite)!
        defer {defaults.removePersistentDomain(forName:suite)}
        let first=String(repeating:"a",count:64)
        let second=String(repeating:"b",count:64)
        let package=String(repeating:"c",count:64)
        let old="0.2.0-alpha.9.3",latest="0.2.0-alpha.10"
        let release=CLIReport(ok:true,present:true,current:old,fingerprint:first,
                              latest:latest,digest:package,available:true)
        let installed=CLIReport(ok:true,present:true,current:latest,fingerprint:second,
                                previous:old,latest:latest,digest:package,available:false)
        let start=Date(timeIntervalSince1970:1_800_000_000)
        func time(_ delta:Double)->Date {start.addingTimeInterval(delta)}
        defaults.set(Data(#"{"auto":true,"attempted":1}"#.utf8),forKey:"evren.updates.v1")
        var u=CLIUpdates(defaults)
        precondition(!u.busy && !u.pending)
        precondition(u.begin(.install)==nil && u.begin(.restore)==nil && u.begin(.verify)==nil)
        precondition(u.begin(.check)==["check"] && u.busy && !u.blocking)
        precondition(u.begin(.check)==nil)
        u.finish(release,now:time(1))
        precondition(u.pending && !u.busy && u.lastCheck==time(1))
        u=CLIUpdates(defaults)
        precondition(!u.pending)
        u.observe(CLIReport(ok:true,present:true,current:old,fingerprint:first))
        precondition(u.pending && u.latest==latest)
        precondition(u.begin(.check)==["check"])
        u.finish(CLIReport(ok:false,error:"Çevrimdışı"),now:time(90001))
        precondition(!u.issue.isEmpty && u.pending && u.lastCheck==time(1))
        precondition(!u.busy && u.lastCheck==time(1))
        precondition(u.begin(.install)==["install",first,latest,package] && u.blocking)
        precondition(u.begin(.restore)==nil && u.begin(.check)==nil)
        u.finish(installed,now:time(94000))
        precondition(!u.blocking && !u.pending && u.current==latest && u.previous==old && u.issue.isEmpty)
        precondition(u.begin(.verify)==["verify",second])
        u.finish(CLIReport(ok:true,present:true,current:latest,fingerprint:second,previous:old))
        precondition(u.lastCheck==time(94000) && !u.success.isEmpty)
        precondition(u.begin(.restore)==["restore",second,old])
        u.finish(CLIReport(ok:true,present:true,current:old,fingerprint:first))
        precondition(u.latest.isEmpty && !u.pending)
        u.observe(CLIReport(ok:true,present:true,current:"",fingerprint:second))
        precondition(u.unverified && u.begin(.install)==nil && u.begin(.verify)==["verify",second])
        let session=Studio(consentDefaults:defaults)
        session.active=true
        await session.updateCLI(.check)
        precondition(!session.updates.busy && session.updates.issue.isEmpty)
        print("OK manual-only CLI checks, legacy auto setting ignored, staged update, restart, manual change, rollback and chat guard")
    }
}
