import Foundation
import Darwin

@main struct TerminalTests {
    static func main() throws {
        TerminalAction.installTerminationHandlers()
        let fm = FileManager.default
        func test(_ result: Bool, _ title: String) throws {
            if !result { throw Problem("Failed: " + title) }
        }
        func denied(_ title: String,_ action: () throws -> String) throws {
            do {
                let result = try action()
                throw Unexpected(result:result)
            } catch let e as Unexpected { throw Problem("Unexpected success: " + title + " " + e.result) }
            catch {return}
        }
        if CommandLine.arguments.count == 2 {
            let command = "echo ready > started; sleep 1; echo unexpected > orphan"
            let json = try JSONEncoder().encode(["command":command])
            _ = try TerminalAction(arguments:String(decoding:json,as:UTF8.self),root:URL(fileURLWithPath:CommandLine.arguments[1])).run()
            return
        }
        let temp = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("TerminalTests-"+UUID().uuidString)
        let root = temp.appendingPathComponent("Proje bir")
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        defer {try? fm.removeItem(at:temp)}
        func file(_ name:String) -> URL {root.appendingPathComponent(name)}
        func action(_ command:String) throws -> TerminalAction {
            let encoded = try JSONEncoder().encode(["command":command])
            return try TerminalAction(arguments:String(decoding:encoded,as:UTF8.self),root:root)
        }
        func run(_ command:String) throws -> String {try action(command).run()}
        try test(JSONSerialization.isValidJSONObject(TerminalAction.schemas),"schema")

        func digest(_ item:TerminalAction) throws -> String {
            guard let value=item.safeDigest, value.range(of:#"^[0-9a-f]{64}$"#,options:.regularExpression) != nil else {
                throw Problem("Missing safe digest: " + item.command)
            }
            return value
        }
        func safe(_ command:String) throws -> String {
            let stamp=try digest(action(command))
            let result=try action(command).runSafe(digest:stamp)
            let prefix="Çıkış kodu: 0\n"
            try test(result.hasPrefix(prefix),"safe success status: "+command)
            return String(result.dropFirst(prefix.count))
        }
        let note="Yörünge\nSatır DENE.ME\nSon\n"
        let noteData=Data(note.utf8)
        try noteData.write(to:file("not.txt"))
        try fm.createDirectory(at:file("Alt"),withIntermediateDirectories:false)
        try Data("ilk\niki\nDENE.ME son".utf8).write(to:file("Alt/iki kelime.txt"))
        try Data().write(to:file("empty.txt"))
        let pwd=try safe("pwd")
        let canonicalRoot=root.path.hasPrefix("/var/") || root.path.hasPrefix("/tmp/") ? "/private"+root.path : root.path
        try test(pwd==canonicalRoot+"\n","safe project path: "+pwd+" expected "+canonicalRoot)
        try test(try safe("/bin/cat ./not.txt")==note,"safe cat")
        try test(try safe("cat empty.txt").isEmpty,"empty file")
        try test(try safe("head -n 1 not.txt")=="Yörünge\n","head")
        try test(try safe("tail -2 not.txt")=="Satır DENE.ME\nSon\n","tail with final newline")
        try test(try safe(#"tail -n1 "Alt/iki kelime.txt""#)=="DENE.ME son","quoted tail without newline")
        try test(try safe("sed -n '2,3p' not.txt")=="Satır DENE.ME\nSon\n","line range")
        try test(try safe("wc -c not.txt")=="\(noteData.count) not.txt\n","UTF-8 bytes")
        try test(try safe("wc -l 'Alt/iki kelime.txt'")=="2 Alt/iki kelime.txt\n","newline count")
        try test(try safe("grep -inF dene.me not.txt")=="2:Satır DENE.ME","literal grep")
        try test(try safe("rg -nF DENE.ME Alt")=="Alt/iki kelime.txt:3:DENE.ME son","recursive rg")
        try denied("search miss"){try safe("grep absent not.txt")}

        // Even -a and recursive searches must respect the project filters.
        let omitted=[".hidden","credentials.json","notes.key","ignored.txt","binary.dat","large.txt","alias","hard.txt","build"]
        for name in omitted.prefix(3) {try noteData.write(to:file(name))}
        try Data("DENE.ME\napi_key=syntheticValue".utf8).write(to:file("ignored.txt"))
        try (noteData+Data([0])).write(to:file("binary.dat"))
        try (noteData+Data(repeating:65,count:262144)).write(to:file("large.txt"))
        try fm.createSymbolicLink(at:file("alias"),withDestinationURL:file("not.txt"))
        let outside=temp.appendingPathComponent("hard-source")
        try noteData.write(to:outside)
        try fm.linkItem(at:outside,to:file("hard.txt"))
        try fm.createDirectory(at:file("build"),withIntermediateDirectories:false)
        try noteData.write(to:file("build/item.txt"))
        let listing=try safe("ls -la")
        try test(listing.contains("not.txt") && listing.contains("Alt/"),"visible entries")
        for name in omitted {
            try test(!listing.contains(name),"filtered listing: "+name)
            try test(try action("cat "+name).safeDigest==nil,"filtered read: "+name)
        }
        let hits=try safe("grep -rnF DENE.ME .").components(separatedBy:"\n").sorted()
        try test(hits==["Alt/iki kelime.txt:3:DENE.ME son","not.txt:2:Satır DENE.ME"],"filtered recursive search")
        try Data("token: syntheticValue\nnormal\u{202E}\n".utf8).write(to:file("redact.txt"))
        let redacted=try safe("cat redact.txt")
        try test(redacted.contains("normal") && !redacted.contains("syntheticValue") && !redacted.contains("\u{202E}"),"safe redaction")
        try Data(repeating:65,count:9000).write(to:file("bounded.txt"))
        try test(try safe("cat bounded.txt").contains("sınırlandı"),"safe output limit")

        let read=try action("cat not.txt"), stamp=try digest(read)
        for command in [
            "pwd; touch bad", "ls && touch bad", "cat not.txt | wc -l", "cat not.txt > bad",
            "cat < not.txt", "ls $(pwd)", "ls `pwd`",
            "cat $HOME", "ls *", "cat ~", "cat 'not'.txt", "cat 'not.txt", "cat not\\.txt",
            "sh -c pwd", "env pwd", "git status", "npm test", "touch bad",
            "pwd .", "ls -R", "ls ..", "ls build", "cat /etc/hosts", "cat ../hard-source",
            "cat Alt/../not.txt", "cat not.txt/", "cat not.txt/.", "cat not.txt not.txt", "cat -",
            "head -n 0 not.txt", "tail -n 262145 not.txt", "wc -w not.txt",
            "sed -i 1d not.txt", "sed -n 3,1p not.txt", "sed -n '1w bad' not.txt",
            "grep -e DENE not.txt", "grep DENE.ME not.txt", "rg --pre cat DENE", "rg -F DENE .hidden"
        ] {
            let candidate=try action(command)
            try test(candidate.safeDigest==nil,"ineligible: "+command)
            try denied("digest cannot authorize: "+command){try candidate.runSafe(digest:stamp)}
        }
        try test(!fm.fileExists(atPath:file("bad").path),"no shell side effects")
        try test(try Data(contentsOf:file("not.txt"))==noteData,"original bytes preserved")
        try denied("wrong digest"){try read.runSafe(digest:String(repeating:"0",count:64))}
        try denied("different command"){try action("head -1 not.txt").runSafe(digest:stamp)}
        try Data("changed".utf8).write(to:file("not.txt"))
        try denied("content changed"){try read.runSafe(digest:stamp)}
        try noteData.write(to:file("not.txt"))
        let beforeSwap=try digest(read)
        try fm.moveItem(at:file("not.txt"),to:file("original.txt"))
        try noteData.write(to:file("not.txt"))
        try denied("same bytes, new file"){try read.runSafe(digest:beforeSwap)}
        let beforeLink=try digest(read)
        try fm.removeItem(at:file("not.txt"))
        try fm.createSymbolicLink(at:file("not.txt"),withDestinationURL:file("original.txt"))
        try denied("swapped symlink"){try read.runSafe(digest:beforeLink)}
        let location=try action("pwd"), originalRoot=try digest(location)
        try fm.moveItem(at:root,to:temp.appendingPathComponent("old-safe"))
        try fm.createDirectory(at:root,withIntermediateDirectories:false)
        try test(location.safeDigest==nil,"stale project handle")
        try denied("safe root replaced"){try location.runSafe(digest:originalRoot)}
        try denied("same path, different project"){try action("pwd").runSafe(digest:originalRoot)}
        print("OK • safe terminal reads, filtering, syntax, digest binding and replacement")

        let write = try action("printf 'Merhaba' > file.txt; cat file.txt")
        try test(!fm.fileExists(atPath:file("file.txt").path),"no effects before execution")
        let result = try write.run()
        try test(result == "Çıkış kodu: 0\nMerhaba","write and read " + result)
        try test(try run("printf x | tr x y").hasSuffix("y"),"pipe")
        try test(try run("printf error >&2").hasSuffix("error"),"stderr")
        try test(try run("printf x > \"$TMPDIR/x\"; cat \"$TMPDIR/x\"").hasSuffix("x"),"temp")
        try test(try !run("echo 'api_key=syntheticValue'").contains("syntheticValue"),"redaction")
        setenv("YORUNGE_TEST_CANARY","123456",1)
        try test(try !run("env").contains("YORUNGE_TEST_CANARY"),"env")
        try test(try run("yes Z | head -c 100000").contains("sınırlandı"),"output limit")
        try denied("failure"){try run("exit 7")}
        try denied("time limit"){try action("sleep 1; echo late > deadline").execute(timeout:0.15)}
        try denied("control characters"){try run("echo x\necho y")}
        try denied("unicode override"){try run("echo x\u{202E}y")}
        try denied("null"){try run("echo x\u{0000}y")}
        try denied("external write"){try run("printf y > ../blocked")}
        try test(!fm.fileExists(atPath:temp.appendingPathComponent("blocked").path),"outside")
        try Data("sample".utf8).write(to:temp.appendingPathComponent("outside"))
        try Data("sample".utf8).write(to:file(".env"))
        try fm.createSymbolicLink(at:file("link"),withDestinationURL:temp)
        try denied("outside read"){try run("cat ../outside")}
        try denied("link read"){try run("cat link/outside")}
        try denied("link write"){try run("echo bad > link/outside")}
        try denied("hidden credentials"){try run("cat .env")}
        try test(try String(contentsOf:temp.appendingPathComponent("outside"),encoding:.utf8) == "sample","unchanged")
        // A loopback-only bind checks that even a local socket cannot listen.
        try denied("network"){try run(#"python3 -c 'import socket; socket.socket().bind(("127.0.0.1",0))'"#)}
        let stale = try action("echo unexpected > bad")
        try fm.moveItem(at:root,to:temp.appendingPathComponent("old"))
        try fm.createDirectory(at:root,withIntermediateDirectories:false)
        try denied("root replaced"){try stale.run()}
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath:CommandLine.arguments[0])
        proc.arguments = [root.path]
        try proc.run()
        for _ in 0..<300 {
            if fm.fileExists(atPath:file("started").path) {break}
            usleep(10_000)
        }
        try test(fm.fileExists(atPath:file("started").path),"child started")
        proc.terminate()
        proc.waitUntilExit()
        usleep(1_200_000)
        try test(!fm.fileExists(atPath:file("orphan").path),"parent termination")
        try test(!fm.fileExists(atPath:temp.appendingPathComponent("old/deadline").path),"timeout child")
        print("OK • approved terminal, sandbox, timeout, cancellation, redaction")
    }
    struct Unexpected: Error { let result:String }
}
