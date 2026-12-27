import Foundation
import CryptoKit
import Darwin

/// One authenticated local archive per folder, independent of chats and models.
/// Blobs are shared by all revisions. No path in an archive is used as a root.
struct TimeVault: Sendable {
    enum Kind:String,Codable,Sendable {
        case manual, before, after, stopped, backup, restored, undo
        var label:String {
            switch self {
            case .manual:return "Elle kaydedildi"
            case .before:return "Görev öncesi"
            case .after:return "Görev sonrası"
            case .stopped:return "Yarım kalan görev"
            case .backup:return "Geri dönüş öncesi"
            case .restored:return "Geri dönüldü"
            case .undo:return "Dosya geri alındı"
            }
        }
    }
    struct Revision:Codable,Identifiable,Sendable {
        let id:UUID
        let date:Date
        let kind:Kind
        let title:String
        let files:[String:String]
        let skipped:Int
    }
    struct Archive:Codable,Sendable {
        var version=1
        var automatic=false
        var revisions=[Revision]()
        var blobs=[String:Data]()
        var bytes:Int {blobs.values.reduce(0){$0+$1.count}}
        mutating func prune() {
            let used=Set(revisions.flatMap{$0.files.values})
            blobs=blobs.filter{used.contains($0.key)}
        }
        mutating func add(_ tree:Tree,kind:Kind,title:String,protect:UUID?=nil) throws {
            if kind != .manual && kind != .backup && kind != .restored && revisions.first?.files==tree.files {return}
            let text=String(title.trimmingCharacters(in:.whitespacesAndNewlines).prefix(80))
            let row=Revision(id:UUID(),date:Date(),kind:kind,title:text.isEmpty ? kind.label:text,
                             files:tree.files,skipped:tree.skipped)
            revisions.insert(row,at:0)
            blobs.merge(tree.blobs){old,_ in old}
            while revisions.count>40 || bytes>32*1024*1024 {
                guard let i=revisions.indices.last(where:{$0>0 && revisions[$0].kind != .manual && revisions[$0].id != protect}) else {
                    throw Problem("Sürüm alanı dolu. Önce eski bir kaydı kaldır.")
                }
                revisions.remove(at:i)
                prune()
            }
        }
    }
    struct Tree:Sendable {
        var files=[String:String]()
        var blobs=[String:Data]()
        var stamps=[String:String]()
        var skipped=0
        mutating func record(_ path:String,_ data:Data,_ stamp:String) {
            let hash=FileAction.contentDigest(data)
            files[path]=hash
            blobs[hash]=data
            stamps[path]=stamp
        }
    }
    struct Change:Identifiable,Sendable {
        let path:String
        let old:Data?
        let new:Data?
        var id:String {path}
        var label:String {old==nil ? "Ekle" : new==nil ? "Kaldır":"Değiştir"}
        var preview:String {
            if let diff=try? FileAction.diff(path:path,old:old,new:new ?? Data(),folders:0,deleting:new==nil) {return diff}
            return "Güncel dosya\n\n"+String(decoding:old ?? Data(),as:UTF8.self)+"\n\nSeçilen sürüm\n\n"+String(decoding:new ?? Data(),as:UTF8.self)
        }
    }
    struct ViewData:Sendable {
        let archive:Archive
        let current:Tree
        func changes(_ row:Revision)->[Change] {
            // Untracked files and files edited since the last record survive.
            let latest=archive.revisions.first?.files ?? [:]
            return Set(row.files.keys).union(current.files.keys).sorted().compactMap {path in
                let old=current.files[path],new=row.files[path]
                guard old != new,new != nil || old==latest[path] else {return nil}
                return Change(path:path,old:old.flatMap{current.blobs[$0]},new:new.flatMap{archive.blobs[$0]})
            }
        }
    }

