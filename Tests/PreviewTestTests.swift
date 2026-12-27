import AppKit
import ImageIO
import WebKit

/// A local project fixture, without user data, the CLI, a window or a model.
@main @MainActor struct PreviewTestTests {
    static let path = "deneme/index.html"
    static let html = #"""
    <!doctype html><meta charset="utf-8"><style>
    button { height:40px; min-width:80px }
    </style><body>
    <button id="play" onclick="document.title='hit';document.getElementById('points').textContent='3'">Başlat</button>
    <button aria-label="Yıldızı yakala" onclick="document.getElementById('points').textContent='4'">★</button>
    <button hidden onclick="document.title='wrong'">Başlat</button>
    <button disabled>İptal</button>
    <button>Çift</button><button>Çift</button>
    <div>15</div><div id="points">0</div>
    <div hidden>gizli</div><div style="opacity:0">saydam</div>
    <div style="position:absolute;left:-1000px">dışarıda</div>
    <div style="position:relative">kapalı<div style="position:absolute;inset:0;background:red"></div></div>
    <p>Deneme projesi</p>
    <script>
      document.title = 'fixture';
      window.HTMLElement.prototype.click = () => { document.title = 'wrong'; };
      document.querySelectorAll = () => [];
      document.createTreeWalker = () => { throw 'do not share this'; };
    </script>
    """#

    static func main() throws {
        _ = NSApplication.shared.setActivationPolicy(.prohibited)
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("PreviewTest-" + UUID().uuidString)
        try fm.createDirectory(at: root.appendingPathComponent("deneme"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try Data(html.utf8).write(to: root.appendingPathComponent(path))
        let page = try PreviewFiles.read(root: root, path: path)
        let json = #"""
        {"path":"deneme/index.html","steps":[
          {"action":"expect","text":"Deneme projesi"},
          {"action":"click","text":"Başlat"},
          {"action":"expect","text":"3"},
          {"action":"click","text":"Yıldızı yakala"},
          {"action":"wait","seconds":1},
          {"action":"expect","text":"4"}]}
        """#
        func decode(_ raw: String) throws -> PreviewTest {
            try JSONDecoder().decode(PreviewTest.self, from: Data(raw.utf8))
        }
        let full = try decode(json)
        let roundTrip = try JSONDecoder().decode(PreviewTest.self, from: JSONEncoder().encode(full))
        precondition(full == roundTrip && full.steps.first?.title.contains("Deneme projesi") == true)
        for bad in [
            json.replacingOccurrences(of:path,with:"../other.html"),
            json.replacingOccurrences(of:path,with:"file:///x.html"),
            json.replacingOccurrences(of:path,with:"demo.py"),
            json.replacingOccurrences(of:"Başlat",with:" "),
            json.replacingOccurrences(of:"Başlat",with:String(repeating:"x", count:101)),
            json.replacingOccurrences(of:"click",with:"eval"),
            json.replacingOccurrences(of:"expect",with:"click"),
            json.replacingOccurrences(of:#""seconds":1"#,with:#""seconds":18.2"#),
            json.replacingOccurrences(of:#""seconds":1"#,with:#""seconds":true"#),
            json.replacingOccurrences(of:#""seconds":1"#,with:#""seconds":0"#),
            json.replacingOccurrences(of:#""seconds":1"#,with:#""seconds":2,"text":null"#),
            json.replacingOccurrences(of:#""text":"3""#,with:#""text":"3","selector":"button""#),
            json.replacingOccurrences(of:#""steps":"#,with:#""script":"1","steps":"#)
        ] { precondition((try? decode(bad)) == nil) }
        let expect = try PreviewTest.Step(action:"expect", text:"Deneme projesi")
        let wait = try PreviewTest.Step(action:"wait", seconds:10)
        precondition((try? PreviewTest(path:path, steps:[expect,wait,wait])) == nil)
        precondition((try? PreviewTest(path:path, steps:Array(repeating:expect,count:11))) == nil)
        precondition((try? PreviewTest(path:path, steps:[])) == nil)

        try run(root, page, full, expected:true, steps:[1,2,3,4,5,6], title:"hit")
        for label in ["gizli","saydam","dışarıda","kapalı","1",#"');document.title="wrong"; //"#] {
            let scenario = try PreviewTest(path:path, steps:[.init(action:"expect",text:label)])
            try run(root, page, scenario, expected:false, steps:[1], title:"fixture")
        }
        for label in ["Çift","İptal","#play"] {
            let scenario = try PreviewTest(path:path, steps:[.init(action:"click",text:label),expect])
            try run(root, page, scenario, expected:false, steps:[1], title:"fixture")
        }
        let cancel = try PreviewTest(path:path, steps:[.init(action:"click",text:"Başlat"), expect])
        try run(root, page, cancel, expected:false, steps:[1], title:"fixture", cancelAt:1)
        try run(nil, page, full, expected:false, steps:[], title:nil)
        let wrong = try PreviewTest(path:"other.html",steps:[expect])
        try run(root, page, wrong, expected:false, steps:[], title:nil)
        print("OK preview scenarios, schema, real WebKit clicks, assertions, isolation, visibility, cancellation and scope")
        try visualScenarios(root)
    }

    static func visualScenarios(_ root: URL) throws {
        func decode(_ steps: String, flag: String = ",\"visual\":true") throws -> PreviewTest {
            let json = "{\"path\":\"\(path)\",\"steps\":[\(steps)]\(flag)}"
            return try JSONDecoder().decode(PreviewTest.self, from: Data(json.utf8))
        }
        let observe = #"{"action":"observe"}"#
        let expect = #"{"action":"expect","text":"Kazandın"}"#
        let tap = #"{"action":"tap","x":750,"y":250}"#
        let key = #"{"action":"key","text":"ArrowRight"}"#
        for step in [observe, tap, key] {
            for flag in ["",",\"visual\":false",",\"visual\":0",",\"visual\":null",",\"visual\":\"true\""] {
                precondition((try? decode(step+","+expect, flag:flag)) == nil)
            }
        }
        for step in [#"{"action":"observe","x":2}"#, #"{"action":"observe","seconds":null}"#,
                     #"{"action":"key","text":"Tab"}"#, #"{"action":"key","text":"q"}"#,
                     #"{"action":"key","text":"ArrowLeft","meta":true}"#, #"{"action":"tap","x":500}"#,
                     #"{"action":"tap","x":500,"y":1001}"#, #"{"action":"tap","x":-1,"y":0}"#,
                     #"{"action":"tap","x":true,"y":700}"#, #"{"action":"tap","x":125.5,"y":700}"#,
                     #"{"action":"tap","x":500,"y":700,"text":"test"}"#, #"{"action":"tap","x":null,"y":500}"#] {
            precondition((try? decode(step)) == nil)
        }
        for name in ["ArrowUp","ArrowDown","ArrowLeft","ArrowRight","Enter","Space","a","d","w","s"] {
            _ = try PreviewTest.Step(action:"key",text:name)
        }
        let test = try decode([observe,tap,key,expect].joined(separator:","))
        let roundTrip = try JSONDecoder().decode(PreviewTest.self, from: JSONEncoder().encode(test))
        precondition(test.visual && test == roundTrip && test.steps[1].title.contains("%75"))
        let game = Data(#"""
        <!doctype html><meta charset="utf-8"><title>ready</title>
        <style>body{margin:0}canvas{position:absolute;inset:0;width:100%;height:100%}strong{position:relative}</style>
        <body><canvas width="600" height="1200" tabindex="0"></canvas><strong>Başla</strong><script>
          const canvas = document.querySelector('canvas');
          const ctx = canvas.getContext('2d');
          ctx.fillStyle = '#f00'; ctx.fillRect(0,0,600,1200);
          ctx.fillStyle = '#fff'; ctx.fillRect(420,240,60,120);
          let pressed = false, clicked = false, time = 0;
          canvas.addEventListener('pointerdown', e => {pressed = e.pointerType==='mouse' && e.buttons===1});
          canvas.addEventListener('click', e => {
            if (pressed && Math.abs(e.clientX/innerWidth - 0.75)<0.02 && Math.abs(e.clientY/innerHeight - 0.25)<0.02) {
              clicked = true; document.title = 'hit';
              ctx.fillStyle = '#00f'; ctx.fillRect(0,0,600,1200);
            }
          });
          document.addEventListener('keydown', e => {
            if (clicked && e.code==='ArrowRight' && e.key==='ArrowRight' && !e.metaKey) time = performance.now();
          });
          window.addEventListener('keyup', e => {
            if (time && performance.now() - time >= 90 && e.key==='ArrowRight') {
              document.title='won'; document.querySelector('strong').textContent='Kazandın';
            }
          });
          document.elementFromPoint = () => null;
          window.KeyboardEvent = null;
        </script>
        """#.utf8)
        try run(root,game,test,expected:true,steps:[1,2,3,4],title:"won",frameCount:2)
        try run(root,game,decode(tap+","+expect),expected:false,steps:[1,2],title:"hit",frameCount:2)
        try run(root,game,decode(observe),expected:true,steps:[1],title:"ready",frameCount:2)
        try run(root,game,test,expected:false,steps:[1],title:"ready",cancelAt:1)
        try run(nil,game,test,expected:false,steps:[],title:nil)
        print("OK visual preview schema, scoped taps, held keys, before and after JPEG pixels, failures and cancellation")
    }

    static func run(_ root: URL?, _ page: Data, _ test: PreviewTest,
                    expected: Bool, steps: [Int], title: String?, cancelAt: Int? = nil,
                    frameCount: Int = 0) throws {
        var progress = [Int](), results = [(Bool, String)]()
        var frames = [Data]()
        let content = PreviewWeb(root:root,path:path,html:page,test:test,
                                 onStep: { progress.append($0) },
                                 onFrames: { precondition(results.isEmpty && frames.isEmpty && !$0.isEmpty); frames = $0 },
                                 onResult: { results.append(($0,$1)) },
                                 onState: { _ in })
        let loader = content.makeCoordinator()
        let view = content.makeView(loader:loader)
        view.frame = test.visual ? CGRect(x:0,y:0,width:600,height:1200) : CGRect(x:0,y:0,width:375,height:680)
        let end = ProcessInfo.processInfo.systemUptime + 10
        while results.isEmpty && ProcessInfo.processInfo.systemUptime < end {
            RunLoop.main.run(until: Date(timeIntervalSinceNow:0.02))
            if let cancelAt, progress.last == cancelAt {
                loader.checkPermission(nil)
                RunLoop.main.run(until: Date(timeIntervalSinceNow:0.3))
            } else {
                loader.checkPermission(test)
            }
        }
        let actualTitle = view.title
        PreviewWeb.dismantleNSView(view, coordinator:loader)
        RunLoop.main.run(until: Date(timeIntervalSinceNow:0.06))
        guard results.count == 1, results.first?.0 == expected, progress == steps, frames.count == frameCount,
              !results[0].1.contains("Deneme projesi"), !results[0].1.contains("do not share this"),
              (actualTitle ?? "") == (title ?? "") else {
            throw Problem("Unexpected preview verdict \(results) with \(progress), \(frames.count) frames and title \(actualTitle ?? "nil")")
        }
        if test.visual && expected && !test.steps.contains(where: {$0.action=="expect"}) {
            precondition(results[0].1.contains("henüz doğrulanmadı"))
        }
        for (index,bytes) in frames.enumerated() {
            guard bytes.count <= 400*1024, bytes.starts(with:[0xff,0xd8]), bytes.suffix(2)==Data([0xff,0xd9]),
                  let source = CGImageSourceCreateWithData(bytes as CFData,nil),
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString:Any],
                  properties[kCGImagePropertyGPSDictionary] == nil, properties[kCGImagePropertyTIFFDictionary] == nil,
                  let bitmap = NSBitmapImageRep(data:bytes), (1...1000).contains(bitmap.pixelsHigh),
                  abs(bitmap.pixelsWide*2 - bitmap.pixelsHigh) <= 2,
                  let color = bitmap.colorAt(x:bitmap.pixelsWide/2,y:bitmap.pixelsHigh/2)?.usingColorSpace(.sRGB) else {
                throw Problem("Invalid visual test JPEG")
            }
            let red = index == 0 || title == "ready"
            guard red ? color.redComponent > 0.9 && color.blueComponent < 0.1
                      : color.blueComponent > 0.9 && color.redComponent < 0.1 else {
                throw Problem("Unexpected center color in frame \(index): \(color)")
            }
        }
    }
}
