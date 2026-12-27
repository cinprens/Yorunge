import Foundation

@main @MainActor struct ConnectionTests {
    static func main() throws {
        // Keep the existing LM address. This synchronous test never activates a
        // server, starts a helper, sends a message or writes application defaults.
        let s = Studio(index:SemanticIndex(embed:{ _ in fatalError("Unexpected embedding request") }))
        let address = s.thread.host
        let first = "test/qwen-small", second = "test/qwen-large"
        s.version = "test"
        s.serverUp = true
        s.localModels = [first,second]
        s.thread.model = first
        s.key = true
        s.remoteModels = ["cloud-a","cloud-b"]
        let invalid = "https://example.invalid:1234/v1"

        func seed(draftOnly:Bool = false) {
            s.thread.draft = "Gönderilmemiş taslak\n  \(s.saved.count)"
            if !draftOnly {
                s.thread.messages = [
                    Post(user:true,body:"Eski konuşma",ready:true),
                    Post(user:false,body:"Önceki yanıt",model:s.thread.model,ready:true)
                ]
            }
        }
        func state() throws -> Data {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            return try encoder.encode([s.thread] + s.saved)
        }
        func unchanged(_ operation:() throws -> Void) throws {
            let before = try state()
            try operation()
            let after = try state()
            precondition(before == after, "An unchanged or rejected connection mutated chat history")
        }
        func switchTo(_ mode:Engine, address input:String, model:String, target:UnslothTarget? = nil) throws {
            let previous = s.thread
            let count = s.saved.count
            try s.applyConnection(mode,address:input,model:model)
            precondition(s.thread.id != previous.id && s.thread.mode == mode)
            precondition(s.thread.host == address && s.thread.model == (target?.model ?? model))
            precondition(s.thread.unsloth == target && s.thread.draft.isEmpty && s.thread.messages.isEmpty)
            precondition(s.saved.count == count + 1)
            guard let saved = s.saved.first(where: { $0.id == previous.id }) else { fatalError("Conversation lost") }
            precondition(saved.mode == previous.mode && saved.model == previous.model && saved.host == previous.host)
            precondition(saved.unsloth == previous.unsloth && saved.draft == previous.draft)
            precondition(saved.messages.map(\.id) == previous.messages.map(\.id))
            precondition(saved.messages.map(\.body) == previous.messages.map(\.body))
        }

        seed()
        try unchanged { try s.applyConnection(.local,address:address,model:first) }
        try unchanged {
            do {
                try s.applyConnection(.evrenLocal,address:invalid,model:second)
                fatalError("Invalid LM Studio address accepted")
            } catch {}
        }
        s.active = true
        try unchanged {
            do { try s.applyConnection(.evrenLocal,address:address,model:second) } catch {}
            precondition(s.active)
        }
        s.active = false
        try switchTo(.local,address:address,model:second)
        seed(draftOnly:true)
        try switchTo(.evrenLocal,address:address,model:second)

        // An LM field left in the sheet has no bearing on either of these modes.
        seed()
        try switchTo(.evren,address:invalid,model:"cloud-b")
        seed()
        try unchanged { try s.applyConnection(.evren,address:invalid,model:"cloud-b") }
        let a = UnslothTarget(address:"http://192.168.3.5:8888/v1",model:"test/unsloth")
        s.applyUnslothProfile(a)
        try switchTo(.unsloth,address:invalid,model:"",target:a)
        seed()
        try unchanged { try s.applyConnection(.unsloth,address:invalid,model:a.model) }
        let b = UnslothTarget(address:"https://192.168.3.5:8888/v1",model:a.model)
        s.applyUnslothProfile(b)
        precondition(s.unslothChanged && s.thread.unsloth == a)
        try switchTo(.unsloth,address:invalid,model:a.model,target:b)
        seed(draftOnly:true)
        let c = UnslothTarget(address:b.address,model:"test/unsloth-v2")
        s.applyUnslothProfile(c)
        precondition(s.unslothChanged && s.thread.unsloth == b)
        try switchTo(.unsloth,address:invalid,model:b.model,target:c)
        precondition(s.ready && !s.unslothChanged)
        print("OK connection selection, unchanged and blocked edits, chat and draft isolation, pinned Unsloth targets")
    }
}
