import AppKit
import Darwin
import WebKit

/// Native component test. The web views have no windows, data or persistent
/// state from the user. All network probes point to an in-process loopback trap.
@main @MainActor struct PreviewWebTests {
    static func main() throws {
        _ = NSApplication.shared.setActivationPolicy(.prohibited)
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("YorungePreview-" + UUID().uuidString)
        let nested = root.appendingPathComponent("demo")
        try fm.createDirectory(at: nested, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        for folder in [root, nested] {
            try Data("body{--stamp:local}".utf8).write(to: folder.appendingPathComponent("style.css"))
            try Data("window.localFixture='loaded';".utf8).write(to: folder.appendingPathComponent("preview.js"))
        }
        // The exact same test may load project assets only with manual approval.
        // Build the URLs dynamically to exercise the loader independently of text filtering.
        let dynamic = """
        <!doctype html><body><p>Fixture</p>
        <script>
          const js = document.createElement('script'), css = document.createElement('link');
          js.src = 'preview.js'; css.rel = 'stylesheet'; css.href = 'style.css';
          let done = 0;
          for (const node of [js,css]) {
            node.onload = node.onerror = () => {
              if (++done === 2) document.title = [window.localFixture || 'none',
                getComputedStyle(document.body).getPropertyValue('--stamp').trim() || 'none'].join('|');
            };
            document.head.appendChild(node);
          }
        </script>
        """
        let test = try PreviewTest(path:"demo/index.html", steps:[.init(action:"expect",text:"Fixture")])
        _ = try run(dynamic, root:root, expected:"loaded|local", test:test)
        _ = try run(dynamic, root:root, expected:"none|none", test:test, standalone:true)
        print("OK standalone test uses only approved inline HTML, manual test can load local assets")

        // An arbitrary registered app can consume input before its scripts
        // run. Quotes and source-like strings are data, never HTML or script.
        let app = """
        <!doctype html><body><script>
        const [amount, rate] = window.yorungeInput.split(" ").map(Number);
        document.title = String(amount * (1 + rate/100));
        </script></body>
        """
        _ = try run(app,root:root,expected:"1800",input:"1500 20")
        let example=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Projeler/Metin Ölçer/index.html")
        let counter=try String(contentsOf:example,encoding:.utf8)
        let verify="<script>document.title=['words','chars','lines'].map(id=>document.getElementById(id).textContent).join('|')</script>"
        _ = try run(counter+verify,root:root,expected:"3|15|1",input:"Araç hemen açıl")
        let literal = "a'</script>\";window.forged=true;//"
        _ = try run("<body><script>document.title = !window.forged && window.yorungeInput</script>",root:root,
                    expected:literal,input:literal)
        let keypad = """
        <body><script>
        let keys = '';
        document.addEventListener('keydown', e => {
          if (e.key === 'Enter') document.title = String(keys.split('*').map(Number).reduce((a,b) => a*b));
          else keys += e.key;
        });
        </script>
        """
        _ = try run(keypad,root:root,expected:"56",input:"7*8",keys:"7*8=")
        print("OK registered HTML input, quoted data and calculator keyboard")

        // If an HTTP request escapes the resource and navigation policies, a
        // connection will remain queued here. No server or remote host needed.
        let trap = socket(AF_INET, SOCK_STREAM, 0)
        guard trap >= 0 else { throw Problem("Yerel test soketi oluşturulamadı.") }
        defer { close(trap) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var size = socklen_t(address.sin_len)
        let ready = withUnsafeMutablePointer(to: &address) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                bind(trap, sa, size) == 0 && listen(trap, 8) == 0 && getsockname(trap, sa, &size) == 0
            }
        }
        guard ready else { throw Problem("Yerel test soketi açılamadı.") }
        let host = "http://127.0.0.1:\(UInt16(bigEndian: address.sin_port))"
        let html = """
        <!doctype html><html lang="tr"><head><meta charset="utf-8"><title>Fixture</title>
        <link rel="stylesheet" href="style.css?rev=1">
        <script src="preview.js"></script>
        <script src="\(host)/external.js"></script>
        </head><body onload="checkPreview()">
        <script>
          async function checkPreview() {
            let css = getComputedStyle(document.body).getPropertyValue('--stamp').trim();
            let js = window.localFixture || 'none';
            let network = 'allowed';
            try { await fetch('\(host)/test'); } catch { network = 'blocked'; }
            document.title = [js, css || 'none', network, 'inline'].join('|');
            window.location.href = '\(host)/navigate';
          }
        </script></body></html>
        """
        let localHost = try run(html, root: root, expected: "loaded|local|blocked|inline")
        let snippetHost = try run(html, root: nil, expected: "none|none|blocked|inline")
        precondition(localHost != snippetHost)
        var event = pollfd(fd: trap, events: Int16(POLLIN), revents: 0)
        precondition(poll(&event, 1, 100) == 0, "Unexpected network request from web preview")
        print("OK offline WebKit, isolated origins, inline JavaScript, nested CSS/JS, blocked network and navigation, snippet isolation")
    }

    static func run(_ html: String, root: URL?, expected: String, test: PreviewTest? = nil,
                    standalone: Bool = false,input:String?=nil,keys:String?=nil) throws -> String {
        var loaded = false
        var passed = test == nil
        var failure: String?
        let content = PreviewWeb(root: root, path: "demo/index.html", html: Data(html.utf8),
                                 test:test, standalone:standalone, toolInput:input,calculatorKeys:keys,onResult:{ok, reason in
            if ok {passed = true} else {failure = reason}
        }) { reason in
            if let reason { failure = reason } else { loaded = true }
        }
        let loader = content.makeCoordinator()
        let view = content.makeView(loader: loader)
        view.frame = CGRect(x:0, y:0, width:375, height:680)
        defer { PreviewWeb.dismantleNSView(view, coordinator: loader) }
        let limit = ProcessInfo.processInfo.systemUptime + 12
        repeat {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.025))
            if let failure { throw Problem(failure) }
        } while (!loaded || !passed || view.title != expected) && ProcessInfo.processInfo.systemUptime < limit
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        guard loaded, passed, view.title == expected, view.url?.scheme == "yorunge-preview",
              let host = view.url?.host else {
            throw Problem("Preview expected \(expected), saw \(view.title ?? "nil"), loaded \(loaded)")
        }
        return host
    }
}
