import Foundation

@main @MainActor struct ConsentTests {
    nonisolated static let target = UnslothTarget(address:"http://192.168.9.17:8888/v1",model:"synthetic/Qwen")

    static func main() throws {
        // Only Unsloth is exercised through send(). Without a relay, those
        // attempts stop before a subprocess, credential lookup or network call.
        precondition(Bundle.main.url(forResource:"evren-yerel",withExtension:"py") == nil)
        let suite = "local.yorunge.tests.consent." + UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let files = FileManager.default
        let root = files.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try files.createDirectory(at:root,withIntermediateDirectories:false)
        defer { try? files.removeItem(at:root) }

        func reopen(_ endpoint:UnslothTarget = target) -> Studio {
            let s = Studio(index:SemanticIndex(embed:{ _ in fatalError("Unexpected embedding request") }),
                           consentDefaults:UserDefaults(suiteName:suite)!)
            s.version = "test"
            s.applyUnslothProfile(endpoint)
            s.change(.unsloth)
            s.profile.name = "Deneme"
            s.profile.instructions = "Özel notlar"
            precondition(s.ready && s.external && s.isUnsloth && !s.autoRecallActive)
            return s
        }

        let first = reopen()
        precondition(first.canRememberUnsloth && !first.remembersUnsloth && first.needsConsent)
        first.thread.draft = "Tek sohbet"
        first.send()
        precondition(first.showConsent && !first.active)
        first.showConsent = false
        first.send(confirm:true)
        precondition(!first.active && !first.note.isEmpty && !first.needsConsent && !first.remembersUnsloth)
        precondition(reopen().needsConsent)
        first.new()
        precondition(first.needsConsent)
        first.thread.draft = "Kalıcı izin"
        first.send(confirm:true,remember:true)
        precondition(!first.active && first.remembersUnsloth && !first.needsConsent)
        first.new()
        precondition(first.remembersUnsloth && !first.needsConsent)

        let next = reopen()
        precondition(next.remembersUnsloth && !next.needsConsent)
        next.thread.draft = "Yeni sohbet"
        next.send()
        precondition(!next.showConsent && !next.active && !next.note.isEmpty)
        next.folder(root)
        precondition(!next.remembersUnsloth && next.needsConsent)
        next.rememberUnsloth()
        precondition(next.remembersUnsloth && !next.needsConsent)
        precondition(next.safeTerminalEnabled && next.consentText.contains("Güvenli terminal"))
        next.setSafeTerminal(false)
        precondition(!next.remembersUnsloth && next.needsConsent && !reopen().safeTerminalEnabled)
        next.rememberUnsloth()
        next.setSafeTerminal(true)
        precondition(reopen().safeTerminalEnabled && next.remembersUnsloth && !next.needsConsent)
        next.profile.autoRecall = true
        precondition(next.autoRecallActive && !next.remembersUnsloth && next.needsConsent)
        next.rememberUnsloth()
        next.profile.shareWithModel = true
        precondition(!next.remembersUnsloth && next.needsConsent)
        next.rememberUnsloth()
        next.profile.autoRecall = false
        precondition(!next.remembersUnsloth && next.needsConsent)
        next.profile.shareWithModel = false
        precondition(next.remembersUnsloth && !next.needsConsent)

        let scoped = reopen()
        precondition(scoped.remembersUnsloth && !scoped.needsConsent)
        scoped.folder(root)
        precondition(scoped.remembersUnsloth && !scoped.needsConsent)
        scoped.profile.autoRecall = true
        precondition(scoped.remembersUnsloth && !scoped.needsConsent)
        scoped.profile.shareWithModel = true
        precondition(scoped.remembersUnsloth && !scoped.needsConsent)
        scoped.folder(nil)
        precondition(!scoped.remembersUnsloth && scoped.needsConsent)

        let alternatives = [
            UnslothTarget(address:"https://192.168.9.17:8888/v1",model:target.model),
            UnslothTarget(address:"http://192.168.9.18:8888/v1",model:target.model),
            UnslothTarget(address:"http://192.168.9.17:8889/v1",model:target.model),
            UnslothTarget(address:target.address,model:"synthetic/Qwen-8B")
        ]
        for alternative in alternatives {
            let s = reopen(alternative)
            precondition(!s.remembersUnsloth && s.needsConsent)
            s.rememberUnsloth()
            precondition(!reopen(alternative).needsConsent)
        }
        let stale = reopen()
        stale.applyUnslothProfile(alternatives[0])
        precondition(stale.unslothChanged && !stale.canRememberUnsloth)
        stale.applyUnslothProfile(nil)
        precondition(!stale.canRememberUnsloth)

        let isolated = reopen()
        isolated.key = true
        isolated.serverUp = true
        isolated.remoteModels = [target.model]
        isolated.localModels = [target.model]
        for mode in [Engine.local,.evrenLocal,.evren] {
            isolated.thread = ThreadData(mode:mode,host:"192.168.9.17:8888",model:target.model)
            precondition(isolated.ready && isolated.external && isolated.needsConsent)
            precondition(!isolated.canRememberUnsloth && !isolated.remembersUnsloth)
            isolated.rememberUnsloth()
            precondition(isolated.needsConsent)
        }
        isolated.thread = ThreadData(mode:.local,host:"127.0.0.1:1234",model:target.model)
        precondition(!isolated.external && !isolated.needsConsent)

        let oneScope = reopen()
        oneScope.folder(root)
        oneScope.forgetUnsloth(currentOnly:true)
        precondition(oneScope.needsConsent && !oneScope.remembersUnsloth)
        let rechecked = reopen()
        precondition(rechecked.remembersUnsloth && !rechecked.needsConsent)
        rechecked.folder(root)
        precondition(!rechecked.remembersUnsloth && rechecked.needsConsent)
        rechecked.profile.autoRecall=true
        precondition(rechecked.remembersUnsloth)
        precondition(reopen(alternatives[0]).remembersUnsloth)

        first.forgetUnsloth()
        precondition(!first.remembersUnsloth && first.needsConsent)
        for endpoint in [target] + alternatives { precondition(reopen(endpoint).needsConsent) }
        let cleared = reopen()
        cleared.folder(root)
        precondition(cleared.needsConsent)
        cleared.profile.autoRecall = true
        precondition(cleared.needsConsent)
        cleared.profile.shareWithModel = true
        precondition(cleared.needsConsent)

        let temporary = reopen()
        temporary.thread.draft = "Geçici izin"
        temporary.send(confirm:true)
        precondition(!temporary.needsConsent)
        temporary.forgetUnsloth()
        precondition(temporary.needsConsent)
        print("OK per-chat and remembered consent, endpoint, model, project and sharing isolation, revocation and other engines")
    }
}
