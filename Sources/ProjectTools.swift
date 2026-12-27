import Foundation
import Darwin

/// Read-only tools for the local model. Paths are relative to the folder selected in the app.
enum ProjectTools {
    static var schemas: [[String: Any]] {
        func tool(_ name: String, _ description: String, _ fields: [String: Any],
                  _ required: [String]) -> [String: Any] {
            let parameters: [String: Any] = [
                "type": "object", "properties": fields, "required": required, "additionalProperties": false
            ]
            return ["type": "function", "function": [
                "name": name, "description": description, "parameters": parameters
            ] as [String: Any]]
        }
        let directory = ["type": "string", "description": "Relative directory path, default ."]
        return [
            tool("list_files", "List visible subdirectories and small UTF-8 files, one level only.",
                 ["path": directory], []),
            tool("read_file", "Read numbered lines from a UTF-8 file, at most 100 lines per call.",
                 ["path": ["type": "string", "description": "Relative file path"],
                  "start_line": ["type": "integer", "minimum": 1, "description": "First line, default 1"] as [String: Any]],
                 ["path"]),
            tool("search_text", "Find a literal phrase recursively, ignoring case. Returns path:line: text.",
                 ["query": ["type": "string", "description": "Plain text, not a regex"], "path": directory],
                 ["query"])
        ]
    }

    private struct Arguments: Decodable {
        let path: String?
        let query: String?
        let start_line: Int?
    }
    private enum Problem: LocalizedError {
        case arguments, path, file, folder
        var errorDescription: String? {
            switch self {
            case .arguments: return "Araç adı veya parametreleri geçersiz."
            case .path: return "Yalnızca seçilen proje içindeki görünür, izin verilen yolları kullanın."
            case .file: return "Dosyaya erişilemedi. Yalnızca 256 KiB’a kadar UTF-8 metin dosyaları okunabilir."
            case .folder: return "Proje klasörüne erişilemedi."
            }
        }
    }

    static func run(name: String, arguments: String, root: URL) throws -> String {
        guard arguments.utf8.count <= 8192,
              let args = try? JSONDecoder().decode(Arguments.self, from: Data(arguments.utf8)) else {
            throw Problem.arguments
        }
        let parts = try components(args.path ?? ".")
        let task: Action
        switch name {
        case "list_files": task = .list
        case "search_text":
            guard let query = args.query, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  query.utf8.count <= 256, !query.contains("\n") else { throw Problem.arguments }
            task = .search(query.lowercased())
        case "read_file":
            let start = args.start_line ?? 1
            guard !parts.isEmpty, (1...262145).contains(start) else { throw Problem.arguments }
            task = .read(start)
        default: throw Problem.arguments
        }

        var fd = try openRoot(root)
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0 else { throw Problem.folder }
        let scan = Scan(device: info.st_dev)
        for (i, part) in parts.enumerated() {
            let (child, isDirectory) = try scan.openChild(fd, part)
            close(fd)
            fd = child
            if !isDirectory {
                guard i == parts.count - 1, case .read(let first) = task else { throw Problem.path }
                let data = try scan.read(fd)
                scan.lines(data, path: "", first: first, query: nil)
                return scan.output(empty: "Bu aralıkta satır yok.")
            }
        }
        if case .read = task { throw Problem.file }
        let folder = parts.isEmpty ? "" : parts.joined(separator: "/") + "/"
        try scan.walk(fd, path: folder, action: task, depth: 0)
        return scan.output(empty: "Görüntülenebilecek sonuç yok.")
    }

    static func openRoot(_ root: URL) throws -> Int32 {
        guard root.isFileURL, root.host == nil || root.host == "" || root.host == "localhost" else {
            throw Problem.folder
        }
        // macOS exposes /var and /tmp as links. Keep the rest of the root path link-free too.
        let path = root.standardizedFileURL.path
        let base = path.hasPrefix("/var/") || path.hasPrefix("/tmp/") ? "/private" + path : path
        guard base.hasPrefix("/"), base != "/", !base.utf8.contains(0) else { throw Problem.folder }
        let fd = open(base, O_DIRECTORY | O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY)
        guard fd >= 0 else { throw Problem.folder }
        var info = stat()
        guard fstat(fd,&info)==0, info.st_flags & UInt32(SF_DATALESS)==0 else {
            close(fd)
            throw Problem.folder
        }
        return fd
    }

