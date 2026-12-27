import Foundation

@main struct TimeVaultTests {
    static func refused(_ block:() throws -> Void,line:Int = #line) {
        do {try block();fatalError("Unexpected success at \(line)")} catch {}
    }
    static func main() throws {
        let fm=FileManager.default
        let base=fm.temporaryDirectory.appendingPathComponent("timeline-"+UUID().uuidString)
        defer {try? fm.removeItem(at:base)}
        let root=base.appendingPathComponent("Mini Sayaç")
        let dir=base.appendingPathComponent("history")
        let other=base.appendingPathComponent("other")
        for url in [root,other] {try fm.createDirectory(at:url,withIntermediateDirectories:true)}
        func write(_ path:String,_ text:String) throws {
            let url=root.appendingPathComponent(path)
            try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            try Data(text.utf8).write(to:url)
        }
        func value(_ path:String,_ folder:URL=root)->String? {
            try? String(contentsOf:folder.appendingPathComponent(path),encoding:.utf8)
        }
        let original=String(repeating:"sayaç başlangıcı\r\n",count:1800)
        try write("src/view.swift",original)
        try write("src/empty.txt","")
        try write(".env","hidden")
        try write("build/skip","out")
        try write("memo","password=test")
        try write("image.dat","data\u{0}bin")
        let external=base.appendingPathComponent("outside")
        try Data("outside".utf8).write(to:external)
        try fm.createSymbolicLink(at:root.appendingPathComponent("link"),withDestinationURL:external)
        try fm.linkItem(at:external,to:root.appendingPathComponent("hard"))
        let vault=try TimeVault(root:root,directory:dir)
        try vault.checkpoint(.before)
        precondition(!fm.fileExists(atPath:dir.path))
        try vault.checkpoint(.manual,title:"İlk çalışan sürüm",automatic:true)
        try vault.checkpoint(.before)
        let a=try vault.read()
        precondition(a.archive.revisions.count==1 && a.current.files.count==2 && a.current.skipped==6)
        let first=a.archive.revisions[0]
        try write("src/view.swift","deneme")
        try write("src/new.swift","new")
        try fm.removeItem(at:root.appendingPathComponent("src/empty.txt"))
        try vault.checkpoint(.after)
        let reopened=try TimeVault(root:root,directory:dir)
        let b=try reopened.read()
        precondition(b.archive.revisions.count==2 && b.archive.automatic && b.changes(first).count==3)
        let foreign=try TimeVault(root:other,directory:dir).read()
        precondition(foreign.archive.revisions.isEmpty)
        let output=try vault.branch(first.id,into:base)
        precondition(value("src/view.swift",output)==original && value("src/empty.txt",output)=="")
        precondition(value("src/new.swift",output)==nil && value(".env",output)==nil && value("src/view.swift")=="deneme")
        refused{_=try vault.branch(first.id,into:root)}
        try write("manual.txt","koru")
        refused{try vault.restore(first.id,reviewed:b,removeAdded:true)}
        let c=try vault.read()
        try write("src/view.swift","başka editör")
        refused{try vault.restore(first.id,reviewed:c,removeAdded:true)}
        precondition(value("src/view.swift")=="başka editör" && value("src/new.swift")=="new")
        try vault.restore(first.id,reviewed:vault.read(),removeAdded:true)
        precondition(value("src/view.swift")==original && value("src/empty.txt")=="" && value("src/new.swift")==nil)
        precondition(value("manual.txt")=="koru" && value("hard")=="outside")
        let d=try vault.read()
        precondition(d.archive.revisions[0].kind == .restored && d.archive.revisions[1].kind == .backup)
        try vault.restore(d.archive.revisions[1].id,reviewed:d,removeAdded:false)
        precondition(value("src/view.swift")=="başka editör" && value("src/new.swift")=="new" && value("src/empty.txt")=="")
        try fm.removeItem(at:root.appendingPathComponent("src/view.swift"))
        try fm.createSymbolicLink(at:root.appendingPathComponent("src/view.swift"),withDestinationURL:external)
        let linked=try vault.read()
        refused{try vault.restore(first.id,reviewed:linked,removeAdded:true)}
        precondition(value("src/view.swift")=="outside" && value("src/new.swift")=="new")
        try vault.configure(false)
        try vault.forget(first.id)
        let removed=try vault.read()
        precondition(!removed.archive.automatic && !removed.archive.revisions.contains{$0.id==first.id})
        try vault.forget(nil)
        try vault.configure(true)
        for i in 0..<43 {
            try write("counter.txt","value \(i)")
            try vault.checkpoint(.after)
        }
        let final=try vault.read()
        precondition(final.archive.revisions.count==40 && final.archive.blobs.count<45)
        // Pinned manual records cannot be displaced to make room for a restore.
        try vault.forget(nil)
        try vault.checkpoint(.manual,title:"Koru")
        let pinned=try vault.read().archive.revisions[0]
        try write("counter.txt","newer")
        for _ in 0..<38 {try vault.checkpoint(.manual)}
        let full=try vault.read()
        refused{try vault.restore(pinned.id,reviewed:full,removeAdded:false)}
        precondition(value("counter.txt")=="newer")
        try vault.forget(full.archive.revisions[0].id)
        try vault.restore(pinned.id,reviewed:vault.read(),removeAdded:false)
        let rescued=try vault.read()
        precondition(rescued.archive.revisions.count==40 && rescued.archive.revisions[1].kind == .backup)
        precondition(value("counter.txt")=="value 42")
        let archive=try fm.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil).first{$0.pathExtension=="history"}!
        var bytes=try Data(contentsOf:archive)
        precondition(bytes.range(of:Data("counter.txt".utf8))==nil)
        bytes[30] ^= 1
        try bytes.write(to:archive)
        refused{try vault.checkpoint(.manual)}
        let kept=try Data(contentsOf:archive)
        precondition(kept==bytes)
        try fm.moveItem(at:root,to:base.appendingPathComponent("old"))
        try fm.createDirectory(at:root,withIntermediateDirectories:false)
        refused{_=try vault.read()}
        print("OK timeline opt-in, restart, exclusions, independent copy, stale review, restore, rescue, retention, tamper and root isolation")
    }
}
