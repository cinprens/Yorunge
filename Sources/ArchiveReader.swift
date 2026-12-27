import Foundation
import Darwin

/// The source descriptor is passed as stdin. The ZIP path and chat data never
/// enter arguments or logs. Only commit the caller's transaction after read returns.
enum ArchiveReader {
    enum Failure: LocalizedError {
        case localFile, invalid
        var errorDescription: String? {
            switch self {
            case .localFile: return "Yerel bir diskteki ZIP dosyasını seç. Ağ yolları ve bağlantılar desteklenmiyor."
            case .invalid: return "Sohbet arşivi okunamadı veya doğrulanamadı."
            }
        }
    }

    private static func openZip(_ url: URL) throws -> FileHandle {
        guard url.isFileURL, url.host?.isEmpty != false || url.host == "localhost",
              url.user == nil, url.password == nil, url.port == nil, url.query == nil, url.fragment == nil,
              url.pathExtension.lowercased() == "zip", url.path.hasPrefix("/"),
              !url.path.utf8.contains(0) else { throw Failure.localFile }
        let path = url.path
        // /tmp and /var are system aliases on macOS. Never follow caller-supplied links.
        let diskPath = path.hasPrefix("/tmp/") || path.hasPrefix("/var/") ? "/private" + path : path
        let fd = open(diskPath, O_RDONLY | O_NONBLOCK | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard fd >= 0 else { throw Failure.localFile }
        var info = stat(), volume = statfs()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size > 0,
              fstatfs(fd, &volume) == 0, volume.f_flags & UInt32(MNT_LOCAL) != 0 else {
            close(fd)
            throw Failure.localFile
        }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    static func read(zip: URL, script: URL, consume: (ArchiveInput) throws -> Void) throws {
        try Task.checkCancellation()
        let source = try openZip(zip)
        defer { try? source.close() }
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = ["-I", "-B", script.path, "--yorunge-private-v1"]
        process.standardInput = source
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { throw Failure.invalid }
        let input = pipe.fileHandleForReading
        defer {
            try? input.close()
            if process.isRunning { process.terminate() }
            process.waitUntilExit()
        }

        var fd = pollfd(fd: input.fileDescriptor, events: Int16(POLLIN), revents: 0)
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        let capacity = buffer.count
        var line = Data(), complete = false
        let decoder = JSONDecoder()
        while true {
            try Task.checkCancellation()
            let ready = poll(&fd, 1, 100)
            if ready == 0 || (ready < 0 && errno == EINTR) { continue }
            guard ready > 0, fd.revents & Int16(POLLIN | POLLHUP) != 0 else { throw Failure.invalid }
            let bytes = Darwin.read(fd.fd, &buffer, capacity)
            if bytes < 0 && errno == EINTR { continue }
            guard bytes >= 0 else { throw Failure.invalid }
            if bytes == 0 { break }
            var block = buffer[..<bytes]
            while !block.isEmpty {
                guard !complete else { throw Failure.invalid }
                let end = block.firstIndex(of: 10) ?? block.endIndex
                line.append(contentsOf: block[..<end])
                guard line.count <= 64 * 1024 * 1024 else { throw Failure.invalid }
                if end == block.endIndex { break }
                try Task.checkCancellation()
                if line.elementsEqual("{}".utf8) {
                    complete = true
                } else {
                    guard let chat = try? decoder.decode(ArchiveInput.self, from: line) else { throw Failure.invalid }
                    try consume(chat)
                }
                line.removeAll(keepingCapacity: false)
                block = block[(end + 1)...]
            }
        }
        process.waitUntilExit()
        try Task.checkCancellation()
        guard complete, line.isEmpty, process.terminationReason == .exit,
              process.terminationStatus == 0 else { throw Failure.invalid }
    }
}
