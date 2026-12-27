import Foundation

@main struct MemorySessionTests {
    @MainActor static func main() async throws {
        let files = FileManager.default
        let dir = files.temporaryDirectory.appendingPathComponent("Yorunge-session-" + UUID().uuidString, isDirectory:true)
        try files.createDirectory(at:dir,withIntermediateDirectories:false)
        defer { try? files.removeItem(at:dir) }
        let store = LocalLibrary(directory:dir.appendingPathComponent("Library",isDirectory:true))
        let target = UnslothTarget(address:"http://192.168.5.24:8888/v1",model:"test/qwen")
        let other = UnslothTarget(address:"https://192.168.5.24:8888/v1",model:target.model)
        let draft = "İkinci satır\n  boşluklar korunmalı"
        let question = Post(user:true,body:"Projeyi incele",ready:true)
        let answer = Post(user:false,body:"Sonuç",model:target.model,elapsed:2.1,first:0.8,tokens:17,ready:true)
        let original: UUID

        do {
            let s = Studio(library:store)
            s.version = "test"
            s.change(.unsloth)
            s.applyUnslothProfile(target)
            s.folder(dir)
            original = s.thread.id
            s.thread.messages = [question,answer]
            s.thread.draft = draft
            s.pin(original)
            s.rename(original,to:"Deney")
            s.profile.name = "Test Kullanıcısı"
            s.profile.instructions = "Örnekleri Swift ile ver."
            precondition(s.ready && s.profile.rememberChats && !s.profile.shareWithModel)
            // A standalone test binary has no bundled relay. Exercise the consent
            // path with no possibility of starting a process or sending a request.
            precondition(Bundle.main.url(forResource:"evren-yerel",withExtension:"py") == nil)
            s.send(confirm:true)
            precondition(!s.active && !s.note.isEmpty && s.thread.draft == draft)
            s.review = ActionReview(id:UUID().uuidString,name:"edit_file",root:dir.path,path:"a",preview:"private")
            s.flush()
        }

        do {
            let s = Studio(library:store)
            precondition(s.thread.id == original && s.thread.pinned && s.thread.title == "Deney")
            precondition(s.thread.root?.path == dir.path && s.thread.draft == draft)
            precondition(s.thread.messages.map(\.id) == [question.id,answer.id])
            precondition(s.thread.messages.last?.tokens == 17)
            precondition(s.thread.mode == .unsloth && s.thread.unsloth == target && s.thread.model == target.model)
            precondition(s.profile.name == "Test Kullanıcısı" && s.profile.instructions == "Örnekleri Swift ile ver.")
            precondition(!s.active && s.review == nil && !s.showConsent)
            s.version = "test"
            s.applyUnslothProfile(other)
            precondition(s.unslothChanged && !s.ready && s.thread.unsloth == target)
            s.applyUnslothProfile(target)
            precondition(s.ready && !s.unslothChanged)
            s.send()
            precondition(s.showConsent && !s.active && s.thread.draft == draft, "Consent survived a restart")
            s.showConsent = false

            let unshared = s.requestMessages(draft)
            precondition(unshared.compactMap { $0["content"] } == [question.body,answer.body,draft])
            s.profile.shareWithModel = true
            let shared = s.requestMessages(draft).compactMap { $0["content"] }.joined()
            precondition(shared.contains(s.profile.name) && shared.contains(s.profile.instructions) && shared.contains(draft))
            precondition(s.thread.messages.map(\.body) == [question.body,answer.body] && s.thread.draft == draft)
            s.change(.evren)
            precondition(s.requestMessages(draft).compactMap { $0["content"] } == [draft], "Profile or history leaked to cloud")
            precondition(s.saved.count == 1 && s.saved[0].id == original)
            s.rename(original,to:"Arşiv")
            s.pin(original)
            precondition(!s.saved[0].pinned && s.saved[0].title == "Arşiv")
            s.thread.draft = "Bulut taslağı"
            s.flush()
        }

        do {
            let s = Studio(library:store)
            precondition(s.thread.mode == .evren && s.thread.draft == "Bulut taslağı")
            precondition(s.saved.count == 1 && s.saved[0].title == "Arşiv")
            let cloudID = s.thread.id
            s.select(s.saved[0])
            precondition(s.thread.id == original && s.thread.draft == draft)
            precondition(s.saved.contains { $0.id == cloudID && $0.draft == "Bulut taslağı" })
            s.delete(cloudID)
            precondition(s.saved.isEmpty)
            s.delete(original)
            precondition(s.thread.id != original && s.thread.draft.isEmpty && s.thread.messages.isEmpty && s.saved.isEmpty)
            s.flush()
        }

        do {
            let s = Studio(library:store)
            precondition(s.saved.isEmpty && s.thread.messages.isEmpty && s.thread.draft.isEmpty)
            s.thread.messages = [question,answer]
            s.new()
            s.thread.draft = draft
            s.clearChats()
            precondition(s.thread.draft.isEmpty && s.thread.messages.isEmpty && s.saved.isEmpty)
            precondition(s.profile.name == "Test Kullanıcısı")
            s.flush()
        }

        do {
            let s = Studio(library:store)
            precondition(s.thread.draft.isEmpty && s.thread.messages.isEmpty && s.saved.isEmpty)
            s.profile.rememberChats = false
            s.thread.draft = draft
            s.flush()
        }
        let final = Studio(library:store)
        precondition(!final.profile.rememberChats && final.profile.name == "Test Kullanıcısı")
        precondition(final.thread.draft.isEmpty && final.thread.messages.isEmpty && final.saved.isEmpty)

        // No flush or shutdown until the debounced save is visible to a second reader.
        final.profile.rememberChats = true
        for i in 1...200 { final.thread.draft = "Taslak \(i)" }
        for _ in 0..<60 {
            if try store.load()?.current.draft == "Taslak 200" { break }
            try await Task.sleep(nanoseconds:50_000_000)
        }
        let latest = try store.load()
        precondition(latest?.current.draft == "Taslak 200")
        final.thread.draft = "Son değişiklik"
        final.shutdown()
        let closed = try store.load()
        precondition(closed?.current.draft == "Son değişiklik")

        let damaged = dir.appendingPathComponent("Library/library.json")
        let unreadable = Data("{unreadable".utf8)
        try unreadable.write(to:damaged)
        let blocked = Studio(library:store)
        precondition(blocked.libraryBlocked && !blocked.storageIssue.isEmpty)
        blocked.thread.draft = "Kayıtlı geçmişi ezme"
        blocked.shutdown()
        let preserved = try Data(contentsOf:damaged)
        precondition(preserved == unreadable)
        blocked.clearChats()
        let cleared = try store.load()
        precondition(!blocked.libraryBlocked && cleared?.current.draft.isEmpty == true)
        print("OK autosave, session restoration, profile isolation, fresh consent, pinned endpoints, deletion, opt-out and corrupt archive recovery")
    }
}
