import Foundation

// Purely in-memory preferences. No access to the user's real library or NAS.
private final class TestSkillDefaults:UserDefaults {
    var values:[String:Any]=[:]
    override func object(forKey key:String)->Any? {values[key]}
    override func set(_ value:Any?,forKey key:String) {values[key]=value}
}

@main @MainActor struct SkillStorageTests {
    static let fm=FileManager.default
    static let sample=Data(#"{"skill":"ÖRNEK_BECERİ","trigger":"Gizli metin"}"#.utf8)
    static let next=Data(#"{"skill":"GÜNCEL_BECERİ","status":"disabled"}"#.utf8)

    static func check(_ assertion:@autoclosure () throws -> Bool, line:Int = #line) throws {
        guard try assertion() else {fatalError("Skill storage failed at line \(line)")}
    }

    static func wait(_ store:SkillStorage,fail:Bool=false) async throws {
        for _ in 0..<300 {
            if !store.busy && (!fail || !store.issue.isEmpty) {return}
            try await Task.sleep(for:.milliseconds(10))
        }
        fatalError("Skill storage timed out")
    }

    static func location(_ base:URL,_ name:String) -> URL {
        base.appendingPathComponent(name,isDirectory:true)
    }

    static func main() async throws {
        let root=location(fm.temporaryDirectory,"Yorunge-SkillTests-"+UUID().uuidString)
        try fm.createDirectory(at:root,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer {try? fm.removeItem(at:root)}
        var loaded:Data?
        let memory=SkillStorage()
        memory.onLoad={loaded=$0}
        memory.start()
        memory.save(sample)
        memory.retry()
        try check(loaded==sample && memory.directory==nil && !memory.busy)
        try check(try fm.contentsOfDirectory(atPath:root.path).isEmpty)

        let local=location(root,"Beceriler")
        let document=local.appendingPathComponent("skills.yorunge")
        let secret=local.appendingPathComponent(".skill-key")
        let prefs=TestSkillDefaults()
        let store=SkillStorage(directory:local,defaults:prefs)
        store.onLoad={loaded=$0}
        store.start()
        try check(store.issue.isEmpty && loaded==nil && !store.isCustom)
        let maxData=Data(repeating:0x20,count:2*1024*1024)
        store.save(maxData)
        store.retry()
        try check(loaded==maxData)
        store.save(maxData+Data([1]))
        try check(!store.issue.isEmpty && loaded==nil)
        store.retry()
        try check(loaded==maxData)
        store.save(sample)
        store.flush()
        let original=try Data(contentsOf:document)
        let key=try Data(contentsOf:secret)
        try check(key.count==32 && original.range(of:sample)==nil && original.range(of:key)==nil)
        for (url,mode) in [(local,0o700),(document,0o600),(secret,0o600)] {
            try check(try fm.attributesOfItem(atPath:url.path)[.posixPermissions] as? Int == mode)
        }
        let restored=SkillStorage(directory:local,defaults:prefs)
        restored.onLoad={loaded=$0}
        restored.start()
        try check(loaded==sample && restored.issue.isEmpty)

        // Reject a modified file between reads and writes, and never overwrite it.
        var corrupted=original
        corrupted[20]^=0xff
        try corrupted.write(to:document)
        store.save(next)
        try check(!store.issue.isEmpty && loaded==nil)
        store.retry()
        store.save(next)
        try check(!store.issue.isEmpty && loaded==nil)
        try check(try Data(contentsOf:document)==corrupted)
        try original.write(to:document)
        store.retry()
        try check(loaded==sample && store.issue.isEmpty)
        store.save(next)
        let newest=try Data(contentsOf:document)
        try original.write(to:document)
        store.retry()
        try check(!store.issue.isEmpty && loaded==nil)
        try newest.write(to:document)
        store.retry()
        try check(loaded==next && store.issue.isEmpty)
        // Authenticated file bytes cannot be accepted with a different key.
        try Data(repeating:0x15,count:32).write(to:secret)
        let badKey=SkillStorage(directory:local,defaults:prefs)
        badKey.onLoad={loaded=$0}
        badKey.start()
        try check(!badKey.issue.isEmpty && loaded==nil)
        try key.write(to:secret)
        let hidden=root.appendingPathComponent("held")
        try fm.moveItem(at:document,to:hidden)
        store.retry()
        try check(!store.issue.isEmpty && loaded==nil)
        try fm.createSymbolicLink(at:document,withDestinationURL:hidden)
        store.retry()
        try check(!store.issue.isEmpty && loaded==nil)
        try fm.removeItem(at:document)
        try fm.linkItem(at:hidden,to:document)
        store.retry()
        try check(!store.issue.isEmpty && loaded==nil)
        try fm.removeItem(at:document)
        try fm.moveItem(at:hidden,to:document)
        store.retry()
        try check(loaded==next && store.issue.isEmpty)
        print("OK private skill vault, size bounds, authenticated restore, changed bytes, replay and link isolation")

        let share=location(root,"Named volume")
        let leaf=location(share,"Yorunge-Beceriler")
        let missing=location(root,"Offline")
        try fm.createDirectory(at:share,withIntermediateDirectories:false)
        let ticket=store.generation
        store.selectFolder(share)
        try check(loaded==nil && store.busy && store.isCustom && store.generation != ticket)
        try await wait(store)
        try check(loaded==nil && store.issue.isEmpty && store.directory==leaf)
        let names=try fm.contentsOfDirectory(atPath:leaf.path)
        try check(names.count==1 && names[0].hasSuffix(".yorunge"))
        let remote=leaf.appendingPathComponent(names[0])
        let firstBytes=try Data(contentsOf:remote)
        store.save(next)
        store.save(sample)
        store.finishPendingWrites()
        let remoteBytes=try Data(contentsOf:remote)
        try check(remoteBytes != firstBytes && remoteBytes.range(of:sample)==nil && remoteBytes.range(of:key)==nil)
        try check(try Data(contentsOf:document)==newest)
        let restoredShare=SkillStorage(directory:local,defaults:prefs)
        restoredShare.onLoad={loaded=$0}
        restoredShare.start()
        try await wait(restoredShare)
        try check(loaded==sample && restoredShare.issue.isEmpty && restoredShare.isCustom)

        // Each installation uses a different name and its own local key.
        let other=SkillStorage(directory:location(root,"Second local"),defaults:TestSkillDefaults())
        other.start()
        other.selectFolder(share)
        try await wait(other)
        try check(other.issue.isEmpty)
        try check(try fm.contentsOfDirectory(atPath:leaf.path).count==2)
        other.save(next)
        other.finishPendingWrites()
        try check(try Data(contentsOf:remote)==remoteBytes)

        try firstBytes.write(to:remote)
        restoredShare.retry()
        try await wait(restoredShare)
        try check(!restoredShare.issue.isEmpty && loaded==nil)
        try remoteBytes.write(to:remote)
        restoredShare.retry()
        try await wait(restoredShare)
        try check(loaded==sample && restoredShare.issue.isEmpty)
        try fm.moveItem(at:share,to:missing)
        restoredShare.save(next)
        try await wait(restoredShare,fail:true)
        try check(!restoredShare.issue.isEmpty && loaded==nil)
        try check(!fm.fileExists(atPath:share.path))
        let offline=SkillStorage(directory:local,defaults:prefs)
        offline.onLoad={loaded=$0}
        offline.start()
        try await wait(offline)
        try check(offline.isCustom && !offline.issue.isEmpty && loaded==nil)
        offline.save(next)
        try check(try Data(contentsOf:document)==newest)
        try fm.createSymbolicLink(at:share,withDestinationURL:missing)
        offline.retry()
        try await wait(offline)
        try check(!offline.issue.isEmpty && loaded==nil)
        try fm.removeItem(at:share)
        try fm.moveItem(at:missing,to:share)
        offline.retry()
        try await wait(offline)
        try check(loaded==sample && offline.issue.isEmpty)
        offline.useDefaultFolder()
        try check(loaded==next && offline.issue.isEmpty && !offline.isCustom)
        offline.selectFolder(URL(string:"smb://test@example.invalid/share")!)
        try check(!offline.issue.isEmpty && !offline.issue.contains("example") && loaded==nil)
        offline.useDefaultFolder()
        try check(loaded==next)
        print("OK selected skill folder, local key isolation, independent users, restart, no fallback and reconnect")
    }
}