    let root:URL
    private let directory:URL
    private let scope:String
    private let identity:FileAction.Identity
    private static let changed=Problem("Proje veya geçmiş değişti. Yenile ve farkları tekrar incele.")
    private static let invalid=Problem("Sürüm arşivi doğrulanamadı. Eski kayıtların üzerine yazılmadı.")
    private static let limit=Problem("Proje sınırı aşıldı. Eksik sürüm oluşturulmadı.")
    private static let local=Problem("Yalnızca bu Mac’teki proje klasörleri kullanılabilir.")
    private static let maxBytes=56*1024*1024
    static var desktop:URL {
        FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("Yörünge/ZamanMakinesi",isDirectory:true)
    }
    private static func localFD(_ url:URL) throws -> Int32 {
        let fd=try ProjectTools.openRoot(url)
        var mount=statfs()
        guard fstatfs(fd,&mount)==0,mount.f_flags & UInt32(MNT_LOCAL) != 0 else {close(fd);throw local}
        return fd
    }
    init(root:URL,directory:URL=TimeVault.desktop) throws {
        let root=root.standardizedFileURL
        guard root.path != NSHomeDirectory(),root.path != "/",
              !directory.path.hasPrefix(root.path+"/"),root.path != directory.path,
              !root.path.hasPrefix(directory.path+"/") else {throw Self.local}
        let fd=try Self.localFD(root)
        defer {close(fd)}
        var st=stat()
        guard fstat(fd,&st)==0 else {throw Self.local}
        self.root=root
        self.directory=directory
        identity=try FileAction.Identity(fd)
        let address=root.path.precomposedStringWithCanonicalMapping+"|\(st.st_ino)|\(st.st_birthtimespec.tv_sec).\(st.st_birthtimespec.tv_nsec)"
        scope=SHA256.hash(data:Data(address.utf8)).map{String(format:"%02x",$0)}.joined()
    }
    private func checkRoot() throws {
        let fd=try Self.localFD(root)
        defer {close(fd)}
        guard try FileAction.Identity(fd)==identity else {throw Self.changed}
    }

    private struct Transaction {
        let file:CheckedDataFile
        var archive:Archive
        let key:SymmetricKey?
    }
    private func open() throws -> Transaction {
        try checkRoot()
        let file=CheckedDataFile(directory:directory,name:scope+".history",maxBytes:Self.maxBytes,localOnly:true)
        do {
            guard let encrypted=try file.load() else {return Transaction(file:file,archive:Archive(),key:nil)}
            let key=try secret(create:false)
            let bytes=try AES.GCM.open(AES.GCM.SealedBox(combined:encrypted),using:key,authenticating:Data(scope.utf8))
            let archive=try PropertyListDecoder().decode(Archive.self,from:bytes)
            guard archive.version==1, archive.revisions.count<=40,
                  archive.revisions.allSatisfy({$0.files.values.allSatisfy{archive.blobs[$0] != nil}}) else {throw Self.invalid}
            return Transaction(file:file,archive:archive,key:key)
        } catch {throw Self.invalid}
    }
    private func secret(create:Bool) throws -> SymmetricKey {
        let file=CheckedDataFile(directory:directory,name:".timeline-key",maxBytes:32,localOnly:true)
        if let bytes=try file.load(),bytes.count==32 {return SymmetricKey(data:bytes)}
        let key=SymmetricKey(size:.bits256)
        guard create,file.save(key.withUnsafeBytes{Data($0)}) else {throw Self.invalid}
        return key
    }
    private func save(_ tx:Transaction) throws {
        try checkRoot()
        let key=try tx.key ?? secret(create:true)
        let bytes=try PropertyListEncoder().encode(tx.archive)
        guard let encrypted=try AES.GCM.seal(bytes,using:key,authenticating:Data(scope.utf8)).combined,
              tx.file.save(encrypted) else {throw Problem("Sürüm kaydedilemedi. Alanı ve arşiv konumunu kontrol et.")}
    }
    private func snapshot(_ path:String) throws -> FileAction.Snapshot {
        let parts=try ProjectTools.components(path)
        guard !parts.isEmpty,parts.joined(separator:"/")==path else {throw Self.invalid}
        let item=try FileAction.Snapshot(root:root,parts:parts)
        guard item.chain.first==identity else {throw Self.changed}
        return item
    }
    private func scan() throws -> Tree {
        let fd=try Self.localFD(root)
        defer {close(fd)}
        guard try FileAction.Identity(fd)==identity else {throw Self.changed}
        let reader=ProjectTools.Scan(device:identity.device)
        var tree=Tree(),entries=0,bytes=0
        func walk(_ parent:Int32,_ prefix:String,_ depth:Int) throws {
            try ProjectSnapshot.entries(parent) {name in
                try Task.checkCancellation()
                entries+=1
                guard entries<=15000 else {throw Self.limit}
                let path=prefix+name
                guard (try? ProjectTools.components(path)) != nil,
                      let (child,folder)=try? reader.openChild(parent,name) else {tree.skipped+=1;return true}
                defer {close(child)}
                if folder {
                    guard depth<16 else {throw Self.limit}
                    try walk(child,path+"/",depth+1)
                } else {
                    guard let snap=try? snapshot(path),let file=snap.file else {tree.skipped+=1;return true}
                    guard try FileAction.Identity(child)==file.identity,tree.files[path]==nil else {throw Self.changed}
                    bytes+=file.data.count
                    guard tree.files.count<1500,bytes<=16*1024*1024 else {throw Self.limit}
                    tree.record(path,file.data,snap.stamp)
                }
                return true
            }
        }
        try walk(fd,"",0)
        try checkRoot()
        return tree
    }
    func read() throws -> ViewData {
        try ViewData(archive:open().archive,current:scan())
    }
    func checkpoint(_ kind:Kind,title:String="",automatic:Bool?=nil) throws {
        var tx=try open()
        if let automatic {tx.archive.automatic=automatic}
        if kind != .manual && !tx.archive.automatic {return}
        let tree=try scan()
        if kind != .manual && tx.archive.revisions.first?.files==tree.files {return}
        try tx.archive.add(tree,kind:kind,title:title)
        try save(tx)
    }
    func configure(_ enabled:Bool) throws {
        var tx=try open()
        if enabled {try tx.archive.add(scan(),kind:.before,title:"Otomatik kayıt başladı")}
        tx.archive.automatic=enabled
        try save(tx)
    }
    func forget(_ id:UUID?) throws {
        var tx=try open()
        if let id {tx.archive.revisions.removeAll{$0.id==id}}
        else {tx.archive=Archive()}
        tx.archive.prune()
        try save(tx)
    }

