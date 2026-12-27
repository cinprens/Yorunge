import Foundation

/// In-memory names for a single team run. Kept on the first specialist so
/// the transcript's normal tool cleanup also drops the entire inventory.
struct AtlasInventory:Sendable {
    let project:String
    let folders:[String:[String]]
    let limited:Bool
    static func parent(_ path:String)->String {
        path.lastIndex(of:"/").map{String(path[..<$0])} ?? "."
    }
    static func display(_ path:String)->String {path=="." ? "Proje kökü":path+"/"}
    init(project:String,paths:[String],limited:Bool) {
        self.project=project
        self.folders=Dictionary(grouping:paths,by:Self.parent)
        self.limited=limited
    }
}

extension BrainWorker {
    func inventory(_ project:ProjectBrain) throws -> AtlasInventory {
        let scan=try project.atlasPaths()
        let safe=scan.paths.filter{AtlasTrail.relative($0,file:true) != nil}
        try Task.checkCancellation()
        return AtlasInventory(project:project.root.lastPathComponent,paths:safe,limited:scan.limited)
    }
}

extension Studio {
    func loadAtlas(root:URL,postID:UUID,helper:String) {
        guard let directory=brain.directory,
              let project=try? ProjectBrain(root:root,directory:directory) else {return}
        atlasTask=Task { [weak self,worker=brain.worker] in
            guard let inventory=try? await worker.inventory(project),!Task.isCancelled,
                  let self,self.thread.root==root,let i=self.thread.messages.indices.last,
                  self.thread.messages[i].id==postID,
                  let j=self.thread.messages[i].runs.firstIndex(where:{$0.helper && $0.id==helper}),
                  (try? project.checkRoot()) != nil else {return}
            self.thread.messages[i].runs[j].inventory=inventory
        }
    }
}

extension AtlasTrail.Entry {
    var icon:String {
        switch name {
        case "search_text":return "magnifyingglass"
        case "list_files":return "folder"
        case "blocked":return "hand.raised"
        default:return "doc.text"
        }
    }
    var target:String {
        if name=="blocked" {return "Yetki dışı istek"}
        if name=="search_text" {return query.map{"“"+$0+"”"} ?? "Arama metni yok veya gizli"}
        guard let path else {return name=="list_files" ? "Klasör belirtilmedi":"Dosya belirtilmedi"}
        if name=="list_files" {return AtlasInventory.display(path)}
        return (path as NSString).lastPathComponent
    }
    var location:String {
        guard let path else {return name=="blocked" ? "Salt okunur":"Hedef bilgisi yok"}
        if name=="search_text" {return AtlasInventory.display(path)}
        if name=="list_files" {return "Klasör içeriği"}
        let folder=AtlasInventory.display(AtlasInventory.parent(path))
        return folder + (line.map{" · \($0). satır"} ?? "")
    }
    var verb:String {
        if name=="blocked" {return "Engellendi"}
        if status=="error" {return "Başarısız"}
        switch (name,status) {
        case ("read_file","running"):return "Okuyor"
        case ("read_file","done"):return "Okudu"
        case ("list_files","running"):return "Listeliyor"
        case ("list_files","done"):return "Listeledi"
        case ("search_text","running"):return "Arıyor"
        case ("search_text","done"):return "Aradı"
        case ("read_file",_):return "Okuma isteği"
        case ("list_files",_):return "Listeleme isteği"
        default:return "Arama isteği"
        }
    }
}

struct AtlasWrite:Identifiable,Equatable {
    let id:String
    let path:String
    let create:Bool
    let status:String
    var changed:Bool {status=="done"}
    var live:Bool {status=="running" || status=="approval"}
    var label:String {
        switch status {
        case "approval":return "Onay bekliyor"
        case "running":return create ? "Oluşturuyor":"Düzenliyor"
        case "done":return create ? "Oluşturdu":"Değiştirdi"
        case "undone":return "Geri alındı"
        case "denied":return "Reddedildi"
        case "stopped":return "Durduruldu"
        default:return "Başarısız"
        }
    }
    init?(_ run:Activity) {
        // Only a reviewed file action has a relativePath. A tool_start alone
        // is not proof of a write and a command is never attributed to a file.
        guard ["create_file","edit_file"].contains(run.name),
              let safe=AtlasTrail.relative(run.relativePath,file:true) else {return nil}
        id=run.id;path=safe;create=run.name=="create_file";status=run.status
    }
}

