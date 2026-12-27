import Foundation
import Darwin

/// Files available to a local preview. Every read reopens the selected project
/// and walks individual components, even if the item came from a previous list.
enum PreviewFiles {
    private static let types = [
        "html":"text/html", "htm":"text/html", "py":"text/x-python",
        "css":"text/css", "js":"text/javascript", "mjs":"text/javascript",
        "png":"image/png", "jpg":"image/jpeg", "jpeg":"image/jpeg",
        "gif":"image/gif", "webp":"image/webp"
    ]
    private static let unavailable = Problem("Dosya önizlemeye uygun değil veya artık erişilemiyor.")

    static func mimeType(for path:String) -> String? {
        types[(path as NSString).pathExtension.lowercased()]
    }

    static func isEntry(_ path:String) -> Bool {
        let mime = mimeType(for:path)
        return mime == "text/html" || mime == "text/x-python"
    }

    private static func openProject(_ root:URL) throws -> (Int32, ProjectTools.Scan) {
        guard root.isFileURL, root.standardizedFileURL.path != NSHomeDirectory() else {throw unavailable}
        let fd = try ProjectTools.openRoot(root)
        var info = stat()
        guard fstat(fd, &info) == 0 else {close(fd); throw unavailable}
        return (fd, ProjectTools.Scan(device:info.st_dev))
    }

    static func read(root:URL, path:String) throws -> Data {
        try Task.checkCancellation()
        let parts = try ProjectTools.components(path)
        guard !parts.isEmpty, parts.joined(separator:"/") == path,
              let mime = mimeType(for:path) else {throw unavailable}
        let (base, scan) = try openProject(root)
        var fd = base
        defer {close(fd)}
        for (i, name) in parts.enumerated() {
            let (child, folder) = try scan.openChild(fd, name)
            close(fd)
            fd = child
            guard folder == (i < parts.count - 1) else {throw unavailable}
        }
        return try checkedRead(fd, mime:mime, scan:scan)
    }

    private static func checkedRead(_ fd:Int32, mime:String, scan:ProjectTools.Scan) throws -> Data {
        var before = stat(), after = stat()
        guard fstat(fd,&before) == 0, before.st_size >= 0 else {throw unavailable}
        let data:Data
        if mime.hasPrefix("image/") {
            guard (1...4*1024*1024).contains(before.st_size) else {throw unavailable}
            let file = FileHandle(fileDescriptor:fd, closeOnDealloc:false)
            data = try file.read(upToCount:Int(before.st_size)) ?? Data()
            guard matchesImage(data, mime:mime) else {throw unavailable}
        } else {
            data = try scan.read(fd)
        }
        guard fstat(fd,&after) == 0, after.st_nlink == 1, before.st_size == data.count,
              after.st_size == before.st_size, after.st_mtimespec.tv_sec == before.st_mtimespec.tv_sec,
              after.st_mtimespec.tv_nsec == before.st_mtimespec.tv_nsec else {throw unavailable}
        return data
    }

    private static func matchesImage(_ data:Data, mime:String) -> Bool {
        switch mime {
        case "image/png": return data.starts(with:[137,80,78,71,13,10,26,10])
        case "image/jpeg": return data.starts(with:[255,216,255])
        case "image/gif": return data.starts(with:"GIF87a".utf8) || data.starts(with:"GIF89a".utf8)
        case "image/webp": return data.starts(with:"RIFF".utf8) && data.dropFirst(8).starts(with:"WEBP".utf8)
        default: return false
        }
    }

    private static func rank(_ path:String) -> Int {
        let name = path.lowercased()
        if name == "index.html" {return 0}
        if name == "index.htm" {return 1}
        if name.hasSuffix(".py") {return 4}
        return name.contains("/") ? 3 : 2
    }

    static func list(root:URL) throws -> [String] {
        try Task.checkCancellation()
        let (base, scan) = try openProject(root)
        defer {close(base)}
        scan.entriesLeft = 5000
        scan.bytesLeft = 8 * 1024 * 1024
        var entries = [String]()

        func walk(_ dir:Int32, prefix:String, depth:Int) throws {
            let handle = dup(dir)
            guard handle >= 0 else {throw unavailable}
            guard let stream = fdopendir(handle) else {close(handle); throw unavailable}
            defer {closedir(stream)}
            var candidates = [String]()
            var folders = [String]()
            while scan.entriesLeft > 0, !scan.expired, let item = readdir(stream) {
                let length = Int(item.pointee.d_namlen)
                let raw = withUnsafeBytes(of:&item.pointee.d_name) {
                    String(bytes:$0.prefix(length),encoding:.utf8)
                }
                guard let name=raw, name != ".", name != ".." else {continue}
                scan.entriesLeft -= 1
                guard (try? ProjectTools.components(prefix + name)) != nil else {continue}
                var info = stat()
                guard fstatat(dir, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else {continue}
                if info.st_mode & S_IFMT == S_IFDIR {
                    if depth < 8 {folders.append(name)}
                } else if info.st_mode & S_IFMT == S_IFREG && isEntry(name) {
                    candidates.append(name)
                }
            }
            // Give the root page precedence over nested examples, even in large projects.
            for name in candidates.sorted(by: {rank($0) < rank($1)}) {
                guard !scan.stopped, !scan.expired, entries.count < 120 else {return}
                guard let (fd, folder) = try? scan.openChild(dir, name) else {continue}
                defer {close(fd)}
                guard !folder, let mime=mimeType(for:name),
                      (try? checkedRead(fd, mime:mime, scan:scan)) != nil else {continue}
                entries.append(prefix + name)
            }
            for name in folders.sorted() {
                guard !scan.stopped, !scan.expired, entries.count < 120, scan.entriesLeft > 0 else {return}
                guard let (fd, folder) = try? scan.openChild(dir, name) else {continue}
                defer {close(fd)}
                if folder {try? walk(fd, prefix:prefix + name + "/", depth:depth+1)}
            }
        }
        try walk(base, prefix:"", depth:0)
        try Task.checkCancellation()
        return entries.sorted {
            let left=rank($0), right=rank($1)
            return left == right ? $0.localizedStandardCompare($1) == .orderedAscending : left < right
        }
    }
}
