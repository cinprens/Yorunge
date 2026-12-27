import Foundation
import Darwin

/// Private, disposable BGE-M3 index. Only raw digests and normalized Float32
/// vectors go on disk. The caller serializes all access on a background actor.
struct VectorCache: Sendable {
    private static let filename = "bge-m3-v0.1.bin"
    private static let dimensions = 1024
    private static let limit = 5000
    private static let recordSize = 32 + dimensions * MemoryLayout<Float>.size
    private static let magic: [UInt8] = [0x42, 0x47, 0x33, 0x01]
    private static let hex = Array("0123456789abcdef".utf8)
    private let directory: URL

    init(directory: URL) { self.directory = directory }

    static var desktop: VectorCache {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return VectorCache(directory: support.appendingPathComponent("Yörünge/Profil", isDirectory: true))
    }

    private enum Failure: LocalizedError {
        case invalid, inaccessible
        var errorDescription: String? {
            switch self {
            case .invalid: return "Yerel arama dizini doğrulanamadı."
            case .inaccessible: return "Yerel arama dizinine erişilemiyor."
            }
        }
    }

    private static func validate(_ vector: [Float]) throws {
        guard vector.count == dimensions else { throw Failure.invalid }
        let squared = vector.reduce(0.0) { $0 + Double($1) * Double($1) }
        guard squared.isFinite, abs(squared - 1) < 0.0001 else { throw Failure.invalid }
    }

    private static func nibble(_ byte: UInt8) throws -> UInt8 {
        switch byte {
        case 48...57: return byte - 48
        case 97...102: return byte - 87
        default: throw Failure.invalid
        }
    }

    // Eight-byte header (format tag, UInt32 count) followed by fixed-size
    // records. All macOS targets use little-endian IEEE 754 Float32.
    private static func encode(_ vectors: [String: [Float]]) throws -> Data {
        guard vectors.count <= limit else { throw Failure.invalid }
        var result = Data(capacity: 8 + recordSize * vectors.count)
        result.append(contentsOf: magic)
        withUnsafeBytes(of: UInt32(vectors.count).littleEndian) { result.append(contentsOf: $0) }
        for (key, vector) in vectors {
            try validate(vector)
            guard key.utf8.count == 64 else { throw Failure.invalid }
            let bytes = Array(key.utf8)
            for index in stride(from: 0, to: 64, by: 2) {
                result.append(try nibble(bytes[index]) << 4 | nibble(bytes[index + 1]))
            }
            vector.withUnsafeBytes { result.append(contentsOf: $0) }
        }
        return result
    }

    private static func decode(_ data: Data) throws -> [String: [Float]] {
        guard data.count >= 8, data.starts(with: magic) else { throw Failure.invalid }
        let n = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) }
        let count = Int(UInt32(littleEndian: n))
        guard (1...limit).contains(count), data.count == 8 + recordSize * count else { throw Failure.invalid }
        var result = Dictionary<String, [Float]>(minimumCapacity: count)
        for offset in stride(from: 8, to: data.count, by: recordSize) {
            var key = [UInt8]()
            key.reserveCapacity(64)
            for byte in data[offset..<(offset + 32)] {
                key.append(hex[Int(byte >> 4)])
                key.append(hex[Int(byte & 15)])
            }
            var vector = [Float](repeating: 0, count: dimensions)
            _ = vector.withUnsafeMutableBytes {
                data.copyBytes(to: $0, from: (offset + 32)..<(offset + recordSize))
            }
            try validate(vector)
            let digest = String(decoding: key, as: UTF8.self)
            guard result.updateValue(vector, forKey: digest) == nil else { throw Failure.invalid }
        }
        return result
    }

    private func openDirectory(create: Bool) throws -> Int32? {
        let parent = directory.deletingLastPathComponent()
        let name = directory.lastPathComponent
        guard directory.isFileURL, !["", "/", ".", ".."].contains(name) else { throw Failure.inaccessible }
        if create {
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        }
        // Neither Yörünge nor Profil may redirect the index to another folder.
        let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
        let base = open(parent.path, flags)
        guard base >= 0 else {
            if !create && errno == ENOENT { return nil }
            throw Failure.inaccessible
        }
        defer { close(base) }
        if create && mkdirat(base, name, 0o700) != 0 && errno != EEXIST { throw Failure.inaccessible }
        let fd = openat(base, name, flags)
        guard fd >= 0 else {
            if !create && errno == ENOENT { return nil }
            throw Failure.inaccessible
        }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == geteuid(),
              info.st_mode & 0o777 == 0o700 || fchmod(fd, 0o700) == 0 else {
            close(fd)
            throw Failure.inaccessible
        }
        return fd
    }

    private func checkedSize(_ fd: Int32) throws -> Int {
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_uid == geteuid(), info.st_nlink == 1,
              info.st_mode & 0o777 == 0o600 || fchmod(fd, 0o600) == 0 else { throw Failure.inaccessible }
        guard info.st_size >= 0, info.st_size <= 8 + Self.recordSize * Self.limit else { throw Failure.invalid }
        return Int(info.st_size)
    }

    func load() throws -> [String: [Float]] {
        guard let dir = try openDirectory(create: false) else { return [:] }
        defer { close(dir) }
        let fd = openat(dir, Self.filename, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else {
            if errno == ENOENT { return [:] }
            throw Failure.inaccessible
        }
        defer { close(fd) }
        let size = try checkedSize(fd)
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        guard let data = try handle.read(upToCount: size + 1), data.count == size else { throw Failure.invalid }
        return try Self.decode(data)
    }

    func save(_ vectors: [String: [Float]]) throws {
        guard !vectors.isEmpty else { return try clear() }
        let data = try Self.encode(vectors)
        guard let dir = try openDirectory(create: true) else { throw Failure.inaccessible }
        defer { close(dir) }
        // Establish file protection and permissions before writing any content.
        // Use a single directory-relative rename, never following a target link.
        let tmp = "." + UUID().uuidString + ".tmp"
        try Data().write(to: directory.appendingPathComponent(tmp), options: [.withoutOverwriting, .completeFileProtection])
        defer { unlinkat(dir, tmp, 0) }
        let fd = openat(dir, tmp, O_WRONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw Failure.inaccessible }
        defer { close(fd) }
        guard try checkedSize(fd) == 0 else { throw Failure.inaccessible }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        try handle.write(contentsOf: data)
        guard renameat(dir, tmp, dir, Self.filename) == 0 else { throw Failure.inaccessible }
    }

    func clear() throws {
        guard let dir = try openDirectory(create: false) else { return }
        defer { close(dir) }
        // unlinkat removes only the cache entry, even if it was replaced by a link.
        guard unlinkat(dir, Self.filename, 0) == 0 || errno == ENOENT else { throw Failure.inaccessible }
    }
}