    /// Check the reviewed state again, then persist a recovery point before
    /// changing anything. Every write uses the same guarded swap as editor undo.
    func restore(_ id:UUID,reviewed:ViewData,removeAdded:Bool) throws {
        var tx=try open()
        let tree=try scan()
        guard let row=tx.archive.revisions.first(where:{$0.id==id}),
              tx.archive.revisions.map(\.id)==reviewed.archive.revisions.map(\.id),
              tree.stamps==reviewed.current.stamps else {throw Self.changed}
        let fresh=ViewData(archive:tx.archive,current:tree)
        let changes=fresh.changes(row).filter{removeAdded || $0.new != nil}
        guard !changes.isEmpty else {throw Problem("Uygulanacak fark yok.")}
        for change in changes {
            let current=try snapshot(change.path)
            try verify(current,change:change,tree:tree)
        }
        // Reserve room for the rescue and the resulting revision together.
        // A full archive must never evict the rescue it has just promised.
        try tx.archive.add(tree,kind:.backup,title:"Geri dönüş öncesi")
        var predicted=tree
        for change in changes {
            predicted.files[change.path]=row.files[change.path]
            if let data=change.new,let hash=row.files[change.path] {predicted.blobs[hash]=data}
        }
        guard predicted.files.count<=1500,
              predicted.files.values.reduce(0,{$0+(predicted.blobs[$1]?.count ?? 0)})<=16*1024*1024 else {throw Self.limit}
        var result=tx.archive
        try result.add(predicted,kind:.restored,title:"Dönüş · "+row.title,protect:tx.archive.revisions.first?.id)
        result.prune()
        try save(tx)
        var completed=[(Change,String)]()
        do {
            for change in changes {
                let current=try snapshot(change.path)
                try verify(current,change:change,tree:tree)
                let after=try write(change.new,path:change.path,current:current)
                completed.append((change,after.stamp))
            }
        } catch {
            var partial=false
            for (change,stamp) in completed.reversed() {
                do {
                    let current=try snapshot(change.path)
                    guard current.stamp==stamp else {throw Self.changed}
                    _=try write(change.old,path:change.path,current:current)
                } catch {partial=true}
            }
            let reason=partial ? "Bazı dosyalar geri alınamadı." : "Geri dönüş kesildi."
            throw Problem(reason+" Geri dönüş öncesi kaydı korundu. "+error.localizedDescription)
        }
        do {
            let updated=try scan()
            guard updated.files==predicted.files else {throw Self.changed}
            tx.archive=result
            try save(tx)
        } catch {throw Problem("Dosyalar değişti fakat son sürüm kaydedilemedi. Geri dönüş öncesi kaydı korundu.")}
    }
    private func verify(_ current:FileAction.Snapshot,change:Change,tree:Tree) throws {
        guard current.file?.data==change.old,
              change.old==nil || current.stamp==tree.stamps[change.path] else {throw Self.changed}
    }
    private func write(_ data:Data?,path:String,current:FileAction.Snapshot) throws -> FileAction.Snapshot {
        if let data {
            _=try FileAction(checkpoint:data,root:root,path:path,reviewed:current).apply()
        } else {
            try UndoStore.removeReviewed(root:root,path:path,current:current)
        }
        let result=try snapshot(path)
        guard result.file?.data==data else {throw Self.changed}
        return result
    }

