import Foundation
import CryptoKit

@main enum PersonalArchiveTests {
    private static func rejects(_ action: () async throws -> Void) async {
        do { try await action(); fatalError("Unexpected archive acceptance") } catch {}
    }
    static func main() async throws {
        let fm = FileManager.default
        let root = URL(fileURLWithPath:"/private/tmp",isDirectory:true).appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions:0o700])
        defer { try? fm.removeItem(at:root) }
        let zip = root.appendingPathComponent("fake.zip")
        let fake = Process()
        fake.executableURL=URL(fileURLWithPath:"/usr/bin/python3")
        fake.arguments=["-I","-B","-c",#"""
import json, sys, zipfile
def row(parent,role,parts):
    return dict(parent=parent,message=dict(author=dict(role=role),content=dict(content_type='multimodal_text',parts=parts)))
first=dict(id='one',title='Deneme',current_node='end',create_time=11,mapping={
    'start':row(None,'user',['SYNTHETIC_PRIVATE_TOKEN']),
    'end':row('start','assistant',[dict(content_type='audio_transcription',text='Işık değişimi')])})
empty=dict(id='two',title='İkinci',current_node='root',is_archived=True,mapping={'root': dict(message=None,parent=None)})
with zipfile.ZipFile(sys.argv[1],'w',zipfile.ZIP_DEFLATED) as z:
    z.writestr('conversations.json',json.dumps([first,empty,first]))
"""#,zip.path]
        try fake.run()
        fake.waitUntilExit()
        precondition(fake.terminationStatus==0)
        let script = URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent("Scripts/chat_archive_reader.py")
        let vault = PersonalVault(directory:root.appendingPathComponent("Private"))
        let target = vault.directory.appendingPathComponent(PersonalVault.name)
        let key = SymmetricKey(size:.bits256)
        func session() -> PersonalArchive { PersonalArchive(vault:vault,script:script,key:{ _ in key }) }
        let store = session()
        let none = try await store.unlock()
        precondition(none == nil)
        let result = try await store.replace(from:zip)
        precondition(result.chats==2 && result.messages==2 && result.transcripts==1 && result.empty==1)
        let bytes = try Data(contentsOf:target)
        precondition(bytes.range(of:Data("SQLite format".utf8)) == nil && bytes.range(of:Data("SYNTHETIC_PRIVATE_TOKEN".utf8)) == nil)
        let mode = try fm.attributesOfItem(atPath:target.path)[.posixPermissions] as? NSNumber
        precondition(mode?.intValue==0o600)
        await store.lock()
        await rejects { _ = try await store.search("", archivedOnly:false, limit:1, offset:0) }
        await rejects { _ = try await session().replace(from:zip) }
        await rejects { _ = try vault.load { _ in SymmetricKey(size:.bits256) } }
        let saved = try await store.unlock()
        precondition(saved?.messages==2)
        let hits = try await store.search("isik",archivedOnly:false,limit:5,offset:0)
        precondition(hits.count==1)
        let lines = try await store.messages(chat:hits[0].id)
        precondition(lines.count==2 && lines[1].speech && lines[1].text=="Işık değişimi")
        _ = try await store.replace(from:zip)
        let replaced = try Data(contentsOf:target)
        precondition(replaced != bytes)
        try Data("invalid".utf8).write(to:zip)
        await rejects { _ = try await store.replace(from:zip) }
        let untouched = try Data(contentsOf:target)
        precondition(untouched == replaced)
        var broken = replaced
        broken[broken.count/2] ^= 1
        try broken.write(to:target)
        await rejects { _ = try await session().unlock() }
        await rejects { try vault.publish(bytes, replacing:true) { _ in key } }
        try fm.removeItem(at:target)
        try fm.createSymbolicLink(at:target,withDestinationURL:zip)
        await rejects { _ = try await session().unlock() }
        try fm.createDirectory(at:root.appendingPathComponent(".git"),withIntermediateDirectories:false)
        await rejects { try PersonalVault(directory:root.appendingPathComponent("Repo")).publish(bytes,replacing:false) { _ in key } }
        print("OK private archive, ZIP, transcripts, lock, no plaintext, tamper, rollback, Git and link guards")
    }
}
