import Foundation

@main @MainActor struct PerformanceCaptureTests {
    static func counters() throws {
        let start=ContinuousClock.now
        func at(_ seconds:Int)->ContinuousClock.Instant {start.advanced(by:.seconds(seconds))}
        var capture=PerformanceCapture(route:.evrenAgent,generation:UUID(),start:start)
        capture.visible("\n  ",now:at(1))
        capture.visible("PRIVATE_FIRST",now:at(2))
        capture.visible("PRIVATE_LAST",now:at(3))
        capture.waiting(false,now:at(4))
        capture.waiting(true,now:at(5))
        capture.waiting(true,now:at(6)) // duplicate display should not reset the start
        capture.waiting(false,now:at(8))
        capture.decision(allowed:true)
        capture.decision(allowed:true,automatic:true)
        capture.decision(allowed:false)
        capture.waiting(true,now:at(10)) // stopped or closed with the sheet open
        capture.helperTool("read_file",run:0)
        capture.helperTool("blocked",run:0)
        capture.helperTool("PRIVATE_UNKNOWN",run:0)
        let calls=[
            Activity(id:"a",name:"delegate_task",label:"PRIVATE",status:"done",elapsed:420,specialist:.qa,reviewOf:.game),
            Activity(id:"b",name:"delegate_task",label:"PRIVATE",status:"empty",elapsed:-1,specialist:.game),
            Activity(id:"c",name:"delegate_task",label:"PRIVATE",status:"stopped"),
            Activity(id:"d",name:"read_file",label:"PRIVATE",status:"done",elapsed:0),
            Activity(id:"e",name:"read_file",label:"PRIVATE",status:"failed",elapsed:500),
            Activity(id:"f",name:"test_preview",label:"PRIVATE",status:"denied",elapsed:900),
            Activity(id:"g",name:"run_command",label:"PRIVATE",detail:"PRIVATE",status:"stopped"),
            Activity(id:"h",name:"denied",label:"PRIVATE",status:"denied"),
            Activity(id:"i",name:"PRIVATE_UNKNOWN",label:"PRIVATE",status:"done")
        ]
        var post=Post(user:false,body:"PRIVATE",model:"PRIVATE_MODEL",tokens:0,runs:calls,problem:"PRIVATE",thinking:.quick)
        let date=Date(timeIntervalSince1970:1_800_000_047)
        let value=capture.finish(post,stopped:true,now:at(14),date:date)
        precondition(value.valid && value.outcome == .stopped && value.tokens==nil && value.thinking == .quick)
        precondition(value.elapsed==14 && value.approvalWait==7 && value.first==2)
        precondition(value.manual==1 && value.automatic==1 && value.rejected==1)
        precondition(value.date.timeIntervalSince1970==1_800_000_000 && value.id != post.id)
        precondition(value.helpers.map(\.outcome)==[.completed,.failed,.stopped])
        precondition(value.helpers[0].reads==1 && value.helpers[0].role == .qa && value.helpers[0].reviewOf == .game)
        precondition(value.helpers[0].seconds==0.42 && value.helpers[1].seconds==nil)
        precondition(value.tools.count==4 && value.tools[.blocked]?.denied==2 && value.tools[.test_preview]?.denied==1)
        precondition(value.tools[.run_command]?.stopped==1 && value.tools[.run_command]?.timed==0)
        precondition(value.tools[.read_file]==PerformanceCounts(done:1,failed:1,timed:2,seconds:0.5))
        let data=String(decoding:try JSONEncoder().encode(value),as:UTF8.self)
        precondition(!data.contains("PRIVATE") && !data.contains(post.id.uuidString))
        post.tokens=Int.max
        let error=capture.finish(post,stopped:false,now:at(15))
        precondition(error.valid && error.tokens==nil && error.outcome == .failed)
    }

