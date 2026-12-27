import Foundation

@main @MainActor struct UnslothAgentSession {
    private static func wait(_ s:Studio, until condition:()->Bool) async throws {
        for _ in 0..<500 {
            if condition() {return}
            if !s.active {break}
            try await Task.sleep(nanoseconds:20_000_000)
        }
        fatalError("Unexpected session state: \(s.phase), \(s.note), \(s.thread.messages.last?.problem ?? "")")
    }

    static func main() async throws {
        // Never use installed launchers, credentials, or a real model in this test.
        let source = URL(fileURLWithPath:#filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/UnslothAgentWorker.py")
        let fixture = try Data(contentsOf:source)
        guard let agent=Bundle.main.url(forAuxiliaryExecutable:"yorunge-local"),
              let evren=Bundle.main.url(forResource:"evren_agent",withExtension:"py"),
              let plan=Bundle.main.url(forResource:"evren-yerel",withExtension:"py"),
              try Data(contentsOf:agent)==fixture, try Data(contentsOf:evren)==fixture,
              try Data(contentsOf:plan)==fixture
        else {fatalError("Install the offline worker in the isolated test bundle")}
        let files=FileManager.default
        let root=files.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("Yorunge-unsloth-ui-"+UUID().uuidString,isDirectory:true)
        try files.createDirectory(at:root,withIntermediateDirectories:false)
        defer {try? files.removeItem(at:root)}

        let target=UnslothTarget(address:"http://192.168.5.24:8888/v1",model:"synthetic/Qwen4-Agent")
        let s=Studio(index:SemanticIndex(embed:{_ in fatalError("Unexpected embedding request")}))
        s.change(.unsloth)
        s.applyUnslothProfile(target)
        precondition(s.agentMode && s.evrenAgentMode && !s.ready && s.version.isEmpty)
        s.version="test"
        precondition(s.ready)
        var legacy=ThreadData(mode:.unsloth,model:target.model,unsloth:target)
        legacy.messages=[Post(user:true,body:"Eski soru",ready:true),Post(user:false,body:"Eski yanıt",ready:true)]
        let restored=try JSONDecoder().decode(ThreadData.self,from:JSONEncoder().encode(legacy))
        precondition(restored.unslothAgent==nil && !restored.prefersUnslothAgent)
        s.folder(root)
        // The first appended message must not turn a new agent chat into a
        // legacy plan chat. A one-time send grant cannot follow a mode switch.
        s.thread.draft="İlk istek"
        s.send(confirm:true)
        try await wait(s) {!s.active}
        precondition(s.thread.messages.last?.body=="İlk yanıt" && s.thread.unslothAgent==true && s.evrenAgentMode)
        precondition(!s.needsConsent && !s.remembersUnsloth)
        s.setAgentMode(true,direct:true)
        precondition(!s.evrenAgentMode && s.agentMode && s.needsConsent)
        s.setAgentMode(false)
        precondition(s.ready && !s.agentMode && !s.evrenAgentMode && s.isUnsloth && s.needsConsent)
        s.rememberUnsloth()
        s.thread.draft="Plan kontrolü"
        s.send()
        try await wait(s) {!s.active}
        precondition(s.thread.messages.last?.body=="EVREN planı" && s.remembersUnsloth)

        try await checkAgent(s,root:root,direct:false)
        try await checkAgent(s,root:root,direct:true)
        let contents=try files.contentsOfDirectory(atPath:root.path)
        precondition(contents.isEmpty)

        // Revoking one mode's network grant must leave the other two intact.
        precondition(s.unslothGrants.count==3)
        s.forgetUnsloth(currentOnly:true)
        precondition(s.needsConsent && s.unslothGrants.count==2)
        s.setAgentMode(true)
        precondition(s.evrenAgentMode && !s.ready && s.remembersUnsloth)
        s.version="test"
        precondition(s.ready && !s.needsConsent)
        s.forgetUnsloth(currentOnly:true)
        precondition(s.needsConsent && s.unslothGrants.count==1)
        s.setAgentMode(false)
        precondition(!s.agentMode && s.remembersUnsloth)
        s.setAgentMode(true,direct:true)
        precondition(s.needsConsent && !s.evrenAgentMode)
        s.new()
        precondition(s.evrenAgentMode && s.thread.directAgent != true)
        try await checkClients(s,root:root)
        print("OK Unsloth EVREN default, direct and plan isolation, interleaved helpers, scoped approvals, rejection and cancellation")
    }

    private static func checkClients(_ s:Studio,root:URL) async throws {
        let fixture = URL(fileURLWithPath:#filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/UnslothAgentWorker.py")
        guard let bridge=Bundle.main.url(forResource:"cli_bridge",withExtension:"py"),
              try Data(contentsOf:bridge)==Data(contentsOf:fixture) else {fatalError("Expected local CLI fixture")}
        s.folder(root)
        s.version=""
        s.setAgentMode(true,cli:.codex)
        precondition(s.evrenAgentMode && !s.ready)
        await s.refreshCLIs()
        precondition(s.cliVersions.count==2 && !s.checkingCLIs)
        for client in ExternalCLI.allCases {
            s.setAgentMode(true,cli:client)
            precondition(s.externalCLI==client && s.ready && s.agentMode && !s.evrenAgentMode)
            precondition(s.connectionLabel==client.title && s.needsConsent && !s.remembersUnsloth)
            precondition(s.nativeAgentMode && s.imageEnabled && !s.autoApprovalEnabled && s.compactionEnabled)
            precondition(s.canPlayTest && s.taskNote==nil && s.consentText.contains(client.title))
            precondition(s.consentScope.contains(s.cliVersions[client]!))
            s.chooseTeam(.manual,selected:[.developer,.qa],peerReview:true)
            s.thread.contextFallback=32768
            s.chooseThinking(.ultra)
            let image=Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO++pO8AAAAASUVORK5CYII=")!
            s.addImageData(image)
            for _ in 0..<300 where s.importingImages {try await Task.sleep(for:.milliseconds(10))}
            precondition(s.draftImages.count==1)
            s.thread.draft=client.rawValue
            s.send(confirm:true,remember:true)
            try await wait(s) {s.review != nil}
            guard let approval=s.review else {fatalError("Missing manual action")}
            s.setAgentMode(true)
            precondition(s.externalCLI==client && s.review==approval && s.evrenTurn==1)
            s.decide(approval,allow:false)
            try await wait(s) {!s.active}
            let post=s.thread.messages.last!
            precondition(post.cli==client && post.body==client.rawValue+" onay bekledi." && post.problem.isEmpty)
            precondition(post.runs.contains{$0.name=="cli" && $0.label.contains(client.title)})
            precondition(post.runs.contains{$0.name=="cli" && $0.label==client.title+" · Uyarı" && $0.detail=="Uzman uyarısı"})
            precondition(!post.runs.contains{$0.detail=="WRONG"})
            precondition(post.plan?.completed==1 && post.contextUsage?.total==314 && post.thinking == .ultra)
            precondition(post.team?.roles==[.developer,.qa] && post.peerReview == .assessing)
            precondition(post.runs.filter(\.helper).count==3 && post.runs.contains{$0.reviewOf == .developer})
            precondition(s.taskNote?.open==["Düzelt"] && s.performance.samples.last?.compactions==1)
            precondition(s.remembersUnsloth && s.performance.samples.last?.route == (client == .codex ? .codexCLI:.claudeCode))
            let saved=try JSONDecoder().decode(ThreadData.self,from:JSONEncoder().encode(s.thread))
            precondition(saved.cli==client && saved.messages.last?.cli==client)
            precondition(saved.taskCheckpoint?.matches(saved)==true)
            s.requestPlayTest(true)
            s.thread.draft="test-"+client.rawValue
            s.send()
            try await wait(s) {s.invitation != nil}
            guard let invitation=s.invitation,invitation.test.visual else {fatalError("Missing visual test")}
            s.answerTest(invitation,allow:false)
            try await wait(s) {!s.active}
            precondition(s.thread.messages.last?.body=="Test reddedildi.")
            precondition(s.thread.messages.last?.runs.last?.status=="denied")
            s.setCompaction(false)
            precondition(!s.remembersUnsloth && s.needsConsent && s.taskNote==nil)
            s.setCompaction(true)
            precondition(s.remembersUnsloth)
        }
        s.new()
        precondition(s.externalCLI == .claude)
        // Only this approved, disposable test root is eligible for auto mode.
        let fm=FileManager.default
        let workspace=URL(fileURLWithPath:fm.currentDirectoryPath).resolvingSymlinksInPath()
            .appendingPathComponent("work/YorungeNative-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:workspace,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        defer {try? fm.removeItem(at:workspace)}
        s.folder(workspace)
        for next:ExternalCLI? in [.codex,.claude,nil] {
            s.setAutoApproval(true)
            precondition(s.autoApprovalEnabled)
            s.requestPlayTest(true)
            s.setAgentMode(true,cli:next)
            precondition(!s.autoApprovalEnabled && !s.verifyPreview && s.externalCLI==next)
        }
        s.setAgentMode(true)
        precondition(s.evrenAgentMode && s.externalCLI==nil && !s.ready)
        print("OK native CLI discovery, scoped consent, images, plan, context, roles, peer review, preview, approval reset and EVREN return")
    }

    private static func checkAgent(_ s:Studio,root:URL,direct:Bool) async throws {
        s.setAgentMode(true,direct:direct)
        s.version=""
        precondition(s.agentMode && s.evrenAgentMode != direct && s.ready==direct)
        if !direct {s.version="test"}
        precondition(s.ready && s.isUnsloth && !s.local && !s.usesLMStudio)
        precondition(!s.remembersUnsloth && s.needsConsent)
        s.thread.draft=direct ? "Doğrudan ajan kontrolü":"EVREN ajan kontrolü"
        s.send()
        precondition(s.showConsent && !s.active && s.review==nil)
        s.showConsent=false
        s.send(confirm:true,remember:true)
        precondition(s.active && s.remembersUnsloth)
        try await wait(s) {s.review != nil}
        let create=s.review!
        precondition(create.name=="create_file" && create.path=="not.txt" && create.preview=="+ilk")
        let helpers=s.thread.messages.last!.runs.filter(\.helper)
        precondition(helpers.map(\.status)==["done","done"] && helpers.map(\.count)==[1,0])
        precondition(helpers[0].detail.contains("Kod raporu") && helpers[1].detail.contains("Test raporu"))

        // An active request cannot be switched to plan mode. Wrong and stale
        // identifiers must never authorize the current preview or consume stdin.
        s.setAgentMode(false)
        precondition(s.agentMode && s.evrenAgentMode != direct && s.review?.id==create.id)
        let fake=ActionReview(id:UUID().uuidString,name:create.name,root:create.root,path:create.path,preview:create.preview)
        s.decide(fake,allow:true)
        let tampered=ActionReview(id:create.id,name:create.name,root:create.root,path:create.path,preview:"+different")
        s.decide(tampered,allow:true)
        precondition(s.review==create)
        s.decide(create,allow:true)
        precondition(s.review==nil)
        try await wait(s) {s.review != nil}
        let edit=s.review!
        precondition(edit.id != create.id && edit.name=="edit_file" && edit.preview=="-ilk\n+son")
        s.decide(create,allow:true)
        precondition(s.review?.id==edit.id)
        s.decide(edit,allow:true)
        try await wait(s) {s.review != nil}
        let command=s.review!
        precondition(command.shell && command.preview=="printf son" && command.root==root.path)
        precondition(command.id != edit.id && command.id != create.id)
        s.decide(command,allow:false)
        try await wait(s) {!s.active}
        let reply=s.thread.messages.last!
        precondition(reply.ready && reply.problem.isEmpty && reply.body=="Komut reddedildi." && reply.tokens==13)
        precondition(reply.runs.filter(\.mutation).map(\.status)==["done","done","denied"])
        if !direct {
            let status=reply.runs.first {$0.name=="cli"}
            let blocked=reply.runs.first {$0.name=="denied"}
            precondition(status?.status=="done" && status?.detail=="Geçici proje hazır.")
            precondition(blocked?.status=="denied" && blocked?.detail=="Yerleşik komut engellendi.")
        }

        s.thread.draft="Durdur"
        s.send()
        try await wait(s) {s.review != nil}
        let pending=s.review!
        precondition(pending.shell && pending.id != command.id)
        s.stop()
        s.decide(pending,allow:true)
        precondition(!s.active && s.review==nil && s.thread.messages.last?.runs.last?.status=="stopped")
        let interrupted=s.thread.messages.last!.id
        s.thread.draft="tamam"
        s.recoverRequest(interrupted)
        precondition(s.thread.draft=="tamam" && !s.active)
        s.thread.draft=""
        s.recoverRequest(interrupted)
        precondition(s.thread.draft=="Durdur" && !s.active && s.review==nil && s.evrenTurn==0)
        s.thread.draft="Yanlış kök"
        s.send()
        try await wait(s) {!s.active}
        precondition(s.review==nil && !s.note.isEmpty && s.thread.messages.last?.runs.last?.status=="stopped")
    }
}
