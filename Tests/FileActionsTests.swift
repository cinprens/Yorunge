import Foundation
import Darwin

@main struct FileActionsTests {
    static func main() throws {
        let fm = FileManager.default
        let area = fm.temporaryDirectory.appendingPathComponent("yorunge-files-" + UUID().uuidString)
        let root = area.appendingPathComponent("projekt")
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        defer {try? fm.removeItem(at:area)}
        func url(_ path:String) -> URL {root.appendingPathComponent(path)}
        func write(_ path:String,_ body:String) throws {try Data(body.utf8).write(to:url(path))}
        func text(_ path:String) throws -> String {try String(contentsOf:url(path),encoding:.utf8)}
        func action(_ name:String, _ fields:[String:String]) throws -> FileAction {
            let data = try JSONSerialization.data(withJSONObject:fields)
            return try FileAction(name:name,arguments:String(decoding:data,as:UTF8.self),root:root)
        }
        func create(_ path:String,_ body:String = "örnek\n") throws -> FileAction {
            try action("create_file",["path":path,"content":body])
        }
        func edit(_ path:String,_ old:String,_ new:String) throws -> FileAction {
            try action("edit_file",["path":path,"old_text":old,"new_text":new])
        }
        func check(_ b:Bool,_ msg:String) {if !b {fatalError(msg)}}
        func reject<T>(_ message:String,_ op:() throws -> T) {
            do {_ = try op(); fatalError(message)} catch {}
        }
        check(JSONSerialization.isValidJSONObject(FileAction.schemas),"Invalid schema")
        let add = try create("notlar/yeni/bilgi.txt","bir\niki\n")
        check(add.preview.contains("+bir\n+iki\n") && add.preview.contains("notlar/yeni/"),add.preview)
        check(!fm.fileExists(atPath:url("notlar").path),"Preview changed disk")
        _ = try add.apply()
        check(try text(add.path) == "bir\niki\n","Content on nested creation")
        reject("Reapplying same create"){try add.apply()}
        let simple = try create("./other.txt","")
        _ = try simple.apply()
        check(try text("other.txt").isEmpty,"Empty file")
        reject("Existing file"){try create("other.txt")}
        let conflict = try create("conflict.txt")
        try write(conflict.path,"don't overwrite")
        reject("Clobbering file created since approval"){try conflict.apply()}
        check(try text(conflict.path) == "don't overwrite","Clobbered file")
        try write("script.sh","#!/bin/sh\r\necho bir\r\necho iki\r\n")
        try fm.setAttributes([.posixPermissions:0o751],ofItemAtPath:url("script.sh").path)
        let change = try edit("script.sh","echo bir\necho iki","echo üç\necho dört")
        check(change.preview.contains("-echo bir") && change.preview.contains("+echo dört"),change.preview)
        _ = try change.apply()
        check(try text(change.path) == "#!/bin/sh\r\necho üç\r\necho dört\r\n","Preserve CRLF")
        check(try fm.attributesOfItem(atPath:url("script.sh").path)[.posixPermissions] as? Int == 0o751,"Lost mode")
        reject("Reapplying edit"){try change.apply()}
        let cut = try edit("script.sh","echo dört\r\n","")
        _ = try cut.apply()
        check(try text(cut.path) == "#!/bin/sh\r\necho üç\r\n","Deleted wrong lines")
        try write("dup.txt","aaaa")
        reject("Empty match"){try edit("dup.txt","","OK")}
        reject("Nonexistent match"){try edit("dup.txt","A","OK")}
        reject("Overlapping match"){try edit("dup.txt","aaa","OK")}
        reject("No-op"){try edit("dup.txt","aaaa","aaaa")}
        let stale = try edit("dup.txt","aaaa","b")
        try write("dup.txt","changed")
        reject("Edited after approval"){try stale.apply()}
        check(try text(stale.path) == "changed","Overwrote changed file")
        try write("metadata.txt","hazır")
        let metadata = try edit("metadata.txt","hazır","çalışıyor")
        let attr = "local.yorunge.test"
        check(setxattr(url("metadata.txt").path,attr,"x",1,0,0)==0,"Set metadata after preview")
        _ = try metadata.apply()
        check(try text("metadata.txt") == "çalışıyor","Metadata-only change rejected")
        check(getxattr(url("metadata.txt").path,attr,nil,0,0,0)==1,"Metadata lost")
        let permissions = try edit("metadata.txt","çalışıyor","bitti")
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:url("metadata.txt").path)
        reject("Mode changed"){try permissions.apply()}
        let modified = try edit("metadata.txt","çalışıyor","bitti")
        try fm.setAttributes([.modificationDate:Date(timeIntervalSince1970:1000)],ofItemAtPath:url("metadata.txt").path)
        reject("Modification time changed"){try modified.apply()}
        let inode = try edit("dup.txt","changed","b")
        try write("replacement","changed")
        try fm.moveItem(at:url("dup.txt"),to:url("prior"))
        try fm.moveItem(at:url("replacement"),to:url("dup.txt"))
        reject("Identical replacement"){try inode.apply()}
        let linkRace = try edit("dup.txt","changed","rewritten")
        try fm.linkItem(at:url("dup.txt"),to:url("second-hard-link"))
        reject("Hard link created after approval"){try linkRace.apply()}
        check(try text("second-hard-link") == "changed","Hard link data lost")
        try write("last.txt","ilk satır\nson")
        let eol = try edit("last.txt","son","son\n")
        check(eol.preview.contains("Satır sonunda yeni satır yok"),eol.preview)
        _ = try eol.apply()
        check(try text("last.txt") == "ilk satır\nson\n","Final newline change lost")
        try write("accent.txt","e\u{301}")
        reject("Unicode-normalized non-exact match"){try edit("accent.txt","é","other")}
        let accent = try edit("accent.txt","e\u{301}","é")
        _ = try accent.apply()
        check(try Data(contentsOf:url("accent.txt")) == Data("é".utf8),"Wrong byte sequence")
        let staleParent = try create("notlar/new.txt")
        try fm.moveItem(at:url("notlar"),to:url("other-folder"))
        try fm.createDirectory(at:url("notlar"),withIntermediateDirectories:false)
        reject("Replaced parent"){try staleParent.apply()}
        let staleDir = try create("path/to/example")
        try fm.createSymbolicLink(at:url("path"),withDestinationURL:area)
        reject("Symlink after approval"){try staleDir.apply()}
        try write("../outside","outside")
        try fm.createSymbolicLink(at:url("link"),withDestinationURL:url("../outside"))
        try fm.linkItem(at:url("../outside"),to:url("hard"))
        try write("sensitive","-----BEGIN PRIVATE KEY-----")
        try write("binary","nul\0byte")
        try write("big",String(repeating:"A",count:262145))
        for key in ["link","hard","path/outside","../outside","binary","sensitive","big"] {
            reject("Unexpected edit of " + key){try edit(key,"outside","oops")}
        }
        for key in ["path/escape","../outside","/tmp/no","config.env",".git/config","secrets.txt","private.pem","a\0b","key\\file","safe\u{202e}.txt","./","file/."] {
            reject("Unexpected create of " + key){try create(key)}
        }
        reject("Secret output"){try create("api.txt","AWS_SECRET_ACCESS_KEY=abc")}
        reject("Oversize"){try create("big.txt", String(repeating:"A",count:32769))}
        reject("Preview too long"){try create("many.txt",String(repeating:"a\n",count:620))}
        reject("Preview control"){try create("bad.txt","bad\u{202e}elpmaxe")}
        check(try text("../outside") == "outside","External file changed")
        check(try fm.contentsOfDirectory(atPath:root.path).allSatisfy{!$0.hasPrefix(".yorunge-")},"Stale staging file")
        print("FileAction tests passed.")
    }
}
