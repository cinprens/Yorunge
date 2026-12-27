import Foundation
import Darwin
import CryptoKit

/// A proposal owns a snapshot, not just a pathname. Creation and editing remain side-effect
/// free until the approval channel calls apply(). All names passed to *at() are single components.
struct FileAction {
    static var schemas: [[String:Any]] {
        func tool(_ name: String, _ description: String, _ fields: [String:String]) -> [String:Any] {
            let parameters: [String:Any] = [
                "type":"object", "additionalProperties":false, "required":fields.keys.sorted(),
                "properties":fields.mapValues { ["type":"string", "description":$0] }
            ]
            return ["type":"function", "function":["name":name, "description":description, "parameters":parameters] as [String:Any]]
        }
        let path = "Relative project path, e.g. src/main.swift"
        return [
            tool("create_file", "Propose a new UTF-8 file, creating missing folders. Requires user approval. Never overwrites.",
                 ["path":path, "content":"Full file text, including final newline if desired"]),
            tool("edit_file", "Propose one exact replacement in a UTF-8 file. Read first. Requires user approval.",
                 ["path":path, "old_text":"Unique nonempty original text without line numbers. Include enough context.",
                  "new_text":"Replacement text, or empty to remove the matched text"])
        ]
    }

    let path: String
    let preview: String
    private let root: URL
    private let parts: [String]
    private let snapshot: Snapshot
    private let proposed: Data
    private static let changed = Problem("Dosya veya klasör onay öncesinden beri değişti. Yeniden inceleyip yeni bir öneri hazırla.")
    private static let failed = Problem("Dosya kaydedilemedi. Klasör ve dosya izinlerini kontrol et.")
    private static let tooLong = Problem("Tam fark önizlemeye sığmıyor. Daha küçük bir değişiklik öner.")

    /// The approval channel carries only a fingerprint of the proposal. The GUI
    /// takes its own local preimage and checks both ends of the transaction.
    var undoDigest: String { snapshot.approvalStamp(path:path) + "." + Self.contentDigest(proposed) }
    var projectIdentity: Identity {snapshot.chain[0]}
    var originalStamp:String {snapshot.approvalStamp(path:path)}

    // The optional, single-file grant covers only a small edit of the last
    // confirmed version. Unchanged context lines don't count against the limit.
    var smallEdit:Bool {
        guard let old=snapshot.file?.data else {return false}
        let start=zip(old,proposed).prefix(while: ==).count
        let end=zip(old.dropFirst(start).reversed(),proposed.dropFirst(start).reversed()).prefix(while: ==).count
        return max(old.count,proposed.count) - start - end <= 4096
    }

    // The app reconstructs this from the tool arguments. The writer repeats
    // the check on the original snapshot without trusting a model's verdict.
    var automaticIssue: String? {
        if let old = snapshot.file, old.mode & 0o111 != 0 {
            return "Çalıştırılabilir dosyaları elle incele."
        }
        return ApprovalPolicy.fileIssue(root:root,path:path,creating:snapshot.file == nil,
                                         old:snapshot.file?.data,new:proposed)
    }

    static func contentDigest(_ data:Data) -> String {
        Data(SHA256.hash(data:data)).base64EncodedString()
    }

    init(name: String, arguments: String, root: URL) throws {
        let create = name == "create_file"
        guard create || name == "edit_file", arguments.utf8.count <= 32768,
              let fields = try? JSONDecoder().decode([String:String].self, from:Data(arguments.utf8)),
              Set(fields.keys) == (create ? ["path","content"] : ["path","old_text","new_text"]),
              let target = fields["path"], !target.hasSuffix("/"), !target.hasSuffix("/.") else {
            throw Problem("Geçersiz dosya işlemi veya 32 KiB sınırını aşan girdi.")
        }
        let components = try ProjectTools.components(target)
        guard !components.isEmpty, components.allSatisfy({$0.utf8.count <= 255 && $0 == $0.trimmingCharacters(in:.whitespacesAndNewlines)}) else {
            throw Problem("Proje içindeki geçerli bir dosya yolunu kullan.")
        }
        let before = try Snapshot(root:root, parts:components)
        let proposal: Data
        if create {
            guard before.file == nil else { throw Problem("Dosya zaten var. Önce oku ve edit_file kullan.") }
            proposal = Data((fields["content"] ?? "").utf8)
        } else {
            guard let original = before.file, let old = fields["old_text"], let new = fields["new_text"] else {
                throw Problem("Düzenlenecek dosya bulunamadı.")
            }
            proposal = try Self.replacing(original.data, old:old, new:new)
        }
        try ProjectTools.validateText(proposal)
        self.root = root
        self.parts = components
        self.snapshot = before
        self.proposed = proposal
        self.path = components.joined(separator:"/")
        self.preview = try Self.diff(path:path, old:before.file?.data, new:proposal, folders:before.remaining.count - 1)
    }

