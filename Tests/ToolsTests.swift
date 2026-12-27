import Foundation
import Darwin

// Compile this test separately with Sources/ProjectTools.swift.
@main struct ToolsTests {
    static func main() throws {
        let fm = FileManager.default
        let area = fm.temporaryDirectory.appendingPathComponent("yorunge-test-" + UUID().uuidString)
        let root = area.appendingPathComponent("example")
        for dir in ["src", "node_modules", ".git", "nested", "uzun"] {
            try fm.createDirectory(at: root.appendingPathComponent(dir), withIntermediateDirectories: true)
        }
        defer { try? fm.removeItem(at: area) }
        func put(_ path: String, _ text: String) throws {
            try Data(text.utf8).write(to: root.appendingPathComponent(path))
        }
        func call(_ name: String, _ parameters: [String: Any] = [:]) throws -> String {
            let json = String(decoding: try JSONSerialization.data(withJSONObject: parameters), as: UTF8.self)
            return try ProjectTools.run(name: name, arguments: json, root: root)
        }
        func test(_ condition: Bool, _ message: String) {
            if !condition { fatalError(message) }
        }
        test(JSONSerialization.isValidJSONObject(ProjectTools.schemas), "invalid tool schemas")
        try put("README.md", "Bir proje.\r\n\r\nÜçüncü satır.\n")
        try put("src/iş.swift", "let value = 43\nprint(value)\n")
        try put("nested/boş.md", "")
        try put("uzun/deneme.txt", String(repeating: "x", count: 1500) + "\n" + String(repeating: "a\n", count: 110))
        let blocked = [".git/config", "node_modules/file.js", ".env", "credentials.json", "id_ed25519",
                       "secret.txt", "local.env.test", "abc.key", "private.pem", "token.json", "../outside.txt"]
        for name in blocked { try put(name, "forbidden") }
        try put("hidden-in-code.txt", "-----BEGIN PRIVATE KEY-----\nforbidden")
        try put("big.txt", String(repeating:"x", count:262145))
        try Data([0xFF, 0xFF]).write(to: root.appendingPathComponent("encoding"))
        try Data([65, 0, 66]).write(to: root.appendingPathComponent("binary"))
        try fm.createSymbolicLink(at: root.appendingPathComponent("link.txt"),
                                  withDestinationURL: area.appendingPathComponent("outside.txt"))
        try fm.createSymbolicLink(at: root.appendingPathComponent("escape"), withDestinationURL: area)
        try fm.linkItem(at: area.appendingPathComponent("outside.txt"), to: root.appendingPathComponent("hardlink"))
        test(mkfifo(root.appendingPathComponent("pipe").path, 0o600) == 0, "mkfifo")
        let listing = try call("list_files")
        test(Set(listing.split(separator: "\n")) == ["src/", "nested/", "uzun/", "README.md"], listing)
        test(try call("list_files", ["path": "./src"]) == "src/iş.swift", "directory")
        test(try call("read_file", ["path": "README.md", "start_line": 2]) == "2: \n3: Üçüncü satır.", "CRLF")
        test(try call("read_file", ["path": "nested/boş.md"]).contains("satır yok"), "empty")
        let long = try call("read_file", ["path": "uzun/deneme.txt"])
        test(long.utf8.count <= 6144 && !long.contains("101: ") && long.contains("sınırlandı"), "limits")
        let found = try call("search_text", ["query": "VALUE"])
        test(found.contains("src/iş.swift:1:") && found.contains("src/iş.swift:2:"), "recursive search: " + found)
        test(try !call("search_text", ["query": "forbidden"]).contains("forbidden"), "search path")
        for path in blocked + ["/README.md", "..", "./src/../README.md", "hidden-in-code.txt", "encoding", "binary",
                               "link.txt", "escape/outside.txt", "hardlink", "big.txt", "pipe", "README.md\0xx"] {
            test((try? call("read_file", ["path": path])) == nil, "Unexpected read of " + path)
        }
        test((try? call("shell", ["command": "pwd"])) == nil, "unknown tool")
        test((try? call("list_files", ["path": "escape"])) == nil, "link traversal")
        test((try? call("search_text", ["query": ""])) == nil, "empty query")
        print("ProjectTools tests passed.")
    }
}
