import Foundation

// Membership organizes conversations. Only ThreadData.root grants a working
// directory to the existing tools. Moving a transcript never rewrites its root.
struct ChatProject: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var root: URL?
    var pinned = false
    var collapsed = false

    static func nameKey(_ name:String) -> String {
        name.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:Locale(identifier:"tr_TR"))
            .lowercased().replacingOccurrences(of:"ı",with:"i")
    }
    static func isValid(_ name:String) -> Bool {
        !name.isEmpty && name.count <= 64 && name.utf8.count <= 512 &&
        name.trimmingCharacters(in:.whitespacesAndNewlines) == name &&
        name.rangeOfCharacter(from:.controlCharacters) == nil
    }
    static func safePath(_ url:URL) -> Bool {
        let path=url.standardizedFileURL.path
        return url.isFileURL && url.host?.isEmpty != false && url.user == nil && url.password == nil &&
            url.port == nil && url.query == nil && url.fragment == nil && path.hasPrefix("/") &&
            !path.contains("\0") && path != "/" && path != NSHomeDirectory()
    }
    static func folderName(_ root:URL, existing:[ChatProject]) -> String {
        let raw=String(root.lastPathComponent.trimmingCharacters(in:.whitespacesAndNewlines).prefix(52))
        let stem=isValid(raw) && raw.utf8.count<=480 ? raw : "Proje"
        let taken=Set(existing.map { nameKey($0.name) })
        var result=stem, suffix=2
        while taken.contains(nameKey(result)) {result=stem+" (\(suffix))"; suffix+=1}
        return result
    }
    static func verifiedFolder(_ url:URL) throws -> URL {
        guard safePath(url) else {throw Problem("Yalnızca güvendiğin bir proje klasörü seç.")}
        let folder=url.resolvingSymlinksInPath().standardizedFileURL
        guard safePath(folder), (try? folder.resourceValues(forKeys:[.isDirectoryKey]).isDirectory)==true else {
            throw Problem("Proje klasörü bulunamadı. Klasörü veya bağlı diski kontrol et.")
        }
        return folder
    }
}

enum ProjectScope:Hashable, Sendable, Identifiable {
    case all, ungrouped, project(UUID)
    var id: Self {self}
    func includes(_ thread:ThreadData) -> Bool {
        switch self {
        case .all:return true
        case .ungrouped:return thread.projectID == nil
        case .project(let id):return thread.projectID == id
        }
    }
}

struct ProjectEditorRequest:Identifiable {
    let id=UUID()
    var editing:ChatProject?
    var moving:UUID?
}

extension LibraryState {
    // A missing catalog identifies a pre-project archive. An empty catalog is a
    // deliberate choice and must not recreate groups the user has removed.
    mutating func migrateProjects() {
        guard projects == nil else {return}
        var catalog=[ChatProject](), byPath=[String:UUID]()
        func attach(_ chat:inout ThreadData) {
            guard let root=chat.root?.standardizedFileURL else {return}
            if let id=byPath[root.path] {chat.projectID=id;return}
            let project=ChatProject(name:ChatProject.folderName(root,existing:catalog),root:root)
            catalog.append(project)
            byPath[root.path]=project.id
            chat.projectID=project.id
        }
        attach(&current)
        for i in saved.indices {attach(&saved[i])}
        projects=catalog
    }
}

