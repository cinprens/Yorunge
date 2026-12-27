import Foundation

@main @MainActor struct ToolSessionTests {
    private static let target=UnslothTarget(address:"http://127.0.0.1:8888/v1",model:"synthetic/Qwen-LocalTools")

    private static func wait(_ s:Studio, until ready:()->Bool) async throws {
        for _ in 0..<400 {
            if ready() {return}
            if !s.active {break}
            try await Task.sleep(for:.milliseconds(15))
        }
        throw Problem("Yerel araç testi tamamlanamadı. \(s.phase) \(s.note) \(s.thread.messages.last?.problem ?? "")")
    }

    private static func checkRun(_ request:ToolRequest?, _ expected:LocalTool, input:String,
                                 result:String?=nil, line:UInt = #line) {
        guard let request,case .run(let tool,let argument,let calculation)=request.destination else {
            fatalError("Expected a tool presentation",line:line)
        }
        precondition(expected == tool && argument == input && calculation?.result == result,line:line)
    }

    private static func offline(_ s:Studio,root:URL,body:Data) throws -> LocalTool {
        precondition(!s.ready && !s.active && s.unslothProfile == nil)
        let calculator=s.localTools.calculator
        s.thread.draft="1250’nin %18’i kaç?"
        precondition(s.pendingTool?.hint.contains("225") == true)
        s.send()
        checkRun(s.toolRequest,calculator,input:"1250*18%",result:"225")
        let first=s.toolRequest!.id
        s.thread.draft="hesap makinesini aç"
        s.send()
        checkRun(s.toolRequest,calculator,input:"")
        precondition(s.toolRequest!.id != first)
        s.thread.draft="/calc 7*8"
        s.send()
        checkRun(s.toolRequest,calculator,input:"7*8",result:"56")
        s.thread.draft="/araçlar"
        s.send()
        guard case .catalog("")=s.toolRequest?.destination else {fatalError("Missing catalog")}
        s.thread.draft="/bilinmeyen"
        s.send()
        guard case .catalog(let warning)=s.toolRequest?.destination else {fatalError("Missing local warning")}
        precondition(!warning.isEmpty && s.thread.draft=="/bilinmeyen" && !s.note.isEmpty)
        s.thread.draft="Hesap makinesi uygulaması oluştur."
        precondition(s.pendingTool == nil)
        s.thread.draft=""

        // Simulate the preview menu and tool window events without loading WebKit.
        let path="PRIVATE_PAGE.html"
        s.offerTool(root:root,path:path)
        guard case .edit(nil,root,path)=s.toolRequest?.destination else {fatalError("Unexpected add request")}
        let currency=try s.localTools.save(id:nil,name:"Döviz Çevirici",aliases:["kur","sadece-yerel"],
                                           root:root,path:path,purpose:"Para birimlerini dönüştürür.")
        s.offerTool(root:root,path:path)
        guard case .edit(currency,root,path)=s.toolRequest?.destination else {fatalError("Unexpected edit request")}
        s.thread.draft="/kur 15 USD"
        s.send()
        checkRun(s.toolRequest,currency,input:"15 USD")
        let page=try ToolPage.load(currency,calculatorProject:nil)
        precondition(page?.root==root && page?.path==path && page?.data==body)
        let native=try ToolPage.load(calculator,calculatorProject:nil)
        precondition(native == nil)
        s.projects=[ChatProject(name:"Hesap Makinesi",root:root)]
        let linked=try ToolPage.load(calculator,calculatorProject:s.calculatorProject)
        precondition(linked?.path=="hesap_makinesi.html" && linked?.data==body)
        s.projects.append(ChatProject(name:"Hesap Makinası",root:root))
        precondition(s.calculatorProject==nil)
        s.toolRequest=nil
        precondition(!s.ready && !s.active && !s.showConsent && s.settingsPage==nil)
        precondition(s.thread.messages.isEmpty && s.thread.draft.isEmpty && s.performance.samples.isEmpty)
        return currency
    }

    private static func catalog(_ tools:LocalTools, currency:LocalTool) {
        let offer=ToolCatalog(entries:tools.items)
        let event:[String:Any]=["type":"local_tool","toolID":"t2","input":"Türkçe ₺"]
        checkRun(offer.selection(event,current:tools),currency,input:"Türkçe ₺")
        for patch in [["toolID":"t3"],["toolID":currency.id.uuidString],["type":"text"],
                      ["path":"index.html"],["input":"a\nb"],["input":"x\u{200B}y"],
                      ["input":String(repeating:"ç",count:513)]] {
            let malformed=event.merging(patch){_,new in new}
            precondition(offer.selection(malformed,current:tools)==nil)
        }
        precondition(offer.selection(event,current:LocalTools())==nil)
    }