    /// Publish a private new folder only after all files have been written.
    /// This is an independent text working copy, with no agent permissions.
    func branch(_ id:UUID,into parent:URL) throws -> URL {
        let archive=try open().archive
        guard let row=archive.revisions.first(where:{$0.id==id}) else {throw Self.changed}
        let fd=try Self.localFD(parent)
        defer {close(fd)}
        var ancestor=dup(fd)
        guard ancestor>=0 else {throw Self.local}
        defer {close(ancestor)}
        while true {
            let here=try FileAction.Identity(ancestor)
            guard here != identity else {throw Problem("Kopya için proje dışındaki bir klasörü seç.")}
            let next=openat(ancestor,"..",O_DIRECTORY | O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
            guard next>=0 else {throw Self.local}
            close(ancestor)
            ancestor=next
            if try FileAction.Identity(next)==here {break}
        }
        let tmp=".yorunge-copy-"+UUID().uuidString
        let name=String(root.lastPathComponent.prefix(32))+" - "+String(id.uuidString.prefix(6))+" - "+String(UUID().uuidString.prefix(4))
        guard mkdirat(fd,tmp,0o700)==0 else {throw Problem("Kopya klasörü oluşturulamadı.")}
        let stage=parent.appendingPathComponent(tmp,isDirectory:true)
        let stagingFD=try Self.localFD(stage)
        defer {close(stagingFD)}
        let staging=try FileAction.Identity(stagingFD)
        guard staging.matches(fd,tmp) else {throw Self.changed}
        do {
            for (path,hash) in row.files {
                guard let data=archive.blobs[hash] else {throw Self.invalid}
                let current=try FileAction.Snapshot(root:stage,parts:ProjectTools.components(path))
                guard current.chain.first==staging,current.file==nil else {throw Self.changed}
                _=try FileAction(checkpoint:data,root:stage,path:path,reviewed:current).apply()
            }
            let currentParent=try Self.localFD(parent)
            defer {close(currentParent)}
            guard try FileAction.Identity(currentParent)==FileAction.Identity(fd),staging.matches(fd,tmp),
                  renameatx_np(fd,tmp,fd,name,UInt32(RENAME_EXCL | RENAME_NOFOLLOW_ANY))==0 else {throw Self.changed}
            return parent.appendingPathComponent(name,isDirectory:true)
        } catch {
            if staging.matches(fd,tmp) && (try? Self.sameFolder(stage,staging))==true {
                try? FileManager.default.removeItem(at:stage)
            }
            throw error
        }
    }
    private static func sameFolder(_ url:URL,_ expected:FileAction.Identity) throws -> Bool {
        let fd=try localFD(url)
        defer {close(fd)}
        return try FileAction.Identity(fd)==expected
    }
}
