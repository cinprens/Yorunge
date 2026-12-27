import Foundation

@main struct LibraryTests {
    static func mustFail(_ check: () throws -> Void) {
        do { try check(); fatalError("Unsafe archive accepted") }
        catch {}
    }

    static func main() throws {
        let fm = FileManager.default
        let scratch = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: scratch) }
        let folder = scratch.appendingPathComponent("Yörünge", isDirectory: true)
        let file = folder.appendingPathComponent("library.json")
        let store = LocalLibrary(directory: folder)
        let initial = try store.load()
        precondition(initial == nil && !fm.fileExists(atPath: folder.path))

        let target = UnslothTarget(address: "http://192.168.1.99:8888/v1", model: "unsloth/chat")
        var chat = ThreadData(mode: .unsloth, model: target.model, unsloth: target, root: scratch)
        chat.draft = "Taslak 🌙"
        chat.pinned = true
        chat.nickname = "Hız testi"
        let run = Activity(id: "approval-id", name: "run_command", label: "terminal-label",
                           detail: "terminal-output", status: "approval")
        chat.messages = [
            Post(user: true, body: "Özetle", ready: true),
            Post(user: false, body: "Harika", elapsed: 1.25, first: 0.25, tokens: 99, ready: true),
            Post(user: true, body: "Sıradaki", ready: true),
            Post(user: false, body: "Yarım yanıt", runs: [run])
        ]
        let old = ThreadData(mode: .evrenLocal, host: "192.168.1.99:1234", model: "qwen", messages: [
            Post(user: true, body: "İlk soru", ready: true),
            Post(user: false, body: "", problem: "private-diagnostic", ready: true)
        ])
        let profile = PersonalProfile(name: "Işıl", instructions: "Kısa yanıtla")
        var value = LibraryState(profile: profile, current: chat, saved: [old])
        try store.save(value)
        precondition(!chat.messages[3].ready && chat.messages[3].runs.count == 1)
        let permissions = try [folder, file].map { try fm.attributesOfItem(atPath: $0.path)[.posixPermissions] as? Int }
        precondition(permissions == [0o700, 0o600])
        let original = try Data(contentsOf: file)
        let text = String(decoding: original, as: UTF8.self)
        for sensitive in ["run_command", "approval-id", "terminal-label", "terminal-output", "private-diagnostic"] {
            precondition(!text.contains(sensitive))
        }

        let read = try LocalLibrary(directory: folder).load()!
        let current = read.current
        precondition(read.profile == profile && !read.profile.shareWithModel)
        precondition(current.id == chat.id && current.draft == chat.draft && current.root == scratch)
        precondition(current.pinned && current.nickname == chat.nickname && current.modified == chat.modified)
        precondition(current.mode == .unsloth && current.unsloth == target && current.model == chat.model)
        precondition(current.messages.map(\.id) == chat.messages.map(\.id))
        precondition(current.messages.map(\.body) == chat.messages.map(\.body))
        let metrics = current.messages[1]
        precondition(metrics.elapsed == 1.25 && metrics.first == 0.25 && metrics.tokens == 99)
        precondition(current.messages[3].ready && current.messages[3].problem == "Durduruldu.")
        precondition(current.messages[3].runs.isEmpty && read.saved[0].id == old.id)
        precondition(!read.saved[0].messages[1].problem.isEmpty && read.saved[0].host == old.host)

        func reject(_ edit: (inout LibraryState) -> Void) {
            var invalid = value
            edit(&invalid)
            mustFail { try store.save(invalid) }
        }
        reject { $0.saved.append(chat) }
        reject { $0.current.messages[1].id = chat.messages[0].id }
        reject { $0.current.messages[0].user = false }
        reject { $0.current.messages.removeLast() }
        reject { $0.current.root = URL(string: "file://example.org/projects/") }
        reject { $0.current.root = URL(fileURLWithPath: "/") }
        reject { $0.current.root = fm.homeDirectoryForCurrentUser }
        reject { $0.current.unsloth = nil }
        reject { $0.current.model = "different" }
        reject { $0.saved[0].host = "example.org" }
        let afterFailure = try Data(contentsOf: file)
        precondition(afterFailure == original)

        // A modified archive must be checked on read as well as on save.
        let foreign = text.replacingOccurrences(of: old.host, with: "example.org")
        precondition(foreign != text)
        try Data(foreign.utf8).write(to: file)
        mustFail { _ = try store.load() }
        let preserved = try Data(contentsOf: file)
        precondition(preserved == Data(foreign.utf8))

        value.profile.rememberChats = false
        try store.save(value)
        let forgotten = try store.load()!
        precondition(forgotten.profile == value.profile && forgotten.saved.isEmpty)
        precondition(forgotten.current.draft.isEmpty && forgotten.current.messages.isEmpty && forgotten.current.root == nil)
        let cleared = try String(contentsOf: file, encoding: .utf8)
        precondition(!cleared.contains("Taslak") && !cleared.contains("Özetle") && !cleared.contains("192.168.1.99"))
        let files = try fm.contentsOfDirectory(atPath: folder.path)
        precondition(files == ["library.json"])

        try Data("{".utf8).write(to: file)
        mustFail { _ = try store.load() }
        let other = scratch.appendingPathComponent("other")
        try fm.moveItem(at: file, to: other)
        try fm.createSymbolicLink(at: file, withDestinationURL: other)
        mustFail { _ = try store.load() }
        try store.save(value)
        let unchanged = try Data(contentsOf: other)
        precondition(unchanged == Data("{".utf8))
        let redirect = scratch.appendingPathComponent("redirect", isDirectory: true)
        try fm.createSymbolicLink(at: redirect, withDestinationURL: folder)
        mustFail { _ = try LocalLibrary(directory: redirect).load() }
        mustFail { try LocalLibrary(directory: redirect).save(value) }
        print("OK local profile, private archive, chat restoration, timing, opt-out, validation and symlinks")
    }
}
