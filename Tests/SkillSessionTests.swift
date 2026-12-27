import Foundation

@main @MainActor struct SkillSessionTests {
    static let recipe = SkillRecipe(title:"Sayaçta tek artış",trigger:"Her tıklamada bir puan eklenmesi istendiğinde",
        steps:["Düğmeyi tek bir olayla dinle.","Puanı olay başına bir kez artır."],
        check:"Düğmeye iki kez basınca puan iki artmalı.")
    static let approved = SkillAudit(verified:true,feedback:"Muşmula kanıtı doğruladı.")

    static func main() async throws {
        // Verify both launchers before asking Studio to discover or start anything.
        let source=URL(fileURLWithPath:#filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/SkillWorker.py")
        let fixture=try Data(contentsOf:source)
        guard let evren=Bundle.main.url(forResource:"evren_agent",withExtension:"py"),
              let bridge=Bundle.main.url(forResource:"cli_bridge",withExtension:"py"),
              try Data(contentsOf:evren)==fixture,try Data(contentsOf:bridge)==fixture,
              Bundle.main.url(forAuxiliaryExecutable:"yorunge-unsloth")==nil
        else {fatalError("Expected isolated skill workers")}

        let fm=FileManager.default
        let root=fm.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("Yorunge-Skills-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:root,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer {try? fm.removeItem(at:root)}
        let page=root.appendingPathComponent("index.html")
        let html=Data("<button>Artır</button><p>Puan 1</p>".utf8)
        try html.write(to:page)
        let separate=root.appendingPathComponent("Yorunge-Skills-Other",isDirectory:true)
        try fm.createDirectory(at:separate,withIntermediateDirectories:false)

        let book=SkillBook(mode:.balanced)
        let s=Studio(index:SemanticIndex(embed:{_ in fatalError("Unexpected memory query")}),skills:book)
        defer { if s.active {s.stop()}; s.cancelLearning() }
        var extractions=[SkillEvidence](),audits=[SkillEvidence]()
        var audit=approved
        var hold=false
        var pending:CheckedContinuation<Void,Never>?
        s.extractOverride={ evidence in
            extractions.append(evidence)
            return recipe
        }
        s.auditOverride={ candidate,evidence in
            precondition(candidate==recipe && !evidence.request.contains("Yörünge becerisi."))
            precondition(evidence.actions==(evidence.proof == .user ? []:["click","expect"]))
            audits.append(evidence)
            if hold {await withCheckedContinuation {pending=$0}}
            return audit
        }
        s.skillEmbedding={ texts in
            precondition(texts.count==2 && texts.last?.hasPrefix("Sayaçta tek artış")==true)
            return texts.map {_ in [1,0]}
        }
        s.change(.unsloth)
        s.applyUnslothProfile(UnslothTarget(address:"http://127.0.0.1:8888/v1",model:"synthetic/Qwen-Skills"))
        s.version="test"
        s.folder(root)
        await s.refreshCLIs()
        precondition(s.ready && s.evrenAgentMode && s.cliVersions.count==2 && s.skillScope != nil)

        func wait(_ condition:()->Bool,line:Int = #line) async throws {
            for _ in 0..<400 {
                if condition() {return}
                try await Task.sleep(for:.milliseconds(15))
            }
            throw Problem("Skill test \(line) \(s.phase) \(s.note) \(s.skillNotice) \(s.thread.messages.last?.problem ?? "")")
        }
        func send(_ name:String) async throws {
            let sensitive=name=="private" ? "Adım ve TC kimlik numaram. ":""
            let prompt=sensitive+"Sayaçta tek artış olsun. Her tıklamada bir puan ekle. "+name
            s.thread.draft=prompt
            s.send(confirm:true)
            precondition(s.active && !s.autoApprovalEnabled)
            if name=="permission" {
                try await wait { s.review != nil || !s.active }
                guard let proposal=s.review else {throw Problem("Missing command approval")}
                precondition(proposal.name=="run_command" && !s.taskApprovalActive)
                s.decide(proposal,allow:false)
            } else if !["fake","describe","recallOff","separate"].contains(name) {
                try await wait { s.invitation != nil || !s.active }
                guard let invite=s.invitation else {throw Problem("Missing preview \(name) \(s.thread.messages.last?.problem ?? "")")}
                precondition(!s.testing && !s.taskApprovalActive && !invite.test.visual)
                s.answerTest(invite,allow:name != "deny")
                if name != "deny" {
                    precondition(s.testing && s.trial?.automatic==false)
                    for i in 1...invite.test.steps.count {s.testStep(invite.id,number:i)}
                    s.finishTest(invite.id,ok:name != "failed",reason:"Fixture")
                }
            }
            try await wait { !s.active && (!s.skillBusy || pending != nil) }
            if let id=s.trial?.id {s.dismissTrial(id)}
            guard let reply=s.thread.messages.last,reply.ready,reply.problem.isEmpty,reply.body.hasSuffix("Test geçti.")
            else {throw Problem("Offline worker failed \(name) \(s.thread.messages.last?.problem ?? "")")}
            let recalled=["reuse","permission"].contains(name)
            precondition(reply.runs.filter{$0.name=="skill"}.count==(recalled ? 1:0))
            precondition(s.thread.messages.dropLast().last?.body==prompt)
        }

        // Only the GUI's completed assertion can supply proof, even if a CLI reports success.
        for name in ["fake","deny","failed","mutated","private"] {
            try await send(name)
            precondition(!s.canTeachSkill && extractions.isEmpty && audits.isEmpty && book.entries.isEmpty,name)
        }
        try await send("pass")
        precondition(book.entries.count==1 && extractions.count==1 && audits.count==1,s.skillNotice)
        let draft=book.entries[0]
        precondition(draft.status == .pending && draft.source == .evrenAgent && draft.verified==1)
        precondition(draft.tools==["test_preview"] && draft.proof == .preview && !s.canTeachSkill)
        precondition(extractions[0].actions==["click","expect"])
        s.teachLastSkill()
        precondition(!s.skillBusy)

        // A different agent must re-audit the exact candidate. A rejection cannot promote it.
        s.setSkillMode(.automatic)
        precondition(s.needsConsent && book.mode == .automatic)
        s.setAgentMode(true,cli:.claude)
        precondition(s.externalCLI == .claude && s.skillScope==draft.scope)
        audit=SkillAudit(verified:false,feedback:"Bu yöntem örnekle örtüşmüyor.")
        try await send("pass")
        precondition(audits.count==2 && extractions.count==1 && book.entries==[draft])
        audit=approved
        try await send("pass")
        let promotion=s.thread.messages.last!.id
        precondition(book.entries.count==1 && book.entries[0].id==draft.id && book.entries[0].status == .active)
        precondition(book.entries[0].verified==2 && book.entries[0].uses==0 && audits.count==3)

        // The worker independently inspects all outgoing messages on every turn.
        for client in [ExternalCLI.codex,.claude,nil] {
            s.setAgentMode(true,cli:client)
            precondition(s.externalCLI==client && s.needsConsent)
            try await send("reuse")
        }
        precondition(book.entries[0].uses==3 && book.entries[0].successes==3 && book.entries[0].verified==5)
        precondition(audits.count==6 && extractions.count==1 && audits.allSatisfy{$0.proof == .preview})
        try await send("permission")
        precondition(!s.canTeachSkill && book.entries[0].uses==4 && book.entries[0].successes==3)
        precondition(audits.count==6 && !s.taskApprovalActive)
        s.setSkillRecall(false)
        precondition(s.needsConsent && !book.recall)
        try await send("recallOff")
        precondition(book.entries[0].uses==4 && s.canTeachSkill)
        s.setSkillRecall(true)
        s.folder(separate)
        precondition(s.skillScope != draft.scope && !s.canTeachSkill)
        try await send("separate")
        precondition(book.entries[0].uses==4 && audits.count==6)
        s.folder(root)
        s.retractSkillEvidence(post:promotion)
        precondition(book.entries[0].verified==4 && book.entries[0].successes==3)
        book.clear()

        // No automatic proof from an answer alone. Explicit teaching is user evidence.
        s.setSkillMode(.manual)
        s.setAgentMode(true,cli:.codex)
        try await send("pass")
        precondition(s.canTeachSkill && book.entries.isEmpty && extractions.count==1)
        try await send("describe")
        precondition(s.canTeachSkill && book.entries.isEmpty && extractions.count==1)
        s.teachLastSkill()
        try await wait {!s.skillBusy}
        precondition(book.entries.count==1 && book.entries[0].source == .codexCLI)
        precondition(book.entries[0].status == .pending && book.entries[0].verified==0)
        precondition(!s.canTeachSkill && audits.last?.proof == .user && extractions.last?.tools==["read_file"])
        book.clear()

        // Make an audit deliberately outlive its page or session. Never commit the stale reply.
        s.setSkillMode(.balanced)
        hold=true
        for changeProject in [false,true] {
            try await send("pass")
            guard let task=s.skillTask,let gate=pending else {throw Problem("Expected suspended audit")}
            pending=nil
            if changeProject {s.folder(separate)}
            else {try Data("<p>Changed</p>".utf8).write(to:page)}
            gate.resume()
            await task.value
            precondition(book.entries.isEmpty && !s.skillBusy)
            try html.write(to:page)
        }
        print("OK skill session across three CLI fixtures, GUI evidence, audit, recall, manual teaching, permissions and stale results")
    }
}
