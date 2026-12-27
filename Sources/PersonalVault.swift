import Foundation
import Darwin
import CryptoKit
import Security

enum PersonalArchiveError: LocalizedError {
    case location, key, locked, invalid, unavailable, read, busy, search, existing
    var errorDescription: String? {
        switch self {
        case .location: return "Kişisel arşiv için bu Mac’teki özel klasöre erişilemedi."
        case .key: return "Anahtar Zinciri’ndeki anahtara erişilemedi. Mac oturumunu ve anahtar erişim iznini kontrol et."
        case .locked: return "Arşiv kapalı. Aramak için önce hafızayı aç."
        case .invalid: return "Şifreli arşiv doğrulanamadı. Dosya ve anahtar değiştirilmedi."
        case .unavailable: return "Şifreli kayıt tamamlanamadı. Disk alanını ve klasör izinlerini kontrol et."
        case .read: return "Aktarım tamamlanamadı. Bu Mac’e bağlı bir diskte conversations.json içeren geçerli bir ZIP seç. Önceki arşiv korundu."
        case .busy: return "Başka bir aktarım sürüyor. Bitince yeniden dene."
        case .search: return "Arşiv sorgusu tamamlanamadı. Daha kısa bir arama dene."
        case .existing: return "Zaten bir kişisel arşiv var. Değiştirmek için önce Kişisel Hafıza Merkezi’nde aç."
        }
    }
}

/// Non-synchronizing login Keychain entry. Never generate a replacement key for existing data.
enum PersonalArchiveKey {
    static func load(create: Bool) throws -> SymmetricKey {
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "local.yorunge.desktop.personal-archive.v1",
            kSecAttrAccount as String: "archive-key",
            kSecAttrSynchronizable as String: false
        ]
        var query = item
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &value)
        if status == errSecSuccess, let bytes = value as? Data, bytes.count == 32 {
            return SymmetricKey(data: bytes)
        }
        guard create, status == errSecItemNotFound else { throw PersonalArchiveError.key }
        let key = SymmetricKey(size: .bits256)
        var insert = item
        insert[kSecAttrLabel as String] = "Yörünge · Kişisel Hafıza Merkezi"
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        insert[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        let result = SecItemAdd(insert as CFDictionary, nil)
        guard result == errSecSuccess || result == errSecDuplicateItem else { throw PersonalArchiveError.key }
        return try load(create: false)
    }
}

/// The only persistent bytes are a format marker and an authenticated AES-GCM box.
/// No file URLs are passed to SQLite. Temporary files contain ciphertext only.
struct PersonalVault: Sendable {
    let directory: URL
    static let name = "history.yvault"
    private static let header = Data("YORUNGE-HISTORY-1\n".utf8)
    private static let maximum = 1024 * 1024 * 1024
    static var desktop: Self {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return Self(directory: base.appendingPathComponent("Yörünge/KisiselHafiza", isDirectory: true))
    }

    private func openDirectory(create: Bool) throws -> Int32? {
        let url = directory
        guard url.isFileURL else { throw PersonalArchiveError.location }
        var cursor = url
        while cursor.path != "/" {
            var entry = stat()
            if lstat(cursor.appendingPathComponent(".git").path, &entry) == 0 {
                throw PersonalArchiveError.location
            }
            cursor.deleteLastPathComponent()
        }
        if create {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        }
        let fd = open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        if fd < 0 && errno == ENOENT && !create { return nil }
        guard fd >= 0 else { throw PersonalArchiveError.location }
        var info = stat(), mount = statfs()
        guard fstat(fd, &info) == 0, info.st_uid == geteuid(),
              fstatfs(fd, &mount) == 0, mount.f_flags & UInt32(MNT_LOCAL) != 0,
              info.st_mode & 0o777 == 0o700 || fchmod(fd, 0o700) == 0 else {
            close(fd)
            throw PersonalArchiveError.location
        }
        return fd
    }

    private func ciphertext(_ fd: Int32, _ name: String) throws -> Data? {
        let file = openat(fd, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        if file < 0 && errno == ENOENT { return nil }
        guard file >= 0 else { throw PersonalArchiveError.location }
        defer { close(file) }
        var info = stat()
        guard fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
              info.st_uid == geteuid(), info.st_mode & 0o077 == 0,
              info.st_size > Self.header.count + 28, info.st_size <= Self.maximum else {
            throw PersonalArchiveError.invalid
        }
        let stream = FileHandle(fileDescriptor: file, closeOnDealloc: false)
        guard let bytes = try stream.readToEnd(), bytes.count == info.st_size,
              bytes.starts(with: Self.header) else { throw PersonalArchiveError.invalid }
        return bytes
    }

    private static func decrypt(_ bytes: Data, key: SymmetricKey) throws -> Data {
        do {
            let box = try AES.GCM.SealedBox(combined: bytes.dropFirst(header.count))
            return try AES.GCM.open(box, using: key, authenticating: header)
        } catch { throw PersonalArchiveError.invalid }
    }

    func load(key: (Bool) throws -> SymmetricKey) throws -> Data? {
        guard let dir = try openDirectory(create: false) else { return nil }
        defer { close(dir) }
        guard let bytes = try ciphertext(dir, Self.name) else { return nil }
        return try Self.decrypt(bytes, key: key(false))
    }

    func publish(_ image: Data, replacing: Bool, key: (Bool) throws -> SymmetricKey) throws {
        guard image.count + Self.header.count + 28 <= Self.maximum,
              let dir = try openDirectory(create: true) else { throw PersonalArchiveError.unavailable }
        defer { close(dir) }
        guard flock(dir, LOCK_EX | LOCK_NB) == 0 else { throw PersonalArchiveError.busy }
        let previous = try ciphertext(dir, Self.name)
        guard previous == nil || replacing else { throw PersonalArchiveError.existing }
        let secret = try key(previous == nil)
        if let previous { _ = try Self.decrypt(previous, key: secret) }
        guard let sealed = try AES.GCM.seal(image, using: secret, authenticating: Self.header).combined else {
            throw PersonalArchiveError.unavailable
        }
        let tmp = ".\(UUID().uuidString).yvault"
        let dest = openat(dir, tmp, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard dest >= 0 else { throw PersonalArchiveError.unavailable }
        defer { close(dest); unlinkat(dir, tmp, 0) }
        let output = FileHandle(fileDescriptor: dest, closeOnDealloc: false)
        try output.write(contentsOf: Self.header)
        try output.write(contentsOf: sealed)
        try output.synchronize()
        guard let check = try ciphertext(dir, tmp), try Self.decrypt(check, key: secret) == image else {
            throw PersonalArchiveError.invalid
        }
        try Task.checkCancellation()
        guard renameat(dir, tmp, dir, Self.name) == 0 else { throw PersonalArchiveError.unavailable }
        _ = fsync(dir)
    }
}
