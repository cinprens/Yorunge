import Foundation
import Darwin

@main struct PreviewFilesTests {
    static func main() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("YorungePreview-" + UUID().uuidString)
        defer {try? fm.removeItem(at:base)}
        let root = base.appendingPathComponent("Yörünge/Mini Sayaç")
        func url(_ path:String) -> URL {root.appendingPathComponent(path)}
        func write(_ path:String,_ data:Data) throws {
            let file = url(path)
            try fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
            try data.write(to:file)
        }
        func text(_ path:String,_ body:String) throws {try write(path,Data(body.utf8))}
        func fail(_ operation:() throws -> Void) {
            do {try operation(); fatalError("Unexpected preview access")} catch {}
        }
        func blocked(_ path:String) {fail {_ = try PreviewFiles.read(root:root,path:path)}}
        let body = "<!DOCTYPE html>\n<title>Sayaç</title>\r\n"
        for path in ["örnekler/1. sayaç.HTM", "hesap_makinesi.html", "index.htm", "index.html"] {
            try text(path,body)
        }
        try text("araçlar/main.py","print('Merhaba')")
        try text("stil.css","body {color: red}")
        try text("örnekler/işlev.mjs","export const sum = 7;")
        try text("sayac.js","let n = 0;")
        let tinyPNG = Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO++pO8AAAAASUVORK5CYII=")!
        try write("resim.png",tinyPNG)
        let image=try PreviewFiles.read(root:root,path:"resim.png")
        precondition(image == tinyPNG)
        precondition(PreviewFiles.mimeType(for:"dosya.MJS") == "text/javascript")
        precondition(PreviewFiles.mimeType(for:"resim.JPEG") == "image/jpeg")
        precondition(PreviewFiles.isEntry("a.HTML") && PreviewFiles.isEntry("A.PY"))
        precondition(!PreviewFiles.isEntry("test.js") && !PreviewFiles.isEntry("run.sh"))
        for path in ["index.html", "örnekler/1. sayaç.HTM", "araçlar/main.py",
                     "stil.css", "örnekler/işlev.mjs", "sayac.js"] {
            let raw=try PreviewFiles.read(root:root,path:path)
            let expected=try Data(contentsOf:url(path))
            precondition(raw == expected)
        }

        for path in [".env", ".git/main.html", "vendor/hidden.htm", "node_modules/app.js",
                     "build/index.html", "auth/index.html", "secret_data.py", "my-api-key.html",
                     "tokens.py", "db.sqlite.html", "data.json", "run.sh", "README.txt",
                     "illustration.svg", "fake.jpg", "broken.webp", "broken.png", "broken.gif"] {
            try text(path,"hidden")
            blocked(path)
        }
        try text("unsafe.html","Authorization: Bearer not-a-real-secret")
        try write("binary.htm",Data([0,1,2]))
        try write("invalid.py",Data([255,254]))
        try write("large.html",Data(repeating:65,count:262145))
        try write("large.jpg",Data(repeating:255,count:4194305))
        for path in ["unsafe.html","large.html","binary.htm","invalid.py","large.jpg", "", ".", "..",
                     "../outside.html", "/index.html", "./index.html", "örnekler/../index.html",
                     "örnekler//işlev.mjs", "index.html/", "index.html\0.jpg", "a\\index.html"] {
            blocked(path)
        }

        let outside = base.appendingPathComponent("outside.html")
        try Data(body.utf8).write(to:outside)
        try fm.createSymbolicLink(at:url("link.html"),withDestinationURL:outside)
        try fm.createSymbolicLink(at:url("escape"),withDestinationURL:base)
        try fm.linkItem(at:outside,to:url("hardlink.html"))
        precondition(mkfifo(url("fifo.html").path,0o600) == 0)
        for path in ["link.html","escape/outside.html","hardlink.html","fifo.html"] {blocked(path)}
        let alias = base.appendingPathComponent("projectAlias")
        try fm.createSymbolicLink(at:alias,withDestinationURL:root)
        fail {_ = try PreviewFiles.list(root:alias)}
        fail {_ = try PreviewFiles.read(root:alias,path:"index.html")}
        let entries=try PreviewFiles.list(root:root)
        precondition(entries == ["index.html", "index.htm", "hesap_makinesi.html",
                                 "örnekler/1. sayaç.HTM", "araçlar/main.py"],"\(entries)")
        // Never reuse a path's earlier listing for a later open.
        try fm.removeItem(at:url("index.html"))
        try fm.createSymbolicLink(at:url("index.html"),withDestinationURL:outside)
        blocked("index.html")

        let many=base.appendingPathComponent("many")
        try fm.createDirectory(at:many,withIntermediateDirectories:true)
        for i in 0..<140 {try Data(body.utf8).write(to:many.appendingPathComponent("page\(i).html"))}
        try Data(body.utf8).write(to:many.appendingPathComponent("index.html"))
        let limited=try PreviewFiles.list(root:many)
        precondition(limited.count==120 && limited.first=="index.html")
        print("OK preview entries, Unicode, assets, exclusions, type/size limits and link isolation")
    }
}