    static let worker="""
    import sys,json,time,uuid
    job=json.loads(sys.stdin.buffer.readline())
    assert not {'telemetry','performance','samples'}.intersection(job)
    def send(kind,**kw):print(json.dumps(dict(type=kind,**kw)),flush=True)
    send("request",turn=1)
    send("retry")
    send("context_compacted",before=5000,after=1000,groups=2)
    send("agent_start",id="test",task="PRIVATE_TASK",specialist="qa")
    send("agent_tool",id="test",name="read_file")
    send("agent_end",id="test",ok=True,summary="PRIVATE_REPORT",ms=80)
    send("agent_tool",id="test",name="read_file")
    send("request",turn=1)
    if job["messages"][-1]["content"].endswith("Cancel"):
        time.sleep(8)
    if job["messages"][-1]["content"].endswith("Review"):
        # Emit synthetic events only. Never run a command.
        for expected in (True,False):
            key=str(uuid.uuid4())
            send("tool_start",name="run_command")
            send("approval",id=key,name="run_command",root=job["root"],path="",preview="PRIVATE_REVIEW")
            assert json.loads(sys.stdin.buffer.readline()) == dict(type="decision",id=key,allow=expected)
            if expected:send("executing",name="run_command")
            send("tool_end",name="run_command",status="done" if expected else "denied",ms=10)
    send("result",result="PRIVATE_RESULT",usage={"completion_tokens":73})
    """
    static func wait(_ predicate:()->Bool) async throws {
        for _ in 0..<400 {
            if predicate() {return}
            try await Task.sleep(for:.milliseconds(15))
        }
        throw Problem("Telemetri testi zaman aşımı")
    }
    static func session() async throws {
        let store=PerformanceStore()
        let s=Studio(index:SemanticIndex(embed:{_ in fatalError()}),performance:store)
        defer {s.shutdown()}
        s.applyUnslothProfile(UnslothTarget(address:"http://127.0.0.1:8888/v1",model:"PRIVATE_MODEL"))
        s.change(.unsloth)
        s.version="fixture"
        s.send(confirm:true)
        precondition(!s.active && store.samples.isEmpty)
        func start(_ text:String="PRIVATE_PROMPT") {
            s.thread.draft=text
            s.send(confirm:true)
            precondition(s.active)
        }
        start()
        try await wait{!s.active}
        let first=store.samples[0]
        precondition(first.route == .evrenAgent && first.outcome == .completed)
        precondition(first.tokens==73 && first.first != nil && first.elapsed>0)
        precondition(first.helpers.count==1 && first.helpers[0].reads==1 && first.tools.isEmpty)
        precondition(first.requests==2 && first.retries==1 && first.compactions==1)
        start("Cancel")
        try await wait{s.thread.messages.last?.runs.first(where:\.helper)?.status=="done"}
        s.stop()
        s.stop()
        precondition(store.samples.count==2 && store.samples.last?.outcome == .stopped && store.samples.last?.first==nil)
        start()
        store.setEnabled(false)
        store.setEnabled(true)
        try await wait{!s.active}
        precondition(store.samples.count==2)
        store.setEnabled(false)
        start()
        store.setEnabled(true)
        try await wait{!s.active}
        precondition(store.samples.count==2)
        start()
        store.clear()
        try await wait{!s.active}
        precondition(store.samples.isEmpty)
        start()
        try await wait{!s.active}
        precondition(store.samples.count==1)
        s.folder(Bundle.main.bundleURL)
        start("Review")
        for allow in [true,false] {
            try await wait{s.review != nil}
            let item=s.review!
            try await Task.sleep(for:.milliseconds(20))
            s.decide(item,allow:allow)
            s.decide(item,allow:allow) // a stale click cannot count twice
        }
        try await wait{!s.active}
        let decisions=store.samples.last!
        precondition(decisions.outcome == .completed && decisions.approvalWait>0)
        precondition(decisions.manual==1 && decisions.rejected==1 && decisions.automatic==0)
        precondition(decisions.tools[.run_command]?.done==1 && decisions.tools[.run_command]?.denied==1)
        let data=String(decoding:try JSONEncoder().encode(store.samples),as:UTF8.self)
        precondition(!data.contains("PRIVATE") && !data.contains("127.0.0.1") && !data.contains(s.thread.id.uuidString))
    }
    static func main() async throws {
        if CommandLine.arguments.last=="--fixture" {
            guard let script=Bundle.main.url(forResource:"evren_agent",withExtension:"py"),
                  try String(contentsOf:script,encoding:.utf8)==worker else {fatalError("Missing local fixture")}
            try await session()
            return
        }
        try counters()
        let fm=FileManager.default
        let dir=fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("Yorunge-capture-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer {try? fm.removeItem(at:dir)}
        try worker.write(to:dir.appendingPathComponent("evren_agent.py"),atomically:false,encoding:.utf8)
        let exe=dir.appendingPathComponent("PerformanceCaptureTests")
        try fm.copyItem(at:Bundle.main.executableURL!,to:exe)
        let proc=Process()
        proc.executableURL=exe
        proc.arguments=["--fixture"]
        try proc.run()
        proc.waitUntilExit()
        precondition(proc.terminationStatus==0)
        print("OK local telemetry, worker lifecycle, approval wait, helper isolation, pause, clear and cancellation")
    }
}
