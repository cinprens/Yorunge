import Foundation
import Darwin

@main struct ProjectSnapshotTests {
    static func main() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer {try? fm.removeItem(at:base)}
        func folder(_ path:String) throws -> URL {
            let url = base.appendingPathComponent(path,isDirectory:true)
            try fm.createDirectory(at:url,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            return url
        }
        func write(_ file:URL, _ text:String) throws {try Data(text.utf8).write(to:file)}
        func mustFail(_ action:() throws -> Void) {
            do {try action(); fatalError("Unexpected snapshot success")} catch {}
        }
        let root = try folder("source")
        for dir in ["src", "node_modules", ".git", "build"] {_ = try folder("source/"+dir)}
        let target = try folder("source/yorunge-agent-fixture/view")
        let source = root.appendingPathComponent("src/örnek.swift")
        let sample = "print(\"Deneme\")\r\n"
        try write(source,sample)
        try write(root.appendingPathComponent("empty.txt"),"")
        try write(root.appendingPathComponent("README.md"),"Test\n")
        try write(root.appendingPathComponent("yorunge-agent-fixture/session.txt"),"skip entire stage")
        for file in [".env", ".git/config", "api-key.txt", "node_modules/code.js", "build/README.md", "cert.pem"] {
            try write(root.appendingPathComponent(file),"hidden")
        }
        try write(root.appendingPathComponent("unsafe.txt"),"Authorization: Bearer blocked")
        try write(root.appendingPathComponent("large.txt"),String(repeating:"a",count:262145))
        try Data([65,0,66]).write(to:root.appendingPathComponent("binary"))
        try Data([255]).write(to:root.appendingPathComponent("invalid"))
        let outside = base.appendingPathComponent("outside.txt")
        try write(outside,"local only")
        try fm.linkItem(at:outside,to:root.appendingPathComponent("hardlink"))
        try fm.createSymbolicLink(at:root.appendingPathComponent("link"),withDestinationURL:outside)
        try fm.createSymbolicLink(at:root.appendingPathComponent("escape"),withDestinationURL:base)
        precondition(mkfifo(root.appendingPathComponent("pipe").path,0o600) == 0)
        let result = try ProjectSnapshot.copy(root:root,into:target)
        precondition(result.count == 3 && !result.limited)
        let files = try fm.subpathsOfDirectory(atPath:target.path)
        precondition(Set(files) == ["src", "src/örnek.swift", "empty.txt", "README.md"])
        let output = target.appendingPathComponent("src/örnek.swift")
        let copied = try Data(contentsOf:output)
        let original = try Data(contentsOf:source)
        let attributes = try fm.attributesOfItem(atPath:output.path)
        precondition(copied == original && original == Data(sample.utf8))
        precondition(attributes[.posixPermissions] as? Int == 0o400 && attributes[.referenceCount] as? Int == 1)
        mustFail {_ = try ProjectSnapshot.copy(root:root,into:target)}
        mustFail {_ = try ProjectSnapshot.copy(root:root,into:root)}
        let other = try folder("empty")
        let link = base.appendingPathComponent("destination")
        try fm.createSymbolicLink(at:link,withDestinationURL:other)
        mustFail {_ = try ProjectSnapshot.copy(root:root,into:link)}
        mustFail {_ = try ProjectSnapshot.copy(root:root.appendingPathComponent("escape"),into:other)}
        let direct = try folder("direct")
        let nested = try folder("direct/copy")
        try write(direct.appendingPathComponent("a.txt"),"A")
        let directResult = try ProjectSnapshot.copy(root:direct,into:nested)
        precondition(directResult.count == 1 && !directResult.limited)
        let deep = try folder("depth/a/b/c/d/e/f/g/h/i")
        try write(deep.appendingPathComponent("unreachable.txt"),"hidden")
        let limited = try ProjectSnapshot.copy(root:base.appendingPathComponent("depth"),into:other)
        precondition(limited.limited && limited.count == 0)
        let many = try folder("many")
        for i in 0...1500 {try write(many.appendingPathComponent("\(i).txt"),"")}
        let capped = try ProjectSnapshot.copy(root:many,into:folder("capped"))
        precondition(capped.limited && capped.count <= 1500)
        print("OK read-only project snapshot, UTF-8, exclusions, link safety, staging recursion and limits")
    }
}
