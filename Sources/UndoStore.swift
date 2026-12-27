import Foundation
import Darwin

/// Session-local file checkpoints. A checkpoint never stores handles, writes
/// history to disk, or includes the contents of unrelated project files.
final class UndoStore {
    struct Pending {
        fileprivate let session:UUID
        fileprivate let id = UUID().uuidString
        fileprivate let root:URL
        fileprivate let path:String
        fileprivate let parents:[FileAction.Identity]
        fileprivate let before:Data?
        fileprivate let originalStamp:String
        fileprivate let expectedContent:String
    }

    struct Info {
        let path:String
        let preview:String
        let created:Bool
    }

    private struct Record {
        let pending:Pending
        var appliedStamp:String
    }
    private var session = UUID()
    private var records:[Record] = []
    private static let changed = Problem("Dosya veya klasör işlemden sonra değişti. Üzerine yazmamak için geri alma durduruldu.")
    private static let missing = Problem("Bu değişikliğin geri alma kaydı artık yok veya başka bir projeye ait.")
    private static let invalid = Problem("Geri alma kaydı onaylanan dosyayla eşleşmiyor.")

    func clear() {
        session = UUID()
        records.removeAll()
    }
    func clear(root:URL) {
        records.removeAll{$0.pending.root.path==root.standardizedFileURL.path}
    }
    func contains(_ id:String) -> Bool { records.contains { $0.pending.id == id } }

    private func snapshot(root:URL,path:String) throws -> FileAction.Snapshot {
        let parts = try ProjectTools.components(path)
        guard !parts.isEmpty, parts.joined(separator:"/") == path,
              root.standardizedFileURL.path != NSHomeDirectory() else {throw Self.invalid}
        return try FileAction.Snapshot(root:root,parts:parts)
    }

    /// Call just before accepting a create/edit proposal. Untrusted input from
    /// the model is never parsed as a patch or used to reconstruct old bytes.
    func prepare(root:URL, path:String, name:String, digest:String) throws -> Pending {
        let root = root.standardizedFileURL
        let before = try snapshot(root:root,path:path)
        let parts = digest.components(separatedBy:".")
        let expectedName = before.file == nil ? "create_file":"edit_file"
        guard name == expectedName, parts.count == 2, before.approvalStamp(path:path) == parts[0],
              Data(base64Encoded:parts[1])?.count == 32 else {throw Self.invalid}
        return Pending(session:session,root:root,path:path,parents:before.chain,
                       before:before.file?.data,originalStamp:before.stamp,expectedContent:parts[1])
    }

    /// Call only after a successful tool_end. A failed or refused operation
    /// consumes neither a slot nor a previously valid checkpoint.
    func commit(_ pending:Pending) throws -> String {
        guard pending.session == session, !contains(pending.id) else {throw Self.invalid}
        let saved = try snapshot(root:pending.root,path:pending.path)
        guard saved.chain.starts(with:pending.parents), let file = saved.file,
              FileAction.contentDigest(file.data) == pending.expectedContent else {throw Self.invalid}
        records.append(Record(pending:pending,appliedStamp:saved.stamp))
        if records.count > 40 { records.removeFirst() }
        return pending.id
    }

    private func verified(_ id:String, root:URL) throws -> (Int,FileAction.Snapshot) {
        guard let index = records.firstIndex(where:{$0.pending.id == id}),
              root.standardizedFileURL.path == records[index].pending.root.path else {throw Self.missing}
        let record = records[index]
        guard let current = try? snapshot(root:record.pending.root,path:record.pending.path),
              current.file != nil, current.stamp == record.appliedStamp else {throw Self.changed}
        return (index,current)
    }

    func verifiedStamp(_ id:String,root:URL,path:String)throws->String {
        let (index,snapshot)=try verified(id,root:root)
        guard records[index].pending.path.utf8.elementsEqual(path.utf8) else {throw Self.invalid}
        return snapshot.approvalStamp(path:path)
    }

    func verifiedHTML(_ id:String,root:URL,path:String)throws->Data {
        let (index,snapshot)=try verified(id,root:root)
        guard records[index].pending.path.utf8.elementsEqual(path.utf8),
              let file=snapshot.file,file.mode & 0o111 == 0 else {throw Self.invalid}
        return file.data
    }

    func inspect(_ id:String, root:URL) throws -> Info {
        let (index,current) = try verified(id,root:root)
        guard let data = current.file?.data else {throw Self.changed}
        let p = records[index].pending
        let preview = try FileAction.diff(path:p.path,old:data,new:p.before ?? Data(),folders:0,deleting:p.before == nil)
        return Info(path:p.path,preview:preview,created:p.before == nil)
    }

    /// One explicit confirmation reverses one file change. Revalidate even if
    /// inspect just succeeded: the user may have kept the sheet open for a while.
    func undo(_ id:String, root:URL) throws {
        let (index,current) = try verified(id,root:root)
        let record = records[index]
        let p = record.pending
        if let old = p.before {
            let action = try FileAction(restoring:old,root:p.root,path:p.path,expected:record.appliedStamp)
            _ = try action.apply()
            // A successful atomic restoration creates a new inode. Rebind only
            // the immediate predecessor of this exact version for another undo.
            if let previous = records[..<index].lastIndex(where:{
                $0.pending.root.path == p.root.path && $0.pending.path == p.path && $0.appliedStamp == p.originalStamp
            }), let restored = try? snapshot(root:p.root,path:p.path), restored.chain == current.chain,
               restored.file?.data == old {
                records[previous].appliedStamp = restored.stamp
            }
        } else {
            try Self.removeReviewed(root:p.root,path:p.path,current:current)
        }
        records.remove(at:index)
    }

    /// Move the entry aside exclusively before removal. Unlike unlink(path),
    /// this can verify what actually moved and recover a concurrent substitution.
    /// Parent folders are deliberately retained, even when empty.
    static func removeReviewed(root:URL,path:String,current:FileAction.Snapshot) throws {
        guard let original = current.file, current.remaining.count == 1,
              let name = current.remaining.first else {throw Self.changed}
        let parent = current.parent.fileDescriptor
        let temp = ".yorunge-undo-" + UUID().uuidString
        let flags = UInt32(RENAME_EXCL | RENAME_NOFOLLOW_ANY)
        let parts=try ProjectTools.components(path)
        guard !parts.isEmpty,parts.joined(separator:"/")==path,parts.last==name else {throw Self.invalid}
        try current.verify(FileAction.Snapshot(root:root,parts:parts))
        guard !Task.isCancelled, original.identity.matches(parent,name),
              renameatx_np(parent,name,parent,temp,flags) == 0 else {throw Self.changed}
        guard original.identity.matches(parent,temp), original.unchangedAfterSwap(),
              original.identity.matches(parent,temp), unlinkat(parent,temp,0) == 0 else {
            guard renameatx_np(parent,temp,parent,name,flags) == 0 else {
                throw Problem("Dosya eşzamanlı değişti. Proje klasöründeki \(temp) yedeğini incele.")
            }
            throw Self.changed
        }
    }
}
