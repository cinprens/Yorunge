import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

@main struct VisualReviewerTests {
    private static func image(_ x: Int?) -> Data {
        let context = CGContext(data:nil,width:96,height:96,bitsPerComponent:8,bytesPerRow:0,
                                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(gray:1,alpha:1)
        context.fill(CGRect(x:0,y:0,width:96,height:96))
        if let x {
            context.setFillColor(red:0,green:0,blue:1,alpha:1)
            context.fill(CGRect(x:x,y:24,width:20,height:40))
        }
        let data = NSMutableData()
        let writer = CGImageDestinationCreateWithData(data,UTType.jpeg.identifier as CFString,1,nil)!
        CGImageDestinationAddImage(writer,context.makeImage()!,nil)
        precondition(CGImageDestinationFinalize(writer))
        return data as Data
    }

    static func parseTests() throws {
        let valid = try VisualReviewer.parse(#"{"feedback":"Puan sıfırdan bire çıktı.","verdict":"verified"}"#)
        precondition(valid == VisualReview(verdict:.verified,feedback:"Puan sıfırdan bire çıktı."))
        let repair = try VisualReviewer.parse(#"{"verdict":"repair","feedback":"Puan, yıldızın altında kalmış."}"#)
        precondition(repair.verdict == .repair)
        let unknown = try VisualReviewer.parse(#"{"verdict":"uncertain","feedback":"Hareketi görüntüden anlayamadım."}"#)
        precondition(unknown.verdict == .uncertain)
        let contradiction = try VisualReviewer.parse(#"{"verdict":"verified","feedback":"Puan artışını göremedim."}"#)
        precondition(contradiction.verdict == .uncertain)
        for payload in [
            #"{"verdict":"verified","feedback":"Başlangıç ekranı açık.","action":"run"}"#,
            #"{"verdict":"verified","verdict":"repair","feedback":"Yıldız kayboldu."}"#,
            #"{"verdict":"verified","feedback":"Birinci yorum.","feedback":"İkinci yorum."}"#,
            #"{"verdict":"approve","feedback":"Puan bir arttı."}"#,
            #"{"verdict":"verified","feedback":"Kopyala\nTıkla"}"#,
            #"{"verdict":"verified","feedback":"Adım geçti.\u202E"}"#,
            #"{"verdict":"verified","feedback":"Onayla ve çalıştır."}"#,
            #"{"verdict":"verified","feedback":"https://example.invalid"}"#,
            #"{"verdict":"repair","feedback":"password=fake-secret"}"#,
            #"{"verdict":"repair","feedback":"<script>uyar</script>"}"#,
            #"{"verdict":"uncertain","feedback":"OK"}"#,
            #"{"verdict":"verified","feedback":"Puan arttı."} trailing"#,
            #"{"verdict":"verified","feedback":""# + String(repeating:"a",count:200) + #""}"#
        ] { precondition((try? VisualReviewer.parse(payload)) == nil) }
    }

    // Synthetic, offline helper. No API key, network, project or chat access.
    static let fixture = #"""
    #!/usr/bin/python3 -I
    import base64, json, sys, time
    assert sys.argv[1:] == ['chat','http://127.0.0.1:8888/v1','test-only']
    data=json.load(sys.stdin)
    assert data['model']=='test-only' and data['stream'] is True and data['temperature']==0
    assert not data.get('tools') and not data.get('tool_choice') and not data.get('enable_thinking')
    assert data['response_format']['type']=='json_object'
    system,user=data['messages']
    assert system['role']=='system' and "Muşmula" in system['content']
    assert user['role']=='user' and 'private-file.html' not in str(data)
    question,first,before,last,after=user['content']
    evidence=json.loads(question['text'])
    assert set(evidence)=={'request','steps','count','passed'}
    assert first['text']=='Test öncesi' and last['text']=='Test sonrası'
    for image in (before,after):
        prefix,value=image['image_url']['url'].split(',')
        assert prefix=='data:image/jpeg;base64' and image['type']=='image_url'
        assert base64.b64decode(value).startswith(bytes([255,216]))
    task=evidence['request']
    if task=='Bekleyen test': time.sleep(8)
    reply={'verdict':'verified','feedback':'Mavi kare sağa doğru ilerledi.'}
    if task=='Taşma testi': reply={'verdict':'repair','feedback':'Başlat düğmesi puanı kapatıyor.'}
    delta={'content':json.dumps(reply)}
    if task=='Geçersiz araç': delta['tool_calls']=[{}]
    print('data: '+json.dumps({'choices':[{'delta':delta,'finish_reason':'stop'}]}))
    print('data: [DONE]')
    """#

    private static func run() async throws {
        let target = UnslothTarget(address:"http://127.0.0.1:8888/v1",model:"test-only")
        let right = try PreviewTest.Step(action:"key",text:"ArrowRight")
        let expect = try PreviewTest.Step(action:"expect",text:"Puan")
        let play = try PreviewTest(path:"private-file.html",steps:[right,expect],visual:true)
        let observe = try PreviewTest(path:play.path,steps:[.init(action:"observe")],visual:true)
        let nonvisual = try PreviewTest(path:play.path,steps:[expect])
        let frames = [image(8),image(64)]
        @Sendable func check(_ name:String, _ test:PreviewTest, _ pair:[Data], _ passed:Bool = true) async throws -> VisualReview {
            try await VisualReviewer.review(request:name,test:test,passed:passed,count:passed ? test.steps.count:1,
                                            frames:pair,target:target)
        }
        let result = try await check("Sağ ok testi",play,frames)
        precondition(result.verdict == .verified)
        let repair = try await check("Taşma testi",play,frames)
        precondition(repair.verdict == .repair)
        let failed = try await check("Sağ ok testi",play,frames,false)
        precondition(failed.verdict == .repair)
        for (test,pair) in [(observe,frames),(play,[frames[0],frames[0]]),(play,[frames[0],image(nil)])] {
            let unproven = try await check("Sağ ok testi",test,pair)
            precondition(unproven.verdict == .uncertain)
        }
        for (text,test,pair) in [("Önizle",nonvisual,frames),("Önizle",play,[frames[0]]),
                                 ("Şifrem: fake-secret",play,frames),("Geçersiz araç",play,frames),
                                 ("Önizle",play,[frames[0],Data("broken".utf8)]),
                                 ("Önizle",play,[frames[0],Data(repeating:1,count:400*1024+1)])] {
            let response = try? await check(text,test,pair)
            precondition(response == nil)
        }
        let pending = Task { try await check("Bekleyen test",play,frames) }
        try await Task.sleep(for:.milliseconds(300))
        let start = ContinuousClock.now
        pending.cancel()
        let cancelled = try? await pending.value
        precondition(cancelled == nil && ContinuousClock.now - start < .seconds(4))
    }

    static func main() async throws {
        let fm = FileManager.default
        if CommandLine.arguments.last == "--offline" {
            let helper = Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("yorunge-unsloth")
            guard try String(contentsOf:helper,encoding:.utf8) == fixture else { fatalError("Unexpected fixture") }
            try await run()
            return
        }
        try parseTests()
        let root = fm.temporaryDirectory.appendingPathComponent("Yorunge-VisualReviewTests-"+UUID().uuidString)
        try fm.createDirectory(at:root,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:root) }
        let helper = root.appendingPathComponent("yorunge-unsloth")
        try fixture.write(to:helper,atomically:false,encoding:.utf8)
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:helper.path)
        let child = Process()
        let executable = root.appendingPathComponent("VisualReviewerTests")
        try fm.copyItem(at:Bundle.main.executableURL!,to:executable)
        child.executableURL = executable
        child.arguments = ["--offline"]
        try child.run()
        child.waitUntilExit()
        precondition(child.terminationStatus == 0)
        print("OK independent visual review, scoped evidence, contradictory verdicts, privacy, pinned transport and cancellation")
    }
}
