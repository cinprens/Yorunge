import Foundation
import Darwin

@main struct ApprovalPolicyTests {
    static func main() throws {
        let fm = FileManager.default
        let home = URL(fileURLWithPath:"/private/tmp", isDirectory:true)
            .appendingPathComponent("yorunge-approval-" + UUID().uuidString, isDirectory:true)
        let docs = home.appendingPathComponent("Documents", isDirectory:true)
        let desk = home.appendingPathComponent("Desktop", isDirectory:true)
        let bases = [docs, desk]
        let root = docs.appendingPathComponent("Projeler/Yıldız Avı", isDirectory:true)
        func url(_ name:String) -> URL {root.appendingPathComponent(name)}
        func check(_ condition:Bool, _ message:String) {if !condition {fatalError(message)}}
        func allowed(_ folder:URL) -> Bool {ApprovalPolicy.projectPath(folder, bases:bases) != nil}
        check(allowed(root) && allowed(desk.appendingPathComponent("Mini Sayaç")), "Project path")
        for folder in [home,docs,desk,URL(fileURLWithPath:"/"),URL(fileURLWithPath:"/System/Library"),
                       home.appendingPathComponent("Documents2/Test"),URL(string:"file://remote/Users/Test")!,
                       URL(string:root.absoluteString + "?outside")!, URL(string:root.absoluteString + "#outside")!] {
            check(!allowed(folder), "Untrusted root \(folder)")
        }
        for name in ["../Desktop/Test","./Test",".git/Test","notes.zip/child","A.app/Contents",
                     "node_modules/child","System","LiBRARY","config","keys","~other","Sır\u{202e}lar"] {
            check(!allowed(docs.appendingPathComponent(name)), "Sensitive root \(name)")
        }

        try fm.createDirectory(at:root, withIntermediateDirectories:true)
        defer {try? fm.removeItem(at:home)}
        check(ApprovalPolicy.rootIssue(root) != nil, "Test bases leaked into production")
        check(ApprovalPolicy.locationIssue(root, bases:bases) == nil, "Ordinary folder")
        try fm.createSymbolicLink(at:desk,withDestinationURL:docs)
        check(ApprovalPolicy.locationIssue(desk.appendingPathComponent("Projeler"),bases:bases) != nil, "Linked base")
        let alias = docs.appendingPathComponent("Alias")
        try fm.createSymbolicLink(at:alias,withDestinationURL:root)
        check(ApprovalPolicy.locationIssue(alias,bases:bases) != nil, "Linked top-level project")
        func accepts(_ path:String, creating:Bool = true) -> Bool {
            ApprovalPolicy.locationIssue(root, bases:bases, path:path, creating:creating) == nil
        }
        for path in ["index.html","pages/a.htm","style.CSS","notlar/Çizim (1).txt","README.md"] {
            check(accepts(path), "Ordinary file \(path)")
        }
        check(ApprovalPolicy.locationIssue(root,bases:bases,path:"run.sh",creating:true)?.contains("dosya türü") == true,
              "Explain excluded file types")
        check(ApprovalPolicy.locationIssue(root,bases:bases,path:"settings.md",creating:true)?.contains("klasör adı") == true,
              "Distinguish reserved names from file types")
        for path in ["","/tmp/a.html","../a.html","a/../b.css","./a.htm","a//b.md","a.md/","x.md ",
                     "run.py","code.js","run.sh.txt","script.command","key.key","api_key.txt","token.txt",
                     "foo.env.txt",".git/a.txt","foo.app/a.css","a.zip/b.html","node_modules/a.css",
                     "LaunchAgents/file.md","AGENTS.md","CMakeLists.txt","requirements.txt","settings.md","kubeconfig.txt",
                     "a\u{200b}b.html","a\u{202e}b.html","a\\b.html","a:b.html"," \u{3002}.md"] {
            check(!accepts(path), "Forbidden target \(path)")
        }
        let bytes = Data("Skor 0".utf8)
        try bytes.write(to:url("puan.txt"))
        check(!accepts("puan.txt") && accepts("puan.txt",creating:false), "Existing file")
        check(!accepts("missing.txt",creating:false), "Missing edit target")
        check(!accepts("PUAN.txt",creating:false), "Canonical spelling")
        try fm.linkItem(at:url("puan.txt"), to:url("hard.txt"))
        try fm.createSymbolicLink(at:url("link"), withDestinationURL:docs)
        try fm.createSymbolicLink(at:url("soft.txt"), withDestinationURL:url("puan.txt"))
        check(!accepts("hard.txt",creating:false) && !accepts("soft.txt",creating:false), "File links")
        check(!accepts("link/new.md") && ApprovalPolicy.locationIssue(url("link"),bases:bases) != nil, "Folder link")
        try fm.createDirectory(at:url("hidden"), withIntermediateDirectories:false)
        check(chflags(url("hidden").path, UInt32(UF_HIDDEN)) == 0 && !accepts("hidden/a.txt"), "Finder hidden")
        try fm.createDirectory(at:url("world"), withIntermediateDirectories:false)
        check(chmod(url("world").path, 0o777) == 0 && !accepts("world/a.txt"), "Writable by others")

        func issue(_ text:String, old:String? = nil) -> String? {
            ApprovalPolicy.contentIssue(creating:old == nil, old:old.map{Data($0.utf8)}, new:Data(text.utf8))
        }
        func permits(_ text:String, old:String? = nil) -> Bool {issue(text,old:old) == nil}
        let game = """
        <meta charset="utf-8"><style>body {color:#ccc;touch-action:manipulation;-webkit-user-select:none}</style>
        <button onclick="play()">Oyna</button><span id="score">0</span>
        <script>let score = 0; // puan
        function play(){document.getElementById("score").textContent = ++score}</script>
        """
        check(permits(game) && permits(game.replacingOccurrences(of:"Oyna",with:"Başla"), old:game), "Offline game")
        let weather = game + "\n<script>var skies=[{i:'☁\u{FE0F}',n:'Bulutlu'},{i:'🌙',n:'Açık'}]</script>"
        check(permits(weather) && permits(weather.replacingOccurrences(of:"Bulutlu",with:"Kapalı"),old:weather),
              "Emoji presentation in a game and its previous snapshot")
        check(permits("☀\u{FE0F} ❤\u{FE0F}"), "Emoji symbols with presentation selectors")
        for hidden in ["\u{FE0F}", "s\u{FE0F}kor", "1\u{FE0F}", "a9\u{FE0F}b", "#\u{FE0F}", "*\u{FE0F}",
                       "☁\u{FE0F}\u{FE0F}", "☁\u{FE0F}\u{301}", "☁\u{FE0E}", "☁\u{E0100}", "☁\u{FE0F}\u{200D}",
                       "☁\u{FE0F}\u{202E}", "☁\u{FE0F}\u{2066}", "☁\u{FE0F}\u{200B}"] {
            let reason = issue(hidden)
            check(reason?.contains("gizli karakter") == true && issue(weather,old:hidden) == reason,
                  "Unexpected invisible characters still need review")
        }
        for risk in ["fetch(x)", "eval(x)", "localStorage", "rm -rf x", "password", "github_pat_example", "<iframe>"] {
            let marked = "☁\u{FE0F}" + risk
            check(issue(risk) != nil && issue(marked) == issue(risk) && issue(weather,old:marked) == issue(risk),
                  "Emoji must preserve review reason and word boundaries for \(risk)")
        }
        let accessible = """
        <script type="text/javascript">
        score.setAttribute("aria-live", "polite")
        button.setAttribute('aria-label', 'Oyunu başlat')
        </script>
        """
        check(permits(accessible) && permits("<script type='text/javascript'>play()</script>"), "Inline game and accessibility")
        for risk in ["<script type='text/javascript' defer>","<script type='module'>","<script type='text/javascript' src='x.js'>",
                     "el.setAttribute('href', value)","el.setAttribute('onclick', value)","el.setAttribute(name, value)",
                     "el.setAttribute('aria-label' + name, value)","el.setAttribute('aria-label', fetch(x))",
                     "el.setAttribute('aria-label\", value)","el.setAttribute('aria-label', localStorage.getItem('x'))",
                     "setAttribute('aria-label', value)","el.setAttribute.call(el, 'aria-label', value)",
                     "let setter = el.setAttribute","window['setAttribute']('aria-label', value)"] {
            check(!permits(accessible + risk), "Unexpected attribute or code \(risk)")
        }
        for (risk,keyword) in [("password=example","parola"),("secret = example","parola"),
                               ("sk-fakeexample","parola"),("rm -rf example","terminal"),("https://example.com","bağlantı"),
                               ("<iframe>","yükleyebilir"),("fetch('example')","internete"),("window.location","internete"),
                               ("localStorage.clear()","saklayabilir"),("navigator.clipboard.readText()","panoya"),
                               ("showOpenFilePicker()","dosyalarına"),("eval(example)","kodun"),("&#65;","özel karakter"),
                               ("a\u{200b}b","gizli karakter"),(String(repeating:"x",count:32769),"32 KiB")] {
            let reason = issue(risk) ?? ""
            check(reason.contains(keyword) && !reason.contains("example"), "Explain risk without quoting it \(keyword)")
            check(issue(game, old:risk) == reason, "Check earlier version too \(keyword)")
        }
        check(permits("Başlık\r\n\tYazı") && permits(String(repeating:"x",count:32768)), "Valid text and exact limit")
        for text in [""," \r\n\t","a\0b","a\u{202e}b","a\u{2066}b","a\u{200b}b","a\u{2028}b","a\rb",
                     "github_pat_example","ŞİFRE = x","api-key: example","Bearer token","sk-fakeexample",
                     "https://example.com","<script src='code.js'></script>","<IMG SRC=//outside>",
                     "<iframe>","@import 'sheet.css'","background: url(x)","fetch('/a')","new WebSocket(x)",
                     "new XMLHttpRequest()","navigator.sendBeacon(x)","location = x","window.open('a')",
                     "localStorage.clear()","document.cookie","eval(x)","new Function(x)","import('a.js')","window['fe'+'tch'](x)",
                     "file:///etc/test","#!/bin/bash","rm -rf test",String(repeating:"x",count:32769)] {
            check(!permits(text), "Sensitive content \(text.prefix(40))")
        }
        check(!permits("abc",old:"abc") && !permits("abc",old:"abcd") && !permits("xyz",old:"abcdef"), "Destructive edit")
        let middle = String(repeating:"Puan ve süre göstergesi\n",count:12)
        let priorGame = "Puan 1\n" + middle + "Süre 2"
        check(permits("Puan 10\n" + middle + "Süre 12",old:priorGame), "Separated additions")
        check(permits("Başla\n" + priorGame + "\nBitir",old:priorGame), "New lines without removing anything")
        check(!permits("Başla\n" + priorGame + String(repeating:"a",count:65),old:priorGame), "Limit scattered insertions")
        check(!permits("Başla\nPuan 1" + middle + "Süre 2\nBitir",old:priorGame), "Preserve original line breaks for insertions")
        check(permits("Puan 20\n" + middle + "Süre 30",old:priorGame), "Small edits on separate lines")
        let single = priorGame.replacingOccurrences(of:"\n",with:" ")
        check(permits(single.replacingOccurrences(of:"1",with:"3").replacingOccurrences(of:"2",with:"5"),old:single),
              "Separated edits on one line")
        check(issue("Puan\n" + middle + "Süre",old:priorGame)?.contains("siliyor") == true, "Separated deletions")
        check(issue("abcdf",old:"abcdefg")?.contains("siliyor") == true, "Short separated deletions inside retained edges")
        check(!permits("Puan\n" + middle + "Süre 321",old:priorGame), "Shorter line hidden by addition elsewhere")
        check(!permits(middle + "Süre 2\nPuan 1",old:priorGame), "Reordered rows")
        check(!permits("Puan 3\n" + middle + "Süre 4\nfetch(x)",old:priorGame), "Separated edits cannot bypass review")
        check(!permits("Puan 3\n" + middle + "Süre 4",old:priorGame + "\nlocalStorage.clear()"), "Earlier risky content")
        check(!permits("Puan 3\n" + middle + String(repeating:"a",count:64),old:priorGame), "Edit budget")
        check(!permits(" a b c ",old:"abc") && !permits(" \t\n",old:priorGame), "Whitespace and blanking")
        let prior = String(repeating:"x",count:32766)
        check(!permits("Puan göstergesi hazır",old:"Puan göstergesi fetch(x)") &&
              !permits(prior + "a",old:prior + "bbb"), "Old content")
        check(ApprovalPolicy.contentIssue(creating:false,old:nil,new:bytes) != nil, "Missing old snapshot")
        check(ApprovalPolicy.contentIssue(creating:true,old:bytes,new:bytes) != nil, "Create has old snapshot")
        check(ApprovalPolicy.contentIssue(creating:true,old:nil,new:Data([0xff])) != nil, "Invalid UTF-8")
        print("ApprovalPolicy tests passed.")
    }
}