    // A local timeline review lists whole files and may include missing files
    // or a change larger than the agent's inline diff limit.
    init(checkpoint data:Data, root:URL, path:String, reviewed:Snapshot) throws {
        let parts=try ProjectTools.components(path)
        guard !parts.isEmpty, parts.joined(separator:"/")==path else {throw Self.changed}
        try ProjectTools.validateText(data)
        self.root=root
        self.parts=parts
        self.path=path
        self.snapshot=reviewed
        self.proposed=data
        self.preview=""
    }

    /// Restore the exact previous bytes, even when a small edit affected a
    /// file larger than the model's tool argument limit.
    init(restoring data:Data, root:URL, path:String, expected:String) throws {
        let parts = try ProjectTools.components(path)
        guard !parts.isEmpty, parts.joined(separator:"/") == path else {throw Self.changed}
        let snapshot = try Snapshot(root:root, parts:parts)
        guard let current = snapshot.file, snapshot.stamp == expected else {throw Self.changed}
        try ProjectTools.validateText(data)
        self.root = root
        self.path = path
        self.parts = parts
        self.snapshot = snapshot
        self.proposed = data
        self.preview = try Self.diff(path:path,old:current.data,new:data,folders:0)
    }

    // Match bytes, not Unicode-normalized graphemes. For CRLF files, allow the model to
    // specify LF in its JSON and keep the existing file's line-ending convention.
    private static func replacing(_ bytes: Data, old: String, new: String) throws -> Data {
        let original = String(decoding:bytes,as:UTF8.self)
        let crlf = original.contains("\r\n") && !original.contains("\n")
        func normalized(_ text: String) -> Data {
            let value = crlf ? text.replacingOccurrences(of:"\r\n",with:"\n").replacingOccurrences(of:"\n",with:"\r\n") : text
            return Data(value.utf8)
        }
        let needle = normalized(old), replacement = normalized(new)
        guard !needle.isEmpty, let range = bytes.range(of:needle) else {throw Problem("old_text dosyada bulunamadı veya boş. Dosyayı yeniden oku.")}
        guard bytes.range(of:needle, in:(range.lowerBound+1)..<bytes.endIndex) == nil else {
            throw Problem("old_text birden fazla yerde geçiyor. Benzersiz bir bölüm seç.")
        }
        guard needle != replacement else {throw Problem("Önerilen işlem dosyayı değiştirmiyor.")}
        var result = bytes
        result.replaceSubrange(range, with:replacement)
        return result
    }

