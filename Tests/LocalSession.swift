import Foundation

@main struct TestRelay {
    @MainActor static func main() async throws {
        let fm=FileManager.default
        let temp=fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer {try? fm.removeItem(at:temp)}
        let project=temp.appendingPathComponent("project",isDirectory:true)
        let dir=temp.appendingPathComponent("cache")
        try fm.createDirectory(at:project,withIntermediateDirectories:true)
        try Data("let value = 1".utf8).write(to:project.appendingPathComponent("main.swift"))
        let store=try ProjectBrain(root:project,directory:dir)
        let s = Studio(brainDirectory:dir), id = "test/qwen-model"
        let lmHost = s.thread.host
        s.localModels=["another",id]; s.serverUp=true; s.thread.model=id
        s.remoteModels=["cloud-model"];s.version="0.2.0-alpha.9.3"; s.key=false
        s.thread.messages=[Post(user:true,body:"private old message"),Post(user:false,body:"old data",ready:true)]
        let original = s.thread.id
        s.change(.evrenLocal)
        precondition(s.ready && !s.agentMode && s.models==["another",id] && s.thread.model==id)
        precondition(s.thread.messages.isEmpty && s.saved.first?.id==original)
        s.thread.host="192.168.5.24:8123"
        s.folder(project)
        s.brain.configure(project,options:BrainOptions(scope:store.scope))
        s.thread.draft="ilk istek"
        s.visualRequest = .kind(.flow)
        s.send()
        precondition(s.showConsent && !s.active && s.consentText.contains("8123"))
        precondition(s.visualRequest == .kind(.flow))
        s.showConsent=false
        s.send(confirm:true)
        precondition(s.active, "error " + s.note)
        for _ in 0..<100 where s.active {try await Task.sleep(nanoseconds:50_000_000)}
        guard let reply = s.thread.messages.last else { fatalError("Missing reply") }
        precondition(reply.visualRequested == true && s.visualRequest == .automatic)
        precondition(s.thread.messages.first?.body == "ilk istek")
        precondition(reply.body=="İletildi" && reply.problem.isEmpty, "reply=\(reply)")
        precondition(reply.runs.count==1 && reply.runs[0].elapsed==7)
        precondition(reply.runs[0].detail=="Oku" && reply.runs[0].label.contains("ornek.txt"))
        for _ in 0..<200 where s.brain.checking != nil {try await Task.sleep(for:.milliseconds(10))}
        precondition(s.brain.result?.post==reply.id && s.brain.issue==nil)
        s.thread.draft="satır denetimi"
        s.send()
        for _ in 0..<200 where s.active || s.brain.checking != nil {try await Task.sleep(for:.milliseconds(25))}
        precondition(s.brain.result?.post==s.thread.messages.last?.id && s.brain.result?.report.warnings==1)
        s.thread.draft="stream test"
        s.send()
        for _ in 0..<100 where s.active {try await Task.sleep(nanoseconds:50_000_000)}
        precondition(s.thread.messages.last?.body == String(repeating:"hızlı yanıt ✓",count:40))
        precondition(s.thread.messages.last?.visualRequested == nil)
        precondition(s.thread.messages.last?.first != nil && s.thread.messages.last?.problem == "")
        s.thread.draft="test failure"
        s.send()
        for _ in 0..<100 where s.active {try await Task.sleep(nanoseconds:50_000_000)}
        precondition(s.thread.messages.last?.problem=="EVREN Yerel · Bağlantı denenmedi.")
        s.thread.host=lmHost
        s.visualRequest = .kind(.donut)
        s.change(.evren)
        precondition(s.visualRequest == .automatic)
        precondition(!s.ready && s.models==["cloud-model"] && !s.agentMode && s.thread.messages.isEmpty)
        s.key=true
        precondition(s.ready)
        s.thread.draft="bulut onayı"
        s.send()
        precondition(s.showConsent && !s.active && s.needsConsent && !s.canRememberUnsloth)
        s.showConsent=false
        s.thread.draft=""
        s.select(s.saved.first!)
        precondition(!s.agentMode && s.thread.mode == .evrenLocal && !s.thread.messages.isEmpty)
        s.change(.local)
        precondition(s.agentMode && s.ready && s.thread.messages.isEmpty)

        precondition(UnslothSetupExit(reason:.exit,status:0) == .saved)
        precondition(UnslothSetupExit(reason:.exit,status:2) == .cancelled)
        precondition(UnslothSetupExit(reason:.exit,status:1) == .failed)
        precondition(UnslothSetupExit(reason:.uncaughtSignal,status:2) == .failed)
        precondition(UnslothSetupExit(reason:.uncaughtSignal,status:15) == .failed)
        let empty = try UnslothTarget.parse("{}")
        precondition(empty == nil)
        let a = try UnslothTarget.parse(#"{"address":"http://192.168.1.20:8000/v1","model":"unsloth/chat"}"#)!
        let b = try UnslothTarget.parse(#"{"address":"https://192.168.1.20:8000/v1","model":"unsloth/chat"}"#)!
        for invalid in [
            #"{"address":"https://host:443/v1","model":"other"}"#,
            #"{"address":"http://key@127.0.0.1:1234/v1","model":"other"}"#,
            #"{"address":"http://127.0.0.1:1234/v1","model":"--flag"}"#,
            #"{"address":"http://127.0.0.1:1234/v1","model":"other","extra":"metadata"}"#
        ] {
            precondition((try? UnslothTarget.parse(invalid)) == nil)
        }
        s.change(.unsloth)
        precondition(!s.ready && !s.usesLMStudio && !s.agentMode && s.models.isEmpty && s.thread.model.isEmpty)
        s.key=false; s.serverUp=false
        s.applyUnslothProfile(a)
        precondition(s.ready && s.models == [a.model] && s.thread.host == lmHost && s.status == "Profil kayıtlı")
        s.thread.draft="ilk Unsloth iletisi"
        s.send()
        precondition(!s.active && s.showConsent && s.consentText.contains(a.address) && s.consentText.contains("şifresiz"))
        s.showConsent=false
        s.thread.messages = [Post(user:true,body:"private Unsloth message"),Post(user:false,body:"reply",ready:true)]
        let previous = s.thread.id
        s.applyUnslothProfile(UnslothTarget(address:a.address,model:"other"))
        precondition(!s.ready && s.models.isEmpty && s.unslothChanged)
        s.applyUnslothProfile(b)
        precondition(!s.ready && s.unslothChanged && s.thread.unsloth == a)
        s.send(confirm:true)
        precondition(!s.active && !s.note.isEmpty && s.thread.messages.count == 2)
        s.new()
        precondition(s.ready && s.thread.unsloth == b && s.thread.messages.isEmpty && s.consentText.contains("HTTPS"))
        s.select(s.saved.first { $0.id == previous }!)
        precondition(!s.ready && s.thread.unsloth == a && s.thread.messages.first?.body == "private Unsloth message")
        s.change(.evren)
        precondition(s.thread.unsloth == nil && s.models == ["cloud-model"] && !s.ready)
        s.change(.local)
        precondition(s.thread.unsloth == nil && s.thread.host == lmHost && s.models == ["another",id])
        print("OK mode isolation, selected model, CLI plan, LAN consent, preflight, key independence, Unsloth profile pinning")
    }
}