    fileprivate enum Action { case list, search(String), read(Int) }
    static func components(_ path: String) throws -> [String] {
        guard path.utf8.count <= 1024, !path.hasPrefix("/") else { throw Problem.path }
        let parts = path.split(separator: "/").filter { $0 != "." }.map(String.init)
        guard parts.count <= 32, parts.allSatisfy(allowed) else { throw Problem.path }
        return parts
    }

    private static let ignored: Set<String> = [
        "node_modules", "vendor", "build", "dist", "target", "deriveddata", "coverage", "out",
        "venv", "__pycache__", "pods", "carthage", "bower_components", "private", "keys",
        "env", "keystore", "auth", "auth.json", "kubeconfig", "netrc", "npmrc", "passwd", "shadow"
    ]
    private static let sensitiveExtensions: Set<String> = [
        "pem", "p12", "pkcs12", "pfx", "key", "p8", "der", "jks", "cer", "crt", "asc", "gpg",
        "kdbx", "keychain", "mobileprovision", "env", "ovpn", "sqlite", "db", "log", "tfstate", "tfvars"
    ]
    private static func allowed(_ name: String) -> Bool {
        let n = name.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX")).lowercased()
        guard !n.isEmpty, !n.hasPrefix("."), !n.hasPrefix("~"), !ignored.contains(n),
              n.rangeOfCharacter(from: .controlCharacters) == nil, !n.contains(":"),
              !n.contains("/"), !n.contains("\\") else { return false }
        if n.split(separator: ".").dropFirst().contains(where: { sensitiveExtensions.contains(String($0)) }) { return false }
        let compact = n.filter { $0.isLetter || $0.isNumber }
        return !["credential", "secret", "password", "privatekey", "apikey", "accesstoken", "refreshtoken",
                 "serviceaccount", "idrsa", "iddsa", "idecdsa", "ided25519"].contains(where: compact.contains)
            && !["token", "tokens", "env", "cookies"].contains(String(n.split(separator: ".").first ?? ""))
    }

    static func validateText(_ data: Data) throws {
        guard data.count <= 262144, !data.contains(0), let text = String(data: data, encoding: .utf8) else { throw Problem.file }
        let probe = text.lowercased()
        guard !["private key-----", "evren_llm_", "github_pat_", "sk-proj-", "aws_secret_access_key",
                "authorization: bearer ", "api_key=", "api_key =", "password=", "password ="].contains(where: probe.contains)
        else { throw Problem.path }
    }

    final class Scan {
        let device: dev_t
        let deadline = ProcessInfo.processInfo.systemUptime + 1.5
        var bytesLeft = 4 * 1024 * 1024
        var entriesLeft = 1200
        var outputBytes = 6000
        var rows: [String] = []
        var stopped = false
        var incomplete = false

        init(device: dev_t) { self.device = device }

