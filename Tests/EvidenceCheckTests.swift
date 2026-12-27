import Foundation

@main struct EvidenceCheckTests {
    static func main() throws {
        let fm=FileManager.default
        let temp=fm.temporaryDirectory.appendingPathComponent("evidence-"+UUID().uuidString)
        let root=temp.appendingPathComponent("Proje",isDirectory:true)
        for folder in ["src/parser","electron","docs","tests","build"] {
            try fm.createDirectory(at:root.appendingPathComponent(folder),withIntermediateDirectories:true)
        }
        defer {try? fm.removeItem(at:temp)}
        func write(_ path:String,_ text:String) throws {
            try Data(text.utf8).write(to:root.appendingPathComponent(path))
        }
        try write("package.json",#"{"name":"yıldız","version":"0.28.0"}"#)
        try write("src/parser/index.ts",String(repeating:"// line\r\n",count:24)+"const MAX_CHUNKS = 400000;\r\n" +
                  String(repeating:"// line\r\n",count:436)+"diagnostic('error', 'INVALID_STRUCTURE');\r\n")
        try write("electron/main.ts",String(repeating:"\n",count:385)+"try { foo() }\ncatch { failed++ }")
        try write("docs/LIVE-ONLY.md","# LIVE · v0.3.0\nÖnceki sürüm")
        try write("tests/live-workspace.test.ts","renderToStaticMarkup(LiveWorkspace)")
        try write("tests/analytics.test.ts","analytics()")
        try write("readme.md","")
        try write("src/şaka.swift","let X = 2\nlet valueX = 3\n")
        try write("src/iki kelime.swift","let two = 3")
        try write("build/main.ts","blocked")
        try write("bad.swift","password=private")
        try write("large.txt",String(repeating:"x",count:262145))
        try write("../outside.txt","outside")
        try fm.createSymbolicLink(at:root.appendingPathComponent("link.ts"),withDestinationURL:temp.appendingPathComponent("outside.txt"))
        try fm.linkItem(at:temp.appendingPathComponent("outside.txt"),to:root.appendingPathComponent("hard.ts"))
        func result(_ input:String)->EvidenceCheck.Report {
            EvidenceCheck.inspect(input,root:root,testPaths:["tests/live-workspace.test.ts"])
        }
        func assertSingle(_ input:String,_ expected:EvidenceCheck.Status,_ reference:String?=nil,line:Int=#line) {
            let report=result(input)
            precondition(report.items.count==1 && report.items[0].status==expected &&
                (reference==nil || report.items[0].reference==reference),"\(line) · \(input) · \(report.detail)")
        }
        assertSingle("`src/parser/index.ts:25` içinde `MAX_CHUNKS` var.",.matched,"src/parser/index.ts:25")
        assertSingle("`electron/main.ts:386–387`",.matched,"electron/main.ts:386–387")
        assertSingle("bak [kaynak](src/parser/index.ts#L24-L25)",.matched,"src/parser/index.ts:24–25")
        assertSingle("src/parser/index.ts:24 `MAX_CHUNKS`",.warning)
        assertSingle("src/parser/index.ts:463",.warning)
        assertSingle("src/parser/index.ts:0",.warning)
        assertSingle("electron/main.ts:387-386",.warning)
        assertSingle("readme.md:1",.warning)
        assertSingle("src/şaka.swift:2 `value`",.uncertain)
        assertSingle("`src/iki kelime.swift:1`",.matched,"src/iki kelime.swift:1")
        assertSingle("src/parser/index.ts:462 `INVALID_STRUCTURE` bu dosyada bulunmadı.",.warning)
        assertSingle("`docs/LIVE-ONLY.md:1`",.warning)
        assertSingle("`olmayan.swift:1`",.warning)
        let old=result("`docs/LIVE-ONLY.md`")
        precondition(old.detail.contains("0.3.0") && old.detail.contains("0.28.0"))
        let negative=result("Eski `docs/LIVE-ONLY.md` içinde ( `src/parser/index.ts:25` ) — `INVALID_STRUCTURE` tanılaması bu dosyada **bulunmadı**.")
        precondition(negative.warnings==2 && negative.detail.contains("462."),negative.detail)
        precondition(negative.items.allSatisfy{$0.excerpt==nil})
        let preview=EvidenceCheck.inspect("src/parser/index.ts:25 `INVALID_STRUCTURE` bulunmadı",root:root,includeExcerpts:true)
        precondition(preview.items.first?.excerpt?.contains("› 462  diagnostic(")==true)
        precondition(!preview.detail.contains("diagnostic("))
        let tests=result("LiveWorkspace için test yok.\n99 test geçti.")
        precondition(tests.items.count==2 && tests.items.allSatisfy{$0.status == .uncertain}
                     && tests.detail.contains("tests/live-workspace.test.ts"),tests.detail)
        let mixed=EvidenceCheck.inspect("Birim testler (hunt-analytics, storage) yoğun ama LiveWorkspace DOM testi olmadan çalışıyor.",root:root,
            testPaths:["release/copy/live-workspace.test.ts","tests/hunt-analytics.test.ts","tests/analytics.test.ts","tests/live-workspace.test.ts"])
        precondition(mixed.detail.contains("tests/live-workspace.test.ts"),mixed.detail)
        let testClaim=result("tests/live-workspace.test.ts:1 geçti.")
        precondition(!testClaim.items.isEmpty && testClaim.items.allSatisfy{$0.status == .uncertain})
        let short=EvidenceCheck.inspect("index.ts:25",root:root,projectPaths:["src/parser/index.ts"])
        precondition(short.items.first?.reference=="src/parser/index.ts:25" && short.items.first?.status == .matched)
        let ambiguous=EvidenceCheck.inspect("index.ts:25",root:root,projectPaths:["src/parser/index.ts","bin/index.ts"])
        precondition(ambiguous.items.first?.status == .uncertain)
        let poisoned=EvidenceCheck.inspect("outside.txt:1",root:root,projectPaths:["../outside.txt"])
        precondition(poisoned.items.first?.status != .matched)
        assertSingle("`electron/main.ts:386` aktif çalışma yolu.",.uncertain)
        let noURL=result("Kaynak https://example.org/electron/main.ts:386 veya file:///electron/main.ts")
        precondition(noURL.items.isEmpty,noURL.detail)
        for file in ["../outside.txt","/electron/main.ts","./../outside.txt","link.ts","hard.ts","bad.swift",
                     "build/main.ts",".env","large.txt","src/../electron/main.ts"] {
            assertSingle("`\(file):1`",.uncertain)
        }
        let long=result((1...100).map{"src/parser/index.ts:\($0)"}.joined(separator:"\n"))
        precondition(long.items.count==32 && long.limited)
        let excessive=result(String(repeating:"x",count:65537))
        precondition(excessive.limited)
        let text=result("Şu an `src/parser/index.ts:25`")
        precondition(!text.detail.contains("400000") && !text.detail.contains(root.path))
        try write("src/parser/index.ts","changed")
        assertSingle("src/parser/index.ts:25",.warning)
        let remote=EvidenceCheck.inspect("src/şaka.swift:2",root:URL(string:"https://domain.invalid")!)
        precondition(remote.items.first?.status == .uncertain)
        print("OK offline evidence, exact ranges, stale docs, missing symbols, test hints, no execution, limits, blocked paths and rereads")
    }
}
