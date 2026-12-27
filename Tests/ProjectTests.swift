import Foundation

@main @MainActor struct ProjectTests {
    // Encode the old format directly, without going through the new sanitizer.
    private struct LegacyRecord: Encodable {
        struct State: Encodable {
            let profile = PersonalProfile()
            let current: ThreadData
            let saved: [ThreadData]
        }
        let version = 1
        let state: State
    }

    static func mustReject(_ action: () throws -> Void) {
        do {try action(); fatalError("Invalid project change accepted")}
        catch {}
    }

    static func main() throws {
        let files = FileManager.default
        let tmp = files.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        let library = tmp.appendingPathComponent("Library",isDirectory:true)
        let first = tmp.appendingPathComponent("A/İşler",isDirectory:true)
        let other = tmp.appendingPathComponent("B/İşler",isDirectory:true)
        let third = tmp.appendingPathComponent("C",isDirectory:true)
        defer {try? files.removeItem(at:tmp)}
        for url in [library,first,other,third] {
            try files.createDirectory(at:url,withIntermediateDirectories:true)
        }
        let store = LocalLibrary(directory:library)
        let target = UnslothTarget(address:"http://192.168.9.17:8888/v1",model:"synthetic/Qwen")
        func open() -> Studio {
            let s = Studio(library:store, index:SemanticIndex(embed:{_ in fatalError("Unexpected embedding request")}))
            precondition(!s.libraryBlocked)
            s.applyUnslothProfile(target)
            return s
        }
        func chat(_ root:URL?) -> ThreadData {
            ThreadData(mode:.unsloth,model:target.model,unsloth:target,root:root,messages:[
                Post(user:true,body:"Bir grafik hazırla",ready:true),
                Post(user:false,body:"Yanıt",tokens:123,ready:true,visualRequested:true)
            ],draft:"Yeni soru",pinned:true,nickname:"Örnek")
        }
        let a = chat(first), b = chat(first), c = chat(other), free = chat(nil)
        let old = LegacyRecord(state:.init(current:a,saved:[b,c,free]))
        let archive = library.appendingPathComponent("library.json")
        try JSONEncoder().encode(old).write(to:archive)
        let firstID: UUID
        do {
            let s = open()
            precondition(s.projects.count == 2 && Set(s.projects.map(\.name)).count == 2)
            firstID = s.projects.first { $0.root?.path == first.path }!.id
            let otherID = s.projects.first { $0.root?.path == other.path }!.id
            precondition(s.thread.id == a.id && s.thread.projectID == firstID)
            precondition(s.saved.first { $0.id == b.id }?.projectID == firstID)
            precondition(s.saved.first { $0.id == c.id }?.projectID == otherID && otherID != firstID)
            precondition(s.saved.first { $0.id == free.id }!.projectID == nil)
            try s.renameProject(firstID,to:"Deneme")
            s.toggleProjectPin(firstID)
            s.toggleProjectCollapse(firstID)
            s.flush()
        }
        let notebookID: UUID
        do {
            let s = open()
            let project = s.projects.first { $0.id == firstID }!
            precondition(project.name == "Deneme" && project.pinned && project.collapsed)
            precondition(s.thread.projectID == firstID)
            mustReject { _ = try s.createProject(name:"  ") }
            mustReject { _ = try s.createProject(name:"Deneme") }
            mustReject { _ = try s.createProject(name:"deneme") }
            mustReject { _ = try s.createProject(name:"Tekrar",root:first) }
            mustReject { _ = try s.createProject(name:"Kök",root:URL(fileURLWithPath:"/")) }
            mustReject {try s.startProject(UUID())}
            let notebook = try s.createProject(name:"Notlar")
            notebookID = notebook.id
            mustReject {try s.renameProject(firstID,to:notebook.name)}
            precondition(s.thread.id == a.id && s.saved.count == 3)
            try s.startProject(firstID)
            precondition(s.thread.id != a.id && s.thread.projectID == firstID && s.thread.root?.path == first.path)
            precondition(s.thread.unsloth == target && !s.thread.hasContent && s.saved.count == 4)
            let original = s.saved.first { $0.id == a.id }!
            precondition(original.sameScope(as:s.thread))
            s.moveChat(a.id,to:notebookID)
            let moved = s.saved.first { $0.id == a.id }!
            precondition(moved.projectID == notebookID && !moved.sameScope(as:s.thread))
            precondition(moved.root == a.root && moved.unsloth == a.unsloth && moved.model == a.model)
            precondition(moved.messages.map(\.id) == a.messages.map(\.id) && moved.messages.last?.visualRequested == true)
            precondition(moved.draft == a.draft && moved.pinned && moved.title == a.title)
            s.moveChat(free.id,to:firstID)
            let unrooted = s.saved.first { $0.id == free.id }!
            precondition(unrooted.root == nil && unrooted.projectID == firstID && !unrooted.sameScope(as:s.thread))
            try s.startProject(notebookID)
            precondition(s.thread.root == nil && s.thread.projectID == notebookID && !moved.sameScope(as:s.thread))
            precondition(!free.sameScope(as:s.thread))
            s.thread.draft = "Taslak"
            let current = s.thread.id
            s.active = true
            s.moveChat(current,to:firstID)
            s.removeProject(notebookID)
            try? s.startProject(firstID)
            s.active = false
            precondition(s.thread.id == current && s.thread.projectID == notebookID && s.projects.count == 3)
            s.moveChat(current,to:nil)
            precondition(s.thread.projectID == nil && s.thread.draft == "Taslak")
            s.flush()
        }
        do {
            let s = open()
            precondition(s.saved.first { $0.id == a.id }?.projectID == notebookID)
            s.removeProject(firstID)
            precondition(s.projects.count == 2 && s.saved.count == 4)
            precondition(s.saved.first { $0.id == b.id }!.projectID == nil)
            precondition(s.saved.first { $0.id == b.id }!.root == b.root)
            precondition(s.saved.first { $0.id == free.id }!.projectID == nil)
            s.new()
            precondition(s.thread.projectID == nil && s.thread.root == nil)
            let folder = try s.createProject(name:"Üç",root:third)
            s.folder(third)
            precondition(s.thread.projectID == folder.id && s.projects.count == 3)
            s.flush()
        }
        do {
            let s = open()
            // Removing the project must not trigger another legacy migration at launch.
            precondition(s.projects.count == 3 && !s.projects.contains { $0.root?.path == first.path })
            precondition(s.saved.first { $0.id == b.id }!.projectID == nil)
            precondition(s.saved.first { $0.id == a.id }!.projectID == notebookID)
            precondition(s.saved.count == 5 && s.saved.contains { $0.draft == "Taslak" })
            s.clearChats()
            precondition(s.saved.isEmpty && s.projects.isEmpty && s.thread.projectID == nil)
            s.flush()
        }
        let archivedID: UUID, projectID: UUID
        do {
            let s = open()
            precondition(s.projects.isEmpty && !s.thread.hasContent)
            let project = try s.createProject(name:"Arşiv testi")
            projectID = project.id
            try s.startProject(projectID)
            s.thread.messages = chat(nil).messages
            s.thread.draft = "Kaldığım yer"
            archivedID = s.thread.id
            s.active = true
            s.setArchived(archivedID,true)
            precondition(s.thread.id == archivedID && s.thread.archived != true && s.saved.isEmpty)
            s.active = false
            s.setArchived(archivedID,true)
            precondition(s.thread.id != archivedID && !s.thread.hasContent)
            precondition(s.saved.count == 1 && s.saved[0].archived == true)
            try s.startProject(projectID)
            s.flush()
        }
        do {
            let s = open()
            let item = s.saved.first { $0.id == archivedID }!
            precondition(item.projectID == projectID && item.archived == true && item.draft == "Kaldığım yer")
            precondition(!item.sameScope(as:s.thread), "Archived chats must not be recall candidates")
            s.setArchived(archivedID,false)
            precondition(s.saved[0].sameScope(as:s.thread))
            s.flush()
        }
        let s = open()
        precondition(s.saved.count == 1 && s.saved[0].id == archivedID && s.saved[0].archived != true)
        s.clearChats()
        s.folder(third)
        precondition(s.projects.count == 1 && s.thread.projectID != nil)
        s.thread.draft = "Geçici sohbet"
        s.profile.rememberChats = false
        s.flush()
        let off = open()
        precondition(!off.profile.rememberChats && off.projects.isEmpty && off.saved.isEmpty)
        precondition(off.thread.root == nil && off.thread.projectID == nil && !off.thread.hasContent)
        print("OK project migration, path grouping, metadata edits, moves, archive, recall isolation, restart and opt-out")
    }
}
