import Foundation

@main @MainActor struct PreviewSessionTests {
    static func settled(_ panel:PreviewSession) async throws {
        for _ in 0..<200 {
            if !panel.loading {return}
            try await Task.sleep(nanoseconds:10_000_000)
        }
        fatalError("Preview scan stalled")
    }
    static func main() async throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false)
        defer {try? FileManager.default.removeItem(at:root)}
        let a=PreviewScope(thread:UUID(),root:root)
        let b=PreviewScope(thread:UUID(),root:nil)
        let panel=PreviewSession()
        let index=root.appendingPathComponent("index.html")
        try Data("A".utf8).write(to:index)
        try Data("print(5)".utf8).write(to:root.appendingPathComponent("app.py"))
        panel.open(a)
        try await settled(panel)
        precondition(panel.files==["index.html","app.py"] && panel.document?.source=="A")
        let id=panel.document?.id
        try Data("B".utf8).write(to:index)
        panel.changed=true
        precondition(panel.document?.source=="A")
        panel.reload()
        try await settled(panel)
        precondition(panel.document?.id != id && panel.document?.source=="B" && !panel.changed)
        panel.open(a,path:"app.py")
        try await settled(panel)
        precondition(panel.document?.python == true && panel.document?.root == root)
        panel.open(a,path:"../../index.html")
        try await settled(panel)
        precondition(panel.document==nil && !panel.error.isEmpty)
        panel.open(a)
        panel.snippet(a,language:"html",source:"<h1>örnek</h1>")
        try await Task.sleep(nanoseconds:30_000_000)
        precondition(panel.document?.root==nil && panel.document?.source=="<h1>örnek</h1>")
        panel.expanded=true
        panel.switchTo(b)
        precondition(!panel.isOpen && panel.document==nil && !panel.expanded && panel.files.isEmpty)
        panel.snippet(b,language:"python",source:"print(3)")
        precondition(panel.document?.python == true && panel.document?.root==nil)
        panel.snippet(b,language:"html",source:String(repeating:"x",count:262145))
        precondition(panel.document==nil && !panel.error.isEmpty)
        panel.open(a)
        panel.close()
        try await Task.sleep(nanoseconds:40_000_000)
        precondition(!panel.isOpen && !panel.loading && panel.document==nil)
        print("OK preview context isolation, manual refresh, snippets, stale scans, errors and close")
    }
}
