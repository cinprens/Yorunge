import Foundation

@main @MainActor struct BrainSessionTests {
    static func main() async throws {
        let suite="local.yorunge.brain.tests."+UUID().uuidString
        let defaults=UserDefaults(suiteName:suite)!
        defer {defaults.removePersistentDomain(forName:suite)}
        let fm=FileManager.default
        let base=fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer {try? fm.removeItem(at:base)}
        let root=base.appendingPathComponent("Proje",isDirectory:true)
        let dir=base.appendingPathComponent("db")
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        let file=root.appendingPathComponent("parser.ts")
        try Data("export function parseOrders() { return INVALID_STRUCTURE }".utf8).write(to:file)
        let store=try ProjectBrain(root:root,directory:dir)
        let studio=Studio(index:SemanticIndex(embed:{_ in fatalError("Unexpected embedding call")}),
                          consentDefaults:defaults,brainDirectory:dir)
        let local=ThreadData(mode:.local,model:"qwen-local",agent:true,root:root)
        studio.thread=local
        let brain=studio.brain
        let answer=Post(user:false,body:"`parser.ts:1` içinde `INVALID_STRUCTURE` bulunmadı.",ready:true)
        brain.audit(answer,root:root)
        precondition(brain.checking==nil && brain.options(root)==nil && studio.brainAccess==nil)
        let direct=try await brain.worker.inspect(answer.body,brain:store,indexed:false)
        precondition(direct.warnings>0 && !fm.fileExists(atPath:dir.path))

        let map=try await brain.worker.refresh(store)
        let snapshot=map.files.first!
        var options=BrainOptions(scope:store.scope)
        brain.configure(root,options:options)
        let note=ProjectNote(id:UUID(),date:Date(),category:.decision,text:"Ayrı kuyruk kararı",path:snapshot.path,digest:snapshot.digest)
        _=try store.editNotes{$0.append(note)}
        let saved=try store.notes()
        precondition(saved.first?.id==note.id && !note.outdated(in:map))
        let bytes=try Data(contentsOf:dir.appendingPathComponent(store.scope+".notes"))
        precondition(bytes.range(of:Data(note.text.utf8))==nil)
        let receiver=studio.brainReceiver!
        let hint=try await brain.worker.hint(root:root,directory:dir,scope:store.scope,receiver:receiver,query:"parseOrders")
        precondition(studio.currentHint(hint)==nil && studio.brainAccess==nil)
        options.receiver=receiver
        brain.configure(root,options:options)
        let reopened=BrainModel(directory:dir,defaults:defaults)
        precondition(reopened.options(root)==options && reopened.options(base)==nil)
        let prompt=studio.prepareConversation("incele",projectMap:studio.currentHint(hint)).messages.last!["content"]!
        precondition(prompt.contains("parser.ts") && !prompt.contains(note.text) && !prompt.contains("INVALID_STRUCTURE"))
        studio.thread.host="192.168.1.2:1234"
        precondition(studio.brainTarget != nil && studio.currentHint(hint)==nil)
        studio.thread=local
        studio.thread.model="another"
        precondition(studio.currentHint(hint)==nil)
        studio.thread=local
        studio.thread.agent=false
        precondition(studio.brainReceiver==nil)
        studio.thread.mode = .evren
        precondition(studio.needsConsent && studio.brainAccess==nil && !studio.autoRecallActive)
        precondition(studio.prepareConversation("incele",projectMap:hint.text).messages.last!["content"]=="incele")

        studio.thread=local
        brain.audit(answer,root:root)
        for _ in 0..<200 where brain.checking != nil {try await Task.sleep(for:.milliseconds(10))}
        precondition(brain.result?.post==answer.id && brain.result!.report.warnings>0 && brain.issue==nil)
        brain.audit(answer,root:root)
        studio.thread=ThreadData()
        try await Task.sleep(for:.milliseconds(100))
        precondition(brain.result==nil && brain.issue==nil && brain.checking==nil)
        options.audit=false
        brain.configure(root,options:options)
        brain.audit(answer,root:root)
        precondition(brain.checking==nil)
        try Data("export function parseOrders() {}".utf8).write(to:file)
        let newer=try await brain.worker.refresh(store)
        precondition(note.outdated(in:newer))
        let target=UnslothTarget(address:"http://192.168.9.17:8888/v1",model:"synthetic/Qwen")
        studio.applyUnslothProfile(target)
        studio.thread=ThreadData(mode:.unsloth,model:target.model,unsloth:target,root:root,unslothAgent:true)
        precondition(studio.brainTarget==target.address && studio.brainAccess==nil)
        studio.rememberUnsloth()
        precondition(studio.remembersUnsloth)
        options.receiver=studio.brainReceiver
        brain.configure(root,options:options)
        precondition(studio.brainAccess != nil && !studio.remembersUnsloth && studio.needsConsent)
        studio.thread.unslothAgent=false
        precondition(studio.brainReceiver==nil)
        brain.configure(root,options:nil)
        try await brain.worker.clear(store)
        let remaining=try store.notes()
        precondition(remaining.isEmpty && brain.options(root)==nil)
        try fm.moveItem(at:root,to:base.appendingPathComponent("old"))
        try fm.createDirectory(at:root,withIntermediateDirectories:false)
        studio.thread=local
        brain.configure(root,options:BrainOptions(scope:store.scope,receiver:receiver))
        precondition(studio.currentHint(hint)==nil)
        do {
            _=try await brain.worker.hint(root:root,directory:dir,scope:store.scope,receiver:receiver,query:"parseOrders")
            fatalError("Accepted a replaced project folder")
        } catch {}
        print("OK offline audits, private notes, context consent, stale scope, cancellation, reset")
    }
}