        // Each child name is one component. Checks apply to the opened descriptor, so changing
        // a path to a symlink between enumeration and opening cannot redirect a read.
        func openChild(_ dir: Int32, _ name: String) throws -> (Int32, Bool) {
            var info = stat()
            // Opening a File Provider placeholder can fetch it. Skip it before
            // openat, and recheck the descriptor in case the path changed.
            guard fstatat(dir, name, &info, AT_SYMLINK_NOFOLLOW) == 0, info.st_dev == device,
                  info.st_flags & UInt32(SF_DATALESS) == 0 else { throw Problem.path }
            let kind = info.st_mode & S_IFMT
            guard kind == S_IFDIR || kind == S_IFREG else { throw Problem.path }
            let fd = openat(dir, name, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
            guard fd >= 0 else { throw Problem.path }
            guard fstat(fd, &info) == 0, info.st_dev == device, info.st_mode & S_IFMT == kind,
                  info.st_flags & UInt32(UF_HIDDEN | SF_DATALESS) == 0, kind == S_IFDIR || info.st_nlink == 1 else {
                close(fd)
                throw Problem.path
            }
            return (fd, kind == S_IFDIR)
        }

        func read(_ fd: Int32) throws -> Data {
            var info = stat()
            guard fstat(fd, &info) == 0, info.st_flags & UInt32(SF_DATALESS) == 0,
                  info.st_size >= 0, info.st_size <= 262144 else { throw Problem.file }
            let size = Int(info.st_size)
            guard size <= bytesLeft else { stopped = true; throw Problem.file }
            bytesLeft -= size
            let data = try FileHandle(fileDescriptor: fd, closeOnDealloc: false).read(upToCount: size) ?? Data()
            try ProjectTools.validateText(data)
            return data
        }

        /// A borrowed descriptor is valid only during the callback. Both the
        /// project tools and safe terminal use the same name and link filters.
        func forEachChild(_ fd:Int32, _ visit:(String, Int32, Bool) -> Void) throws {
            let handle = dup(fd)
            guard handle >= 0 else { throw Problem.folder }
            guard let stream = fdopendir(handle) else { close(handle); throw Problem.folder }
            defer { closedir(stream) }
            while !stopped, let item = readdir(stream) {
                if entriesLeft == 0 || expired { stopped = true; break }
                entriesLeft -= 1
                let length = Int(item.pointee.d_namlen)
                let name = withUnsafeBytes(of: &item.pointee.d_name) { String(bytes: $0.prefix(length), encoding: .utf8) }
                guard let name, allowed(name), let (child, directory) = try? openChild(fd, name) else { continue }
                defer { close(child) }
                visit(name,child,directory)
            }
        }

        fileprivate func walk(_ fd: Int32, path: String, action: Action, depth: Int) throws {
            guard depth <= 8 else { incomplete = true; return }
            try forEachChild(fd) { name,child,directory in
                let relative = path + name
                if directory {
                    if case .list = action { append(relative + "/", limit: 80) }
                    else { try? walk(child, path: relative + "/", action: action, depth: depth + 1) }
                } else if let data = try? read(child) {
                    if case .search(let query) = action { lines(data, path: relative, first: 1, query: query) }
                    else { append(relative, limit: 80) }
                }
            }
        }

        var expired: Bool { Task.isCancelled || ProcessInfo.processInfo.systemUptime >= deadline }

        func lines(_ data: Data, path: String, first: Int, query: String?) {
            var start = data.startIndex
            var number = 1
            while start < data.endIndex, !stopped {
                if expired { stopped = true; break }
                let end = data[start...].firstIndex(of: 10) ?? data.endIndex
                if number >= first {
                    let raw = data[start..<end]
                    let line = String(decoding: raw.last == 13 ? raw.dropLast() : raw, as: UTF8.self)
                    if let query {
                        if line.lowercased().contains(query) {
                            append("\(path):\(number): \(line)", limit: 24)
                        }
                    } else { append("\(number): \(line)", limit: 100) }
                }
                number += 1
                start = end + 1
            }
        }

        func append(_ value: String, limit: Int) {
            guard rows.count < limit, outputBytes > 8 else { stopped = true; return }
            let size = min(900, outputBytes - 6)
            var row = value
            if value.utf8.count > size {
                row = String(decoding: value.utf8.prefix(size), as: UTF8.self) + "…"
                incomplete = true
            }
            outputBytes -= row.utf8.count + 1
            rows.append(row)
        }
        func output(empty: String) -> String {
            if stopped || incomplete { rows.append("… Sonuçlar sınırlandı.") }
            return rows.isEmpty ? empty : rows.joined(separator: "\n")
        }
    }
}