    private static func agent(_ s:Studio,currency:LocalTool,root:URL) async throws {
        s.applyUnslothProfile(target)
        s.change(.unsloth)
        s.version="test"
        precondition(s.ready && s.evrenAgentMode && s.needsConsent)
        s.thread.draft="Yabancı parayı çevirmek istiyorum."
        s.send()
        precondition(s.showConsent && !s.active && s.thread.messages.isEmpty && s.toolRequest==nil)
        s.showConsent=false
        s.send(confirm:true)
        try await wait(s){!s.active}
        precondition(s.thread.messages.last?.problem.isEmpty==true)
        checkRun(s.toolRequest,currency,input:"15 USD_PRIVATE_INPUT")
        precondition(s.thread.messages.last?.body==s.toolRequest?.announcement)
        s.rememberUnsloth()
        precondition(s.remembersUnsloth)
        try s.localTools.save(id:currency.id,name:currency.name,aliases:currency.aliases,root:root,
                              path:currency.path,purpose:"Farklı bir amaç")
        precondition(s.needsConsent && !s.remembersUnsloth)
        try s.localTools.save(id:currency.id,name:currency.name,aliases:currency.aliases,root:root,
                              path:currency.path,purpose:currency.purpose)
        precondition(s.remembersUnsloth)

        func start(_ message:String) {
            s.toolRequest=nil
            s.thread.draft=message
            precondition(s.pendingTool == nil)
            s.send(confirm:true)
            precondition(s.active && s.toolRequest==nil)
        }
        start("Yedi kutuda sekizer kalem var. Toplamı bul.")
        try await wait(s){!s.active}
        checkRun(s.toolRequest,s.localTools.calculator,input:"7*8",result:"56")
        precondition(s.thread.messages.last?.body=="Hesap Makinesi · 7×8 = 56")
        start("Metin örneğini göster.")
        try await wait(s){!s.active}
        precondition(s.toolRequest==nil && s.thread.messages.last?.body.contains("\"local_tool\"")==true)
        for message in ["Yol eklenmiş çağrı.","İkinci tur.","Tekrarlanan seçim."] {
            start(message)
            try await wait(s){!s.active}
            precondition(s.toolRequest==nil && !s.note.isEmpty && s.thread.messages.last?.problem.isEmpty==false)
        }
        start("Seçimden sonra durdur.")
        try await wait(s){s.phase=="Yerel araç hazırlanıyor"}
        precondition(s.toolRequest==nil)
        s.stop()
        precondition(!s.active && s.toolRequest==nil)

        // Change only the local path. The wire metadata and consent are the
        // same, but an old selection must not invoke the replacement page.
        func replace(_ path:String) throws {
            try s.localTools.save(id:currency.id,name:currency.name,aliases:currency.aliases,
                                  root:root,path:path,purpose:currency.purpose)
            precondition(!s.needsConsent)
        }
        start("Eski araç.")
        try replace("other.html")
        try await wait(s){!s.active}
        precondition(s.toolRequest==nil && !s.note.isEmpty)
        start("Seçimden sonra değiştir.")
        try await wait(s){s.phase=="Yerel araç hazırlanıyor"}
        try replace(currency.path)
        try await wait(s){!s.active}
        precondition(s.toolRequest==nil && s.thread.messages.last?.problem.isEmpty==false)
        precondition(s.thread.messages.last?.body.isEmpty==true)
    }

    static func main() async throws {
        let source=URL(fileURLWithPath:#filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/ToolWorker.py")
        guard let fixture=Bundle.main.url(forResource:"evren_agent",withExtension:"py"),
              try Data(contentsOf:fixture)==Data(contentsOf:source),
              Bundle.main.url(forAuxiliaryExecutable:"yorunge-unsloth")==nil else {
            fatalError("Use the isolated local tool fixture")
        }
        let suite="local.yorunge.tool-session.tests."+UUID().uuidString
        let defaults=UserDefaults(suiteName:suite)!
        defer {defaults.removePersistentDomain(forName:suite)}
        let fm=FileManager.default
        let root=fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:root,withIntermediateDirectories:false)
        defer {try? fm.removeItem(at:root)}
        let body=Data("<html><title>LOCAL_HTML_BODY</title></html>".utf8)
        for name in ["PRIVATE_PAGE.html","other.html","hesap_makinesi.html"] {
            try body.write(to:root.appendingPathComponent(name))
        }
        func studio()->Studio {
            Studio(index:SemanticIndex(embed:{_ in fatalError("Unexpected retrieval")}),consentDefaults:defaults)
        }
        let currency=try offline(studio(),root:root,body:body)
        let restored=studio()
        defer {if restored.active {restored.stop()}}
        precondition(restored.localTools.items==[restored.localTools.calculator,currency] && restored.toolRequest==nil)
        catalog(restored.localTools,currency:currency)
        try await agent(restored,currency:currency,root:root)
        print("OK local tool shortcuts, preview events, scoped agent catalog, verified results and stale selections")
        if CommandLine.arguments.count>1 {
            let session=studio()
            session.localTools=LocalTools(defaults:defaults,manifest:URL(fileURLWithPath:CommandLine.arguments[1]))
            let drop=session.localTools.items.first{$0.path=="oyun-drop.html"}!
            session.thread.draft="Drop 0,05 2000"
            session.send()
            checkRun(session.toolRequest,drop,input:"0,05|2000")
            precondition(session.thread.messages.isEmpty && !session.active)
            let frames=session.localTools.items.first{$0.path=="std-kare.html"}!
            session.thread.draft="13 saniye 24 fps kaç kare?"
            session.send()
            checkRun(session.toolRequest,frames,input:"13|24")
            precondition(session.thread.messages.isEmpty && !session.active)
            session.toolRequest=nil
            session.applyUnslothProfile(target)
            session.change(.unsloth)
            session.version="test"
            session.thread.draft="Bir eşya için yüzde 0,05 drop şansım var, 2000 denemede ihtimal nedir?"
            precondition(session.pendingTool==nil)
            session.send(confirm:true)
            try await wait(session){!session.active}
            checkRun(session.toolRequest,drop,input:"0,05|2000")
            precondition(session.thread.messages.last?.body=="Drop olasılığı aracını çağırdım.")
            print("OK bundled tool · direct chat shortcut and dynamic synthetic agent selection")
        }
    }
}
