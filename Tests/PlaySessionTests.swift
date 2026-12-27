import Foundation

@main @MainActor struct PlaySessionTests {
    // Stand-in for the GUI end of the EVREN protocol. Only the test binary
    // and this worker exist in the temporary bundle, with no model helper.
    private static let worker = #"""
    import base64, json, sys, uuid
    from pathlib import Path
    def emit(kind,**values):
        print(json.dumps(dict(type=kind,**values)),flush=True)
    job=json.loads(sys.stdin.buffer.readline())
    assert job["model"]=="synthetic/Qwen" and job["workspaceTools"] and job["visualPreview"] is True
    assert Path(job["root"]).name.startswith("Yorunge-play-fixture-")
    case=job["messages"][-1]["content"].split()[-1]
    assert job.get("verifyPreview",False)==(case!="unrequested")
    def test(status,count,verdict=None):
        identity=str(uuid.uuid4())
        emit("tool_start",name="test_preview",path="index.html")
        steps=[dict(action="key",text="ArrowRight"),dict(action="expect",text="Puan")]
        emit("preview_test",id=identity,root=job["root"],test=dict(path="index.html",visual=True,steps=steps))
        answer=json.loads(sys.stdin.buffer.readline())
        expected=dict(type="preview_result",id=identity,status=status,count=count)
        if verdict:
            images=answer["frames"]
            assert len(images)==2 and images[0]!=images[1] and answer["feedback"]
            for text in images:
                data=base64.b64decode(text,validate=True)
                assert data.startswith(bytes([255,216])) and data.endswith(bytes([255,217]))
            expected.update(frames=images,verdict=verdict,feedback=answer["feedback"])
        assert answer==expected
        emit("tool_end",name="test_preview",status=status,ms=5)
    if case in ("unrequested","stale","changedBefore"):
        test("denied",0)
    elif case=="dismiss":
        test("denied",1)
    elif case=="failed":
        test("failed",1,"repair")
    elif case=="noFrames":
        test("failed",1)
    elif case=="retry":
        test("done",2,"repair")
        test("done",2,"verified")
    elif case=="mutation":
        test("done",2,"verified")
        # A successful subsequent edit invalidates the previous result.
        # No file writes or command execution in this worker.
        emit("tool_start",name="edit_file",path="index.html")
        emit("tool_end",name="edit_file",status="done",ms=1)
    elif case=="limit":
        for _ in range(3): test("done",2,"uncertain")
        test("denied",0)
    elif case=="stop":
        test("denied",0)
    else:
        assert case=="missing"
    emit("result",result="OK")
    """#

    private static func run() async throws {
        let fm = FileManager.default
        let base = URL(fileURLWithPath:fm.currentDirectoryPath,isDirectory:true).resolvingSymlinksInPath()
            .appendingPathComponent("work",isDirectory:true)
        try fm.createDirectory(at:base,withIntermediateDirectories:true)
        let root = base.appendingPathComponent("Yorunge-play-fixture-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:root,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:root) }
        let file = root.appendingPathComponent("index.html")
        let html = Data("<h1>Puan</h1><button>Oyna</button>".utf8)
        let target = UnslothTarget(address:"http://127.0.0.1:8888/v1",model:"synthetic/Qwen")
        let s = Studio(index:SemanticIndex(embed:{ _ in fatalError("No embeddings expected") }))
        defer { if s.active { s.stop() } }
        let frames = ["BEFORE_ONLY_0091","AFTER_ONLY_0092"].map { Data([255,216])+Data($0.utf8)+Data([255,217]) }
        let feedback = "Görsel kanıt yalnızca bu görevde."
        let verified = VisualReview(verdict:.verified,feedback:feedback)
        var pending: CheckedContinuation<Void,Never>?
        var reviews = 0
        s.controllerOverride = { _ in .approve }
        s.visualReviewOverride = { prompt,test,passed,count,images,model in
            precondition(test.visual && images==frames && model==target)
            precondition(passed == (count==2) && count==(prompt.hasSuffix("failed") ? 1:2))
            reviews += 1
            if ["stale","dismiss","stop"].contains(where:prompt.hasSuffix) {
                await withCheckedContinuation { pending=$0 }
            }
            if prompt.hasSuffix("limit") { throw Problem("offline") }
            if prompt.hasSuffix("retry") && reviews==1 { return VisualReview(verdict:.repair,feedback:"Puan alanı kesiliyor.") }
            return verified
        }
        s.change(.unsloth)
        s.applyUnslothProfile(target)
        s.version="test"
        s.requestPlayTest(true)
        precondition(!s.canPlayTest && !s.verifyPreview)
        s.folder(root)
        s.draftPlayTest(path:"index.html",fix:false,region:"Sağ üst")
        precondition(s.verifyPreview && s.thread.draft.contains("Sağ üst") && s.thread.draft.contains("visual=true"))
        s.thread.draft=""
        s.setAgentMode(true,direct:true)
        precondition(!s.verifyPreview && !s.canPlayTest)
        s.setAgentMode(true)
        s.requestPlayTest(true)
        s.folder(nil)
        precondition(!s.verifyPreview && !s.canPlayTest)
        s.folder(root)
        precondition(s.canPlayTest && s.autoApprovalIssue==nil)

        func wait(_ condition:()->Bool,line:Int = #line) async throws {
            for _ in 0..<400 {
                if condition() { return }
                if !s.active { break }
                try await Task.sleep(for:.milliseconds(15))
            }
            throw Problem("Play test \(line) \(s.phase) \(s.note) \(s.thread.messages.last?.problem ?? "")")
        }
        func send(_ name:String) throws {
            try html.write(to:file)
            reviews=0
            s.thread.draft="Oyunu sağ panelde test et. "+name
            s.requestPlayTest(name != "unrequested")
            s.send(confirm:true)
            precondition(s.active)
        }
        func invitation() async throws -> TestInvitation {
            try await wait { s.invitation != nil }
            precondition(!s.testing && !s.verifyPreview && s.invitation!.test.visual)
            precondition(s.thread.messages.last!.runs.last?.visualTest == true)
            return s.invitation!
        }
        func finish(_ status:PlayReport.Status,round:Int=1,line:Int = #line) async throws {
            try await wait({ !s.active },line:line)
            let post=s.thread.messages.last!
            guard post.body=="OK",post.problem.isEmpty,post.ready,post.playReport==PlayReport(status:status,round:round),
                  !s.testing,!s.taskApprovalActive,s.invitation==nil else {
                throw Problem("Play end \(line) \(post.problem) \(String(describing:post.playReport))")
            }
            if let id=s.trial?.id { s.dismissTrial(id) }
        }
        func simulate(_ id:String,pass:Bool=true,capture:Bool=true) {
            precondition(s.testing && s.trial?.id==id)
            s.testFrames("stale",frames)
            s.testFrames(id,[frames[0]])
            s.testFrames(id,[frames[0],Data(repeating:0,count:409601)])
            s.testStep(id,number:2)
            precondition(s.trial!.frames.isEmpty && s.trial?.step==0)
            s.testStep(id,number:1)
            s.testStep(id,number:2)
            if capture {
                s.testFrames(id,frames)
                s.testFrames(id,Array(frames.reversed()))
                precondition(s.trial?.frames==frames)
            }
            s.finishTest(id,ok:pass,reason:"Test")
            s.finishTest(id,ok:!pass,reason:"Repeated callback")
        }

        // A normal approval policy cannot silently add image sharing.
        s.setAutoApproval(true)
        try send("unrequested")
        let first = try await invitation()
        precondition(s.reviewReason.contains("görüntü") && s.autoApprovalEnabled)
        s.answerTest(first,allow:false)
        try await finish(.missing)
        precondition(reviews==0 && s.playEvidence==nil)
        s.setAutoApproval(false)

        try send("changedBefore")
        let old = try await invitation()
        s.answerTest(first,allow:true)
        precondition(s.invitation==old && !s.testing)
        try Data("Changed".utf8).write(to:file)
        s.answerTest(old,allow:true)
        try await finish(.missing)
        precondition(reviews==0)

        try send("retry")
        let request = try await invitation()
        precondition(s.taskApprovalOffer != nil)
        s.trustNextSteps=true
        s.answerTest(request,allow:true)
        precondition(s.taskApprovalActive && s.trial?.automatic==false)
        simulate(request.id)
        try await wait { s.testing && s.trial?.id != request.id }
        precondition(s.trial?.automatic==true && s.taskAutoCount==1 && reviews==1)
        s.finishTest(request.id,ok:true,reason:"Old callback")
        simulate(s.trial!.id)
        try await finish(.verified,round:2)
        precondition(reviews==2 && s.playEvidence?.frames==frames && s.playEvidence?.feedback==feedback)
        let store = LocalLibrary(directory:root.appendingPathComponent("archive"))
        try store.save(LibraryState(current:s.thread,projects:s.projects))
        let archived = try store.load()!.current
        let bytes = try Data(contentsOf:root.appendingPathComponent("archive/library.json"))
        let json = String(decoding:bytes,as:UTF8.self).replacingOccurrences(of:"\\/",with:"/")
        precondition(archived.messages.last?.playReport==PlayReport(status:.verified,round:2))
        precondition(!json.contains(feedback) && !json.contains("frames") && !json.contains("data:image"))
        for image in frames { precondition(!json.contains(image.base64EncodedString())) }

        try send("mutation")
        precondition(s.playEvidence==nil)
        let mutation = try await invitation()
        s.answerTest(mutation,allow:true)
        simulate(mutation.id)
        try await finish(.changed)
        precondition(s.playEvidence==nil)
        for name in ["failed","noFrames"] {
            try send(name)
            let item = try await invitation()
            s.answerTest(item,allow:true)
            simulate(item.id,pass:name != "failed",capture:name != "noFrames")
            try await finish(name=="failed" ? .repair:.uncertain)
            precondition(reviews==(name=="failed" ? 1:0))
        }
        for name in ["stale","dismiss","stop"] {
            try send(name)
            let item = try await invitation()
            s.answerTest(item,allow:true)
            simulate(item.id)
            try await wait { pending != nil }
            precondition(s.trial?.reviewing==true && s.playEvidence==nil)
            if name=="stale" { try Data("Changed".utf8).write(to:file) }
            else if name=="dismiss" { s.dismissTrial(item.id) }
            else { s.stop() }
            pending?.resume()
            pending=nil
            if name=="stop" {
                precondition(!s.active && !s.testing && s.thread.messages.last?.problem=="Durduruldu.")
            } else {
                try await finish(name=="stale" ? .changed:.missing)
            }
            precondition(s.playEvidence?.frames.isEmpty != false)
        }
        try send("limit")
        for _ in 0..<3 {
            let item = try await invitation()
            s.answerTest(item,allow:true)
            simulate(item.id)
        }
        try await finish(.uncertain,round:3)
        precondition(reviews==3 && s.thread.messages.last?.runs.last?.status=="denied")
        try send("missing")
        try await finish(.missing,round:0)
    }

    static func main() async throws {
        let fm=FileManager.default
        if CommandLine.arguments.last=="--offline" {
            guard let launcher=Bundle.main.url(forResource:"evren_agent",withExtension:"py"),
                  try String(contentsOf:launcher,encoding:.utf8)==worker else { fatalError("Unexpected worker") }
            try await run()
            return
        }
        let root=fm.temporaryDirectory.appendingPathComponent("Yorunge-PlayTests-"+UUID().uuidString)
        try fm.createDirectory(at:root,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:root) }
        try worker.write(to:root.appendingPathComponent("evren_agent.py"),atomically:false,encoding:.utf8)
        let child=Process()
        let binary=root.appendingPathComponent("PlaySessionTests")
        try fm.copyItem(at:Bundle.main.executableURL!,to:binary)
        child.executableURL=binary
        child.arguments=["--offline"]
        try child.run()
        child.waitUntilExit()
        precondition(child.terminationStatus==0)
        print("OK visual play consent, bounded retries, stale evidence, mutation, cancellation and private archive")
    }
}