struct AtlasOverview {
    struct Visit {
        let entry:AtlasTrail.Entry
        let specialist:Specialist?
        let label:String
        let latest:Bool
        var folder:String? {
            guard let path=entry.path else {return nil}
            return entry.name=="read_file" ? AtlasInventory.parent(path):path
        }
    }
    let project:String?
    private(set) var files:[String:[String]]
    private(set) var folders=[String]()
    private(set) var read=Set<String>()
    private(set) var changed=Set<String>()
    private(set) var edits=[String:AtlasWrite]()
    private(set) var focused=[String:Visit]()
    private(set) var visits=[String:Visit]()
    private(set) var actions=[String:Visit]()
    private(set) var searches=0
    private(set) var write:AtlasWrite?
    private(set) var limited=false
    var count:Int {files.values.reduce(0){$0+$1.count}}

    init(helpers:[Activity],writes:[AtlasWrite]) {
        let inventory=helpers.compactMap(\.inventory).first
        project=inventory?.project
        files=inventory?.folders ?? [:]
        limited=inventory?.limited==true
        var stream=[Visit]()
        for item in helpers {
            guard let trail=item.trail else {continue}
            limited=limited || trail.limited
            read.formUnion(trail.readPaths)
            for (i,e) in trail.entries.enumerated() {
                if e.name=="search_text" {searches+=e.count}
                guard e.path != nil else {continue}
                stream.append(Visit(entry:e,specialist:item.specialist,label:item.specialist?.title ?? item.label,
                                    latest:item.status=="running" && i==0 && e.status != "error"))
            }
        }
        stream.sort{$0.entry.order>$1.entry.order}
        var recent=[String](),active=[String]()
        for visit in stream {
            guard let folder=visit.folder,let path=visit.entry.path else {continue}
            if visit.latest && focused[folder]==nil {focused[folder]=visit;active.append(folder)}
            if visit.entry.name=="read_file" {
                if visits[path]==nil {visits[path]=visit}
            } else if actions[folder]==nil {actions[folder]=visit}
            if files[folder]==nil {files[folder]=[]}
            recent.append(folder)
        }
        for change in writes.reversed() {
            if write==nil || (write?.live==false && change.live) {write=change}
            let folder=AtlasInventory.parent(change.path)
            if edits[change.path]==nil {edits[change.path]=change}
            if change.changed {changed.insert(change.path)}
            if change.live {active.insert(folder,at:0)}
            recent.append(folder)
        }
        // Keep previously verified reads, even when a later attempt failed.
        // A denied creation or a failed read cannot invent a project file.
        var extra=read.union(changed)
        for (path,v) in visits where v.entry.status=="running" {extra.insert(path)}
        for (path,e) in edits where e.live && !e.create {extra.insert(path)}
        for path in extra.sorted() {
            let folder=AtlasInventory.parent(path)
            if files[folder]?.contains(path) != true {files[folder,default:[]].append(path)}
        }
        var seen=Set<String>()
        let first=active + (write.map{[AtlasInventory.parent($0.path)]} ?? []) + recent
        // Lead with working source and test folders, keeping packaged copies
        // and supporting material available on later pages.
        let priority=[".","src","sources","app","lib","electron","tests","test","docs","scripts"]
        func rank(_ folder:String)->Int {
            let parts=folder.lowercased().split(separator:"/")
            guard let base=parts.first,let n=priority.firstIndex(of:String(base)) else {return 100}
            return parts.count==1 ? n:n+10
        }
        let rest=files.keys.sorted {a,b in
            let l=rank(a),r=rank(b)
            return l==r ? a<b:l<r
        }
        folders=(first + rest).filter{files[$0] != nil && seen.insert($0).inserted}
    }

    func orderedPaths(_ folder:String)->[String] {
        (files[folder] ?? []).sorted {a,b in
            func priority(_ p:String)->Int {
                if edits[p]?.live==true {return 4}
                if visits[p]?.entry.status=="running" {return 3}
                if changed.contains(p) {return 2}
                if read.contains(p) || visits[p] != nil {return 1}
                return 0
            }
            let l=priority(a),r=priority(b)
            if l != r {return l>r}
            let x=visits[a]?.entry.order ?? 0,y=visits[b]?.entry.order ?? 0
            return x==y ? a<b:x>y
        }
    }
}
