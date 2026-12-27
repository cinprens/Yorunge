import Foundation

@main @MainActor struct LongContextTests {
    static let target=UnslothTarget(address:"http://127.0.0.1:8888/v1",model:"synthetic/Qwen-Context")
    static let worker="""
    import sys, json, time
    def emit(**bits):
        print(json.dumps(bits),flush=True)
    job=json.loads(sys.stdin.buffer.readline())
    assert job["model"]=="synthetic/Qwen-Context" and job["autoCompact"] is True and job["contextLimit"]==48384
    assert job["workspaceTools"] is True and job["agent"] is True
    assert len(job["messages"])<=17 and job["messages"][-1]["role"]=="user"
    assert "Mercan" in job["messages"][-1]["content"]
    assert "SIR_OMEGA" not in str(job)
    if "Gözlem panelini kur" in job["messages"][-1]["content"] and "Son sayfayı doğrula" in job["messages"][-1]["content"]:
        emit(type="plan",steps=["İlk sayfayı kur","Son sayfayı doğrula"],statuses=["completed","completed"])
        emit(type="result",result="İkinci yanıt")
    else:
        emit(type="context_compacted",groups=1,before=62000,after=29000)
        emit(type="context_compacted",groups=2,before=55000,after=19000)
        emit(type="context_compacted",groups=0,before=-1,after=42000)
        emit(type="plan",steps=["İlk sayfayı kur","Son sayfayı doğrula"],statuses=["completed","in_progress"])
        time.sleep(15)
    """
    static func wait(_ ready:()->Bool) async throws {
        for _ in 0..<400 {
            if ready() {return}
            try await Task.sleep(for:.milliseconds(20))
        }
        throw Problem("Görev notu testi zaman aşımı")
    }
    static func session(_ dir:URL) async throws {
        let store=LocalLibrary(directory:dir.appendingPathComponent("profile"))
        func studio()->Studio {
            let s=Studio(library:store,index:SemanticIndex(embed:{_ in fatalError("No RAG")}))
            s.applyUnslothProfile(target)
            s.change(.unsloth)
            s.version="fixture"
            return s
        }
        let s=studio()
        let project=dir.appendingPathComponent("Project",isDirectory:true)
        try FileManager.default.createDirectory(at:project,withIntermediateDirectories:false)
        s.folder(project)
        s.setAgentMode(true)
        s.thread.contextFallback=48384
        precondition(s.compactionEnabled && s.keepsTaskNotes && !s.autoRecallActive)
        func pair(_ question:String,_ answer:String) {
            s.thread.messages.append(Post(user:true,body:question,ready:true))
            s.thread.messages.append(Post(user:false,body:answer,model:target.model,ready:true))
        }
        pair("Kısa ad Mercan olsun","Mercan adını seçtik.")
        pair("Şifre: SIR_OMEGA","Dikkat")
        for i in 1...12 {pair("Soru \(i)","Yanıt \(i)")}
        let original=s.thread.messages.map(\.body)
        s.rememberUnsloth()
        precondition(!s.needsConsent)
        s.setCompaction(false)
        precondition(s.needsConsent && s.prepareConversation("Sor").window==nil)
        precondition(!s.requestMessages("Sor").description.contains("Mercan"))
        var job=[String:Any]()
        try s.configureAgentJob(&job)
        precondition(job["autoCompact"]==nil && job["contextLimit"]==nil)
        s.setCompaction(true)
        precondition(!s.needsConsent)
        let prompt="Gözlem panelini kur. Terminal kullanma."
        s.thread.draft=prompt
        let prep=s.prepareConversation(prompt)
        precondition(prep.window?.compactedPairs==6 && prep.messages.last?["content"]?.hasSuffix(prompt)==true)
        precondition(prep.resumed==nil && s.taskNote==nil)
        s.send()
        try await wait{s.thread.messages.last?.plan != nil || !s.active}
        let rows=s.thread.messages.last!.runs.filter{$0.name=="compact"}
        precondition(s.active && rows.count==2 && rows.last?.detail.contains("19000")==true)
        precondition(s.thread.messages.count==original.count+2)
        s.flush()
        let interrupted=try store.load()!.current
        precondition(interrupted.messages.last?.problem=="Durduruldu." && interrupted.messages.last?.runs.isEmpty==true)
        precondition(interrupted.messages.last?.plan==nil && interrupted.taskCheckpoint?.open==["Son sayfayı doğrula"])
        precondition(interrupted.taskCheckpoint?.goal==prompt && interrupted.taskCheckpoint?.unfinished==true)
        precondition(interrupted.messages.dropLast(2).map(\.body)==original)
        s.stop()
        s.flush()

        let next=studio()
        precondition(next.taskNote?.completed==["İlk sayfayı kur"] && next.taskNote?.open==["Son sayfayı doğrula"])
        precondition(!next.active && next.needsConsent && next.review==nil && !next.autoApprovalEnabled && next.invitation==nil)
        precondition(next.prepareConversation("Başka bir soru").resumed==nil)
        precondition(next.prepareConversation("Devam etme").resumed==nil)
        precondition(next.prepareConversation("Kısa görev",original:"abi devam").resumed != nil)
        next.thread.draft="Benim taslağım"
        next.resumeTask()
        precondition(next.thread.draft=="Benim taslağım")
        next.thread.draft=""
        next.resumeTask()
        precondition(!next.thread.draft.isEmpty && !next.active)
        let continuation=next.prepareConversation(next.currentPrompt)
        precondition(continuation.resumed?.goal==prompt)
        precondition(continuation.messages.last?["content"]?.contains("Son sayfayı doğrula")==true)
        next.send(confirm:true)
        try await wait{!next.active}
        precondition(next.thread.messages.last?.body=="İkinci yanıt" && next.taskNote?.goal==prompt)
        precondition(next.taskNote?.open==[] && next.taskNote?.completed.count==2)
        precondition(next.thread.messages.last?.runs.filter{$0.name=="task_note"}.count==1)
        next.flush()
        let again=studio()
        precondition(again.taskNote?.goal==prompt && !again.canResumeTask)
        let history=again.thread.messages.map(\.body)
        again.forgetTaskNote()
        again.flush()
        let clean=try store.load()!.current
        precondition(clean.taskCheckpoint==nil && clean.messages.map(\.body)==history)
        again.setAgentMode(true,direct:true)
        precondition(!again.compactionEnabled && !again.requestMessages("Devam et").description.contains("Mercan"))
        again.setAgentMode(true)
        again.profile.rememberChats=false
        precondition(!again.keepsTaskNotes && again.prepareConversation("Devam et").window==nil)
        again.flush()
        let forgotten=try store.load()!
        precondition(forgotten.current.messages.isEmpty && forgotten.saved.isEmpty)
    }
    static func main() async throws {
        let fm=FileManager.default
        if CommandLine.arguments.last=="--fixture" {
            guard let script=Bundle.main.url(forResource:"evren_agent",withExtension:"py"),
                  try String(contentsOf:script,encoding:.utf8)==worker else {fatalError("Missing temporary fixture")}
            try await session(script.deletingLastPathComponent())
            return
        }
        let dir=fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("Yorunge-notes-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer {try? fm.removeItem(at:dir)}
        try worker.write(to:dir.appendingPathComponent("evren_agent.py"),atomically:false,encoding:.utf8)
        let exe=dir.appendingPathComponent("LongContextTests")
        try fm.copyItem(at:Bundle.main.executableURL!,to:exe)
        let proc=Process()
        proc.executableURL=exe
        proc.arguments=["--fixture"]
        try proc.run()
        proc.waitUntilExit()
        precondition(proc.terminationStatus==0)
        print("OK long EVREN context, interrupted progress, resume draft, no grant replay and conversation preservation")
    }
}
