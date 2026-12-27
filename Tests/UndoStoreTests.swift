import Foundation
import Darwin

@main struct UndoStoreTests {
    static func main() throws {
        let fm = FileManager.default
        let area = fm.temporaryDirectory.appendingPathComponent("yorunge-undo-" + UUID().uuidString)
        let root = area.appendingPathComponent("Örnek proje")
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        defer {try? fm.removeItem(at:area)}
        let store = UndoStore()
        func url(_ path:String) -> URL {root.appendingPathComponent(path)}
        func write(_ path:String,_ body:String) throws {try Data(body.utf8).write(to:url(path))}
        func read(_ path:String) throws -> String {try String(contentsOf:url(path),encoding:.utf8)}
        func check(_ value:Bool,_ message:String) {if !value {fatalError(message)}}
        func reject<T>(_ message:String,_ operation:() throws -> T) {
            do {_ = try operation(); fatalError(message)} catch {}
        }
        func proposal(_ path:String,_ text:String,old:String?=nil) throws -> (FileAction,UndoStore.Pending) {
            let tool = old == nil ? "create_file" : "edit_file"
            let fields = old.map {["path":path,"old_text":$0,"new_text":text]} ?? ["path":path,"content":text]
            let args = try JSONEncoder().encode(fields)
            let file = try FileAction(name:tool,arguments:String(decoding:args,as:UTF8.self),root:root)
            let pending = try store.prepare(root:root,path:file.path,name:tool,digest:file.undoDigest)
            return (file,pending)
        }
        func change(_ path:String,_ text:String,old:String?=nil) throws -> String {
            let (file,pending) = try proposal(path,text,old:old)
            _ = try file.apply()
            return try store.commit(pending)
        }

        let first = "klasör/oyun.html"
        let (create,pending) = try proposal(first,"ilk\n")
        check(!fm.fileExists(atPath:url(first).path),"prepare modified project")
        reject("unapplied action accepted"){try store.commit(pending)}
        reject("command accepted"){try store.prepare(root:root,path:first,name:"run_command",digest:create.undoDigest)}
        reject("invalid digest accepted"){try store.prepare(root:root,path:first,name:"create_file",digest:"xx")}
        reject("different path accepted"){try store.prepare(root:root,path:"klasör/other.html",name:"create_file",digest:create.undoDigest)}
        _ = try create.apply()
        let id = try store.commit(pending)
        check(store.contains(id),"missing checkpoint")
        reject("duplicate commit accepted"){try store.commit(pending)}
        reject("wrong root accepted"){try store.undo(id,root:area)}
        let removal = try store.inspect(id,root:root)
        check(removal.created && removal.path == first && removal.preview.contains("+++ /dev/null") &&
              removal.preview.contains("-ilk"),"missing deletion preview")
        let edit = try change(first,"orta",old:"ilk")
        let last = try change(first,"son",old:"orta")
        let other = try change("independent.txt","independent")
        let preview = try store.inspect(last,root:root)
        check(!preview.created && preview.preview.contains("-son\n+orta"),"missing edit reversal")
        reject("earlier edit accepted out of order"){try store.undo(edit,root:root)}
        reject("creation removed later edits"){try store.undo(id,root:root)}
        try store.undo(last,root:root)
        check(try read(first) == "orta\n","bad immediate undo")
        try store.undo(edit,root:root)
        check(try read(first) == "ilk\n","bad predecessor undo")
        try write("klasör/koru.txt","keep")
        try store.undo(id,root:root)
        check(!fm.fileExists(atPath:url(first).path),"file remains")
        check(try read("klasör/koru.txt") == "keep","directory affected")
        check(try read("independent.txt") == "independent","unrelated file affected")
        try store.undo(other,root:root)
        reject("checkpoint reusable"){try store.undo(other,root:root)}
        let empty = try change("empty.txt","")
        check(try store.inspect(empty,root:root).preview.contains("Boş dosya"),"empty removal preview")
        try store.undo(empty,root:root)

        let original = "#!/bin/sh\r\necho A\r\n" + String(repeating:"b\r\n",count:20000)
        try write("script.sh",original)
        try fm.setAttributes([.posixPermissions:0o751],ofItemAtPath:url("script.sh").path)
        let long = try change("script.sh","echo B\n",old:"echo A\n")
        try store.undo(long,root:root)
        check(try Data(contentsOf:url("script.sh")) == Data(original.utf8),"large file byte mismatch")
        check(try fm.attributesOfItem(atPath:url("script.sh").path)[.posixPermissions] as? Int == 0o751,"mode lost")
        let (before,after) = try proposal("script.sh","echo D",old:"echo A")
        _ = try before.apply()
        try write("script.sh","changed externally")
        reject("unapproved content entered history"){try store.commit(after)}
        reject("stale digest accepted"){try store.prepare(root:root,path:"script.sh",name:"edit_file",digest:before.undoDigest)}

        try write("manual","before")
        let manual = try change("manual","new",old:"before")
        _ = try store.inspect(manual,root:root)
        try write("manual","external")
        reject("edit after inspection overwritten"){try store.undo(manual,root:root)}
        check(try read("manual") == "external","external content lost")
        let replaced = try change("replace","same")
        try fm.moveItem(at:url("replace"),to:url("saved"))
        try write("replace","same")
        reject("identical replacement removed"){try store.undo(replaced,root:root)}
        let swapped = try change("links","known")
        try fm.linkItem(at:url("links"),to:url("alias"))
        reject("hard link accepted"){try store.undo(swapped,root:root)}
        try fm.moveItem(at:url("links"),to:url("other"))
        try fm.createSymbolicLink(at:url("links"),withDestinationURL:url("alias"))
        reject("symbolic link accepted"){try store.undo(swapped,root:root)}
        let folder = try change("parent/dir.txt","known")
        try fm.moveItem(at:url("parent"),to:url("parent-old"))
        try fm.createDirectory(at:url("parent"),withIntermediateDirectories:false)
        try fm.moveItem(at:url("parent-old/dir.txt"),to:url("parent/dir.txt"))
        reject("replaced parent accepted"){try store.undo(folder,root:root)}
        check(try read("parent/dir.txt") == "known","substitute folder affected")
        let mode = try change("mode","keep")
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:url("mode").path)
        reject("mode change ignored"){try store.undo(mode,root:root)}
        let altered = try change("altered","keep")
        try fm.setAttributes([.modificationDate:Date(timeIntervalSince1970:100)],ofItemAtPath:url("altered").path)
        reject("new modification time ignored"){try store.undo(altered,root:root)}
        reject("traversal"){try store.prepare(root:root,path:"../unsafe",name:"create_file",digest:create.undoDigest)}
        reject("secret path"){try store.prepare(root:root,path:".env",name:"create_file",digest:create.undoDigest)}

        store.clear()
        var ids = [String]()
        for i in 0..<41 { ids.append(try change("file-\(i)","record")) }
        check(!store.contains(ids[0]) && store.contains(ids[1]),"bad history limit")
        reject("evicted checkpoint applied"){try store.undo(ids[0],root:root)}
        let (staged,expired) = try proposal("temp2","before expiration")
        store.clear()
        _ = try staged.apply()
        reject("expired proposal committed"){try store.commit(expired)}
        check(!store.contains(ids[1]),"checkpoint survived clear")
        check(try fm.contentsOfDirectory(atPath:root.path).allSatisfy{!$0.hasPrefix(".yorunge-")},"stale staging file")
        print("OK local undo, exact content, chained edits, isolated creation removal, races, links, permissions and eviction")
    }
}