extension Studio {
    var currentProject:ChatProject? { projects.first { $0.id == thread.projectID } }
    var currentScope:ProjectScope {thread.projectID.map(ProjectScope.project) ?? .all}
    var orderedProjects:[ChatProject] {
        projects.filter(\.pinned) + projects.filter { !$0.pinned }
    }
    private func projectName(_ raw:String, excluding:UUID?=nil) throws -> String {
        let name=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard ChatProject.isValid(name) else {throw Problem("1–64 karakterlik bir proje adı yaz.")}
        guard !projects.contains(where:{ $0.id != excluding && ChatProject.nameKey($0.name)==ChatProject.nameKey(name) }) else {
            throw Problem("Bu isimde bir proje var. Farklı bir ad yaz.")
        }
        return name
    }
    @discardableResult func createProject(name:String, root:URL?=nil) throws -> ChatProject {
        guard !active else {throw Problem("Yanıt tamamlanınca tekrar dene.")}
        let title=try projectName(name)
        let folder=try root.map(ChatProject.verifiedFolder)
        if let folder, let existing=projects.first(where:{$0.root?.standardizedFileURL.path==folder.path}) {
            throw Problem("Bu klasör “\(existing.name)” projesine bağlı.")
        }
        let project=ChatProject(name:title,root:folder)
        projects.insert(project,at:0)
        return project
    }
    func renameProject(_ id:UUID, to name:String) throws {
        guard !active, let i=projects.firstIndex(where:{$0.id==id}) else {throw Problem("Proje düzenlenemiyor.")}
        projects[i].name=try projectName(name,excluding:id)
    }
    func toggleProjectPin(_ id:UUID) {
        guard !active, let i=projects.firstIndex(where:{$0.id==id}) else {return}
        projects[i].pinned.toggle()
    }
    func toggleProjectCollapse(_ id:UUID) {
        guard !active, let i=projects.firstIndex(where:{$0.id==id}) else {return}
        projects[i].collapsed.toggle()
    }
    func revealProject(_ id:UUID?) {
        if let i=projects.firstIndex(where:{$0.id==id}), projects[i].collapsed {projects[i].collapsed=false}
    }
    func moveChat(_ id:UUID, to projectID:UUID?) {
        guard !active, projectID == nil || projects.contains(where:{$0.id==projectID}) else {return}
        if id==thread.id {thread.projectID=projectID}
        else if let i=saved.firstIndex(where:{$0.id==id}) {saved[i].projectID=projectID}
        else {return}
        revealProject(projectID)
    }
    func removeProject(_ id:UUID) {
        guard !active, projects.contains(where:{$0.id==id}) else {return}
        if thread.projectID==id {thread.projectID=nil}
        for i in saved.indices where saved[i].projectID==id {saved[i].projectID=nil}
        projects.removeAll {$0.id==id}
    }
    func startProject(_ id:UUID) throws {
        guard !active,let project=projects.first(where:{$0.id==id}) else {throw Problem("Proje açılamadı.")}
        if let root=project.root {
            let actual=try ChatProject.verifiedFolder(root)
            guard actual.path == root.standardizedFileURL.path else {throw Problem("Proje klasörü değişti. Önce klasörü kontrol et.")}
        }
        new()
        thread.projectID=id
        thread.root=project.root
        revealProject(id)
        composerFocus=UUID()
    }
    func projectForFolder(_ url:URL?) -> UUID? {
        if let current=currentProject, current.root == nil {return current.id}
        guard let root=url?.standardizedFileURL, ChatProject.safePath(root) else {return nil}
        if let match=projects.first(where:{$0.root?.standardizedFileURL.path==root.path}) {
            revealProject(match.id)
            return match.id
        }
        let project=ChatProject(name:ChatProject.folderName(root,existing:projects),root:root)
        projects.insert(project,at:0)
        return project.id
    }
    func openHistory(_ scope:ProjectScope, archived:Bool=false) {
        guard !active else {return}
        historyArchived=archived
        historyScope=scope
    }
    func openSemantic(_ scope:ProjectScope, query:String="") {
        guard !active else {return}
        semanticScope=scope
        semanticQuery=query
        showSemanticSearch=true
    }
    func setArchived(_ id:UUID,_ archived:Bool) {
        guard !active else {return}
        if thread.id==id {
            thread.archived=archived
            if archived {new()}
        } else if let index=saved.firstIndex(where:{$0.id==id}) {
            saved[index].archived=archived
        }
    }
}
