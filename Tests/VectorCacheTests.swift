import Foundation

@main struct VectorCacheTests {
    static func reject(_ action: () throws -> Void) {
        do { try action(); fatalError("Invalid cache accepted") }
        catch {}
    }

    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let folder = root.appendingPathComponent("Yörünge/Profil", isDirectory: true)
        let file = folder.appendingPathComponent("bge-m3-v0.1.bin")
        let cache = VectorCache(directory: folder)
        try cache.clear()
        let empty = try cache.load()
        precondition(empty.isEmpty && !fm.fileExists(atPath: root.path))

        let first = String(repeating: "0123456789abcdef", count: 4)
        let second = String(repeating: "f", count: 64)
        var axis = [Float](repeating: 0, count: 1024)
        axis[100] = -1
        let diagonal = [Float](repeating: 1.0 / 32.0, count: 1024)
        let valid = [first: axis, second: diagonal]
        try cache.save(valid)
        let loaded = try VectorCache(directory: folder).load()
        precondition(loaded == valid)
        let permissions = try [folder, file].map { try fm.attributesOfItem(atPath: $0.path)[.posixPermissions] as? Int }
        precondition(permissions == [0o700, 0o600])
        let attributes = try fm.attributesOfItem(atPath: file.path)
        if let protection = attributes[.protectionKey] as? String {
            precondition(protection == FileProtectionType.complete.rawValue)
        }
        let original = try Data(contentsOf: file)
        let stride = 32 + 1024 * 4
        precondition(original.count == 8 + 2 * stride)
        precondition(original.range(of: Data(first.utf8)) == nil && original.range(of: Data(second.utf8)) == nil)
        for badKey in ["", String(first.dropLast()), first + "a", first.uppercased(), String(repeating: "z", count: 64)] {
            reject { try cache.save([badKey: axis]) }
        }
        for badValue: Float in [0, 0.25, 2, .nan, .infinity, -.infinity] {
            var invalid = axis
            invalid[100] = badValue
            reject { try cache.save([first: invalid]) }
        }
        reject { try cache.save([first: Array(axis.dropLast())]) }
        reject { try cache.save([first: axis + [0]]) }
        let afterFailure = try Data(contentsOf: file)
        precondition(afterFailure == original)

        func corrupt(_ edit: (inout Data) -> Void) throws {
            var data = original
            edit(&data)
            try data.write(to: file)
            reject { _ = try cache.load() }
        }
        try corrupt { $0.removeAll() }
        try corrupt { $0[3] = 9 }
        try corrupt { $0[4] = 1 }
        try corrupt { $0.removeLast() }
        try corrupt { $0.append(0) }
        try corrupt { $0.replaceSubrange((8 + stride)..<(40 + stride), with: original[8..<40]) }
        try corrupt { $0.replaceSubrange(40..<(8 + stride), with: Data(repeating: 0, count: 4096)) }
        try corrupt { $0.replaceSubrange(40..<44, with: [0, 0, 192, 127]) } // NaN
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: 32_000_000)
        try handle.close()
        reject { _ = try cache.load() }

        var many = [String: [Float]]()
        for n in 0..<5000 {
            let suffix = String(n, radix: 16)
            many[String(repeating: "0", count: 64 - suffix.count) + suffix] = axis
        }
        try cache.save(many)
        let fullCount = try cache.load().count
        precondition(fullCount == 5000)
        many[second] = axis
        reject { try cache.save(many) }

        let profile = folder.appendingPathComponent("library.json")
        let untouched = Data("profile".utf8)
        try untouched.write(to: profile)
        try cache.save([:])
        precondition(!fm.fileExists(atPath: file.path))
        try fm.createSymbolicLink(at: file, withDestinationURL: profile)
        reject { _ = try cache.load() }
        try cache.save(valid)
        let redirect = root.appendingPathComponent("redirect", isDirectory: true)
        try fm.createSymbolicLink(at: redirect, withDestinationURL: folder)
        let redirected = VectorCache(directory: redirect)
        reject { _ = try redirected.load() }
        reject { try redirected.save(valid) }
        reject { try redirected.clear() }
        let alias = root.appendingPathComponent("alias", isDirectory: true)
        try fm.createSymbolicLink(at: alias, withDestinationURL: folder.deletingLastPathComponent())
        let redirectedParent = VectorCache(directory: alias.appendingPathComponent("Profil", isDirectory: true))
        reject { _ = try redirectedParent.load() }
        reject { try redirectedParent.save(valid) }
        reject { try redirectedParent.clear() }
        try cache.clear()
        try fm.createSymbolicLink(at: file, withDestinationURL: profile)
        try cache.clear()
        let final = try Data(contentsOf: profile)
        let names = try fm.contentsOfDirectory(atPath: folder.path)
        precondition(final == untouched && names == ["library.json"])
        print("OK private BGE-M3 binary cache, vector integrity, 5000 cap, safe replacement and removal")
    }
}