    static func diff(path:String, old:Data?, new:Data, folders:Int, deleting:Bool = false) throws -> String {
        func rows(_ data:Data) -> [Substring] {
            let text = String(decoding:data,as:UTF8.self)
            var start = text.startIndex, result = [Substring]()
            for i in text.indices where text[i].isNewline {
                result.append(text[start...i])
                start = text.index(after:i)
            }
            if start < text.endIndex {result.append(text[start...])}
            return result
        }
        let a = rows(old ?? Data()), b = rows(new)
        var first = 0, endA = a.count, endB = b.count
        while first < min(endA,endB) && a[first].utf8.elementsEqual(b[first].utf8) {first += 1}
        while first < min(endA,endB) && a[endA-1].utf8.elementsEqual(b[endB-1].utf8) {endA -= 1; endB -= 1}
        let from = max(0, first-2), toA = min(a.count,endA+2), toB = min(b.count,endB+2)
        guard toA + toB - 2*from <= 600 else {throw tooLong}
        var result = folders > 0 ? "Yeni klasörler  " + path.split(separator:"/").dropLast().joined(separator:"/") + "/\n" : ""
        result += "--- " + (old == nil ? "/dev/null" : "a/"+path) + "\n+++ " + (deleting ? "/dev/null" : "b/"+path) + "\n"
        result += "@@ -\(a.isEmpty ? 0 : from+1),\(toA-from) +\(b.isEmpty ? 0 : from+1),\(toB-from) @@\n"
        func line(_ sign: String, _ row: Substring) throws {
            let hasLF = row.last == "\n" || row.last == "\r\n"
            let body = hasLF ? row.dropLast() : row
            guard body.unicodeScalars.allSatisfy({$0 == "\t" || (!CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0))}) else {
                throw Problem("Dosyada gösterilemeyen kontrol karakterleri var.")
            }
            result += sign + String(body) + (row.last == "\r\n" ? " ␍" : "") + "\n"
            if !hasLF {result += "\\ Satır sonunda yeni satır yok\n"}
            guard result.utf8.count <= 49152 else { throw tooLong }
        }
        for r in a[from..<first] {try line(" ",r)}
        for r in a[first..<endA] {try line("-",r)}
        for r in b[first..<endB] {try line("+",r)}
        for r in b[endB..<toB] {try line(" ",r)}
        if (old == nil || deleting) && new.isEmpty {result += "(Boş dosya)\n"}
        return result
    }

    struct Identity: Equatable {
        let device:dev_t, inode:ino_t
        init(_ fd:Int32) throws {
            var st = stat()
            guard fstat(fd,&st) == 0 else {throw failed}
            device = st.st_dev
            inode = st.st_ino
        }
        func matches(_ dir:Int32, _ name:String) -> Bool {
            var st = stat()
            return fstatat(dir,name,&st,AT_SYMLINK_NOFOLLOW) == 0 && st.st_dev == device && st.st_ino == inode
        }
    }
    struct Original {
        let handle: FileHandle
        let identity: Identity
        let mode:mode_t
        let data:Data
        let group:gid_t, flags:UInt32
        let modified:timespec

        // The old file remains open across the swap. Verify its bytes once more before
        // removing the staging name, including changes made through an existing handle.
        func unchangedAfterSwap() -> Bool {
            var st = stat()
            let fd = handle.fileDescriptor
            guard fstat(fd,&st) == 0, st.st_nlink == 1, st.st_size == data.count,
                  st.st_mode & 0o7777 == mode, lseek(fd,0,SEEK_SET) == 0 else { return false }
            return (try? ProjectTools.Scan(device:identity.device).read(fd)) == data
        }
    }
    struct Snapshot {
        let parent:FileHandle
        let chain:[Identity]
        let remaining:[String]
        let file: Original?

        var stamp:String {
            let directories = chain.map { "\($0.device).\($0.inode)" }.joined(separator:"/")
            var key = directories + ":" + String(remaining.count)
            if let f = file {
                key += ":\(f.identity.device).\(f.identity.inode):\(f.mode):\(f.group):\(f.flags)"
                key += ":\(f.modified.tv_sec).\(f.modified.tv_nsec):" + FileAction.contentDigest(f.data)
            }
            return FileAction.contentDigest(Data(key.utf8))
        }

        func approvalStamp(path:String) -> String {
            // Two new files under the same directory have identical preimages.
            // Make their approvals distinct even when the proposed text matches.
            FileAction.contentDigest(Data((stamp + ":" + path).utf8))
        }

        init(root:URL, parts:[String]) throws {
            var parent = FileHandle(fileDescriptor:try ProjectTools.openRoot(root),closeOnDealloc:true)
            let top = try Identity(parent.fileDescriptor)
            let scan = ProjectTools.Scan(device:top.device)
            var dirs = [top], original:Original?
            for (index,name) in parts.enumerated() {
                let dir = parent.fileDescriptor
                var st = stat()
                if fstatat(dir,name,&st,AT_SYMLINK_NOFOLLOW) != 0 {
                    guard errno == ENOENT else {throw failed}
                    break
                }
                let (fd,isDir) = try scan.openChild(dir,name)
                let node = FileHandle(fileDescriptor:fd,closeOnDealloc:true)
                let identity = try Identity(fd)
                guard identity.matches(dir,name), isDir == (index < parts.count-1) else {throw changed}
                if isDir {
                    parent = node
                    dirs.append(identity)
                } else {
                    guard fstat(fd,&st) == 0, st.st_uid == geteuid(), st.st_mode & 0o7000 == 0,
                          st.st_mode & 0o200 != 0, faccessat(dir,name,W_OK,AT_SYMLINK_NOFOLLOW) == 0 else {throw failed}
                    let data = try scan.read(fd)
                    guard data.count == st.st_size else {throw changed}
                    // macOS can add a privacy attribute while the approval sheet is open.
                    // That changes ctime even when the file content and permissions are intact.
                    original = Original(handle:node, identity:identity, mode:st.st_mode & 0o777, data:data,
                                        group:st.st_gid, flags:st.st_flags, modified:st.st_mtimespec)
                }
            }
            self.parent = parent
            self.chain = dirs
            self.remaining = Array(parts.dropFirst(dirs.count-1))
            self.file = original
        }
        func verify(_ other:Snapshot) throws {
            guard chain == other.chain, remaining == other.remaining, file?.identity == other.file?.identity,
                  file?.mode == other.file?.mode, file?.group == other.file?.group, file?.flags == other.file?.flags,
                  file?.modified.tv_sec == other.file?.modified.tv_sec,
                  file?.modified.tv_nsec == other.file?.modified.tv_nsec,
                  file?.data == other.file?.data else {throw changed}
        }
    }

    /// Stage a new file or directory tree alongside the destination. The only visible
    /// project change is a single same-directory rename after a second validation.
    func apply(autoDigest:String? = nil) throws -> String {
        if let autoDigest {
            guard autoDigest == undoDigest else {throw Self.changed}
            if let issue=automaticIssue {throw Problem(issue)}
        }
        try snapshot.verify(Snapshot(root:root,parts:parts))
        let parent = snapshot.parent.fileDescriptor
        let tail = snapshot.remaining
        let target = tail[0], temp = ".yorunge-" + UUID().uuidString
        var dirs:[(Int32,String,Int32)] = []
        var dir = parent, published = false
        defer {
            for (ancestor,name,child) in dirs.reversed() {
                if !published, (try? Identity(child).matches(ancestor,name)) == true {unlinkat(ancestor,name,AT_REMOVEDIR)}
                close(child)
            }
        }
        for i in tail.indices.dropLast() {
            let name = i == 0 ? temp : tail[i]
            guard mkdirat(dir,name,0o700) == 0 else {throw Self.failed}
            let child = openat(dir,name,O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard child >= 0 else {unlinkat(dir,name,AT_REMOVEDIR);throw Self.failed}
            dirs.append((dir,name,child))
            dir = child
        }
        let name = tail.count == 1 ? temp : tail[tail.count-1]
        let output = openat(dir,name,O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC,0o600)
        guard output >= 0 else {throw Self.failed}
        defer {
            if !published, (try? Identity(output).matches(dir,name)) == true {unlinkat(dir,name,0)}
            close(output)
        }
        let staged = try Identity(output)
        try FileHandle(fileDescriptor:output,closeOnDealloc:false).write(contentsOf:proposed)
        if let file = snapshot.file {
            guard fcopyfile(file.handle.fileDescriptor,output,nil,copyfile_flags_t(COPYFILE_ACL | COPYFILE_XATTR)) == 0,
                  fchmod(output,file.mode) == 0 else {throw Self.failed}
        }
        guard fsync(output) == 0 else {throw Self.failed}
        try snapshot.verify(Snapshot(root:root,parts:parts))
        if autoDigest != nil, let issue=automaticIssue {throw Problem(issue)}
        for (ancestor,component,child) in dirs {
            guard try Identity(child).matches(ancestor,component) else {throw Self.changed}
        }
        guard staged.matches(dir,name), !Task.isCancelled else {throw Self.changed}
        if let file = snapshot.file {
            guard file.identity.matches(parent,target),
                  renameatx_np(parent,temp,parent,target,UInt32(RENAME_SWAP | RENAME_NOFOLLOW_ANY)) == 0 else {throw Self.failed}
            published = true
            // A race between validation and swap must never discard a different file.
            guard file.identity.matches(parent,temp), file.unchangedAfterSwap() else {
                if staged.matches(parent,target) && renameatx_np(parent,temp,parent,target,UInt32(RENAME_SWAP | RENAME_NOFOLLOW_ANY)) == 0 {
                    published = false
                    throw Self.changed
                }
                throw Problem("Eşzamanlı değişiklik geri alınamadı. Klasördeki \(temp) yedeğini incele.")
            }
            guard unlinkat(parent,temp,0) == 0 else {throw Problem("Düzenleme kaydedildi ancak geçici dosya temizlenemedi.")}
        } else {
            guard renameatx_np(parent,temp,parent,target,UInt32(RENAME_EXCL | RENAME_NOFOLLOW_ANY)) == 0 else {throw Self.failed}
            published = true
        }
        return (snapshot.file == nil ? "Dosya oluşturuldu: " : "Dosya düzenlendi: ") + path
    }
}
