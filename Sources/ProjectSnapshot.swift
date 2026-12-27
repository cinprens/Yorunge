import Foundation
import Darwin

/// A temporary text-only project view for the CLI. All reads use the same
/// descriptor checks and text policy as the native read-only tools. The caller
/// supplies a fresh private destination and discards it even after an error.
enum ProjectSnapshot {
    private static let failed = Problem("Projenin geçici okuma kopyası hazırlanamadı.")
    private static let fileLimit = 1_500
    private static let byteLimit = 24 * 1_024 * 1_024

    private struct Identity: Equatable {
        let device: dev_t
        let inode: ino_t
        init(_ fd: Int32) throws {
            var info = stat()
            guard fstat(fd, &info) == 0 else {throw failed}
            device = info.st_dev
            inode = info.st_ino
        }
    }

    static func entries(_ fd: Int32, visit: (String) throws -> Bool) throws {
        let handle = dup(fd)
        guard handle >= 0 else {throw failed}
        guard let stream = fdopendir(handle) else {close(handle); throw failed}
        defer {closedir(stream)}
        while true {
            errno = 0
            guard let item = readdir(stream) else {
                if errno != 0 {throw failed}
                break
            }
            let size = Int(item.pointee.d_namlen)
            let name = withUnsafeBytes(of:&item.pointee.d_name) {
                String(bytes:$0.prefix(size), encoding:.utf8)
            }
            guard let name else {throw failed}
            if name == "." || name == ".." {continue}
            if try !visit(name) {break}
        }
    }

    static func copy(root:URL, into destination:URL) throws -> (count:Int, limited:Bool) {
        let source = try ProjectTools.openRoot(root)
        defer {close(source)}
        let target = try ProjectTools.openRoot(destination)
        defer {close(target)}
        let origin = try Identity(source)
        let output = try Identity(target)
        var info = stat()
        guard origin != output, fstat(target, &info) == 0, info.st_uid == geteuid() else {throw failed}
        try entries(target) {_ in throw failed}

        // The selected project may itself contain the temporary staging area.
        // Compare directory identities so aliases and volume spelling don't matter.
        var excluded = [output]
        if destination.deletingLastPathComponent().lastPathComponent.hasPrefix("yorunge-agent-") {
            let parent = openat(target, "..", O_DIRECTORY | O_NOFOLLOW | O_RDONLY | O_CLOEXEC)
            guard parent >= 0 else {throw failed}
            defer {close(parent)}
            excluded.append(try Identity(parent))
        }
        let scan = ProjectTools.Scan(device:origin.device)
        scan.bytesLeft = byteLimit
        scan.entriesLeft = 15_000
        let deadline = ProcessInfo.processInfo.systemUptime + 4
        var count = 0

        func walk(_ dir:Int32, _ out:Int32, _ prefix:String, _ depth:Int) throws {
            try entries(dir) {name in
                try Task.checkCancellation()
                if scan.stopped || scan.entriesLeft == 0 || ProcessInfo.processInfo.systemUptime >= deadline {
                    scan.stopped = true
                    return false
                }
                scan.entriesLeft -= 1
                let relative = prefix + name
                guard (try? ProjectTools.components(relative)) != nil,
                      let (child, directory) = try? scan.openChild(dir, name) else {return true}
                defer {close(child)}
                if directory {
                    guard !excluded.contains(try Identity(child)) else {return true}
                    guard depth < 8 else {scan.incomplete = true; return true}
                    guard mkdirat(out, name, 0o700) == 0 else {throw failed}
                    let folder = openat(out, name, O_DIRECTORY | O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
                    guard folder >= 0 else {throw failed}
                    defer {close(folder)}
                    guard try Identity(folder).device == output.device else {throw failed}
                    try walk(child, folder, relative + "/", depth+1)
                } else {
                    guard let data = try? scan.read(child) else {return !scan.stopped}
                    guard count < fileLimit else {scan.stopped = true; return false}
                    var sourceInfo = stat()
                    guard fstat(child, &sourceInfo) == 0, sourceInfo.st_size == data.count,
                          sourceInfo.st_nlink == 1 else {scan.incomplete = true; return true}
                    // Never overwrite existing files or preserve links, metadata or execute bits.
                    let fd = openat(out, name, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o400)
                    guard fd >= 0 else {throw failed}
                    let file = FileHandle(fileDescriptor:fd, closeOnDealloc:true)
                    try file.write(contentsOf:data)
                    try file.close()
                    count += 1
                }
                return !scan.stopped
            }
        }
        try walk(source, target, "", 0)
        return (count, scan.stopped || scan.incomplete)
    }
}
