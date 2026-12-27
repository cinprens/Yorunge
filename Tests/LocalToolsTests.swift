import Foundation

@main struct LocalToolsTests {
    private static func reject(_ attempt:() throws -> Void, line:UInt = #line) {
        do {try attempt(); fatalError("Unexpected local tool registration or read",line:line)}
        catch {}
    }

    static func main() throws {
        let suite = "local.yorunge.tools.tests."+UUID().uuidString
        let settings = UserDefaults(suiteName:suite)!
        defer {settings.removePersistentDomain(forName:suite)}
        let fm = FileManager.default
        let source=URL(fileURLWithPath:#filePath).absoluteURL.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Projeler/Metin Ölçer/index.html")
        var toolsWithSample=LocalTools(defaults:settings,sample:source)
        precondition(toolsWithSample.items.count==2)
        let sample=toolsWithSample.items[1]
        let data=try LocalTools.read(sample)
        precondition(String(decoding:data,as:UTF8.self).contains("window.yorungeInput"))
        precondition(toolsWithSample.resolve("Metin Ölçer aç") == .open(sample,""))
        toolsWithSample.remove(sample.id)
        precondition(LocalTools(defaults:settings,sample:source).items.count==1)
        let base = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString,isDirectory:true)
        let root = base.appendingPathComponent("Yerel Araçlar",isDirectory:true)
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        defer {try? fm.removeItem(at:base)}
        let page = "örnekler/Döviz kuru.HTM"
        let content = Data("<html><p>LOCAL_TOOL_HTML_BODY</p></html>".utf8)
        func write(_ path:String,_ data:Data) throws {
            let url = root.appendingPathComponent(path)
            try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            try data.write(to:url)
        }
        try write(page,content)
        try write("index.html",content)
        var store = LocalTools(defaults:settings)
        let calculator = store.calculator
        precondition(store.items == [calculator] && calculator.calculator)
        precondition(calculator.name == "Hesap Makinesi" && calculator.root == nil && calculator.path.isEmpty)
        precondition(calculator.purpose.contains("yüzde") && calculator.purpose.utf8.count < 240)
        precondition(store.catalog(for:"Kur getir") == [calculator])
        precondition(LocalTools().calculator.id == calculator.id)
        reject {_ = try LocalTools.read(calculator)}
        func match(_ prompts:[String],_ expected:LocalToolMatch, line:UInt = #line) {
            for text in prompts {
                let got = store.resolve(text)
                precondition(got == expected,"\(text) -> \(got)",line:line)
            }
        }
        match(["hesap makinesini aç","HESAP MAKİNASI LAZIM","hesap makinası lazım",
               "hesap makinasini ac","Hesap Makinesi","bana hesap makinesini getir",
               "Lütfen hesabı aç!","HESAP","/hesap","/hesapla","/CALCULATOR","/araç hesap makinesi",
               "/arac calc","Hesap makinesini açar mısın?","  hesap    makinası  "],.open(calculator,""))
        match(["/calc 12+3","/ARAÇ HESAP MAKİNESİ   12+3 ","/hesapla 12+3"],.open(calculator,"12+3"))
        match(["hesap makinesi yap","hesap makinesini aç ve kodu düzenle","hesapla 15 dolar",
               "hesap makinesi neden bozuk?","bu hesap makinesi lazım mı","bana hesap makinesi oluştur",
               "hesap makinesini açma","hesap makinesini açabilir misin ve ardından test et?",
               "hesap makinesini aç\nsonra kapat","şimdi /calc 2+2","hesap makinesi uygulaması istiyorum",
               "/Users/me/index.html aç","/tmp","/bin/sh","/Users","/private/tmp/ornek","/calc/app",
               "/my.txt","/ 3","// yorum","/",""],.none)
        for request in ["/araç olmayan giriş","/arac xyz","/araç","/bilinmeyen","/abc-def 12","/kur 15 USD"] {
            match([request],.unknown(request))
        }

        let currency = try store.save(id:nil,name:"  Döviz   Kuru  ",aliases:["Kur","döviz","KUR",""],root:root,path:page,
                                      purpose:"  Para birimleri arasında dönüşüm.  ")
        precondition(currency.purpose == "Para birimleri arasında dönüşüm.")
        precondition(LocalTools(defaults:settings).items == [calculator,currency])
        precondition(!currency.calculator && currency.name == "Döviz Kuru" && currency.aliases == ["Kur","döviz"])
        let raw = try LocalTools.read(currency)
        precondition(raw == content)
        match(["KUR","doviz kuru","DÖVİZ KURU","Döviz kurunu aç","bana kuru getir",
               "bana Döviz’i getir","/kur","/arac Döviz Kuru","Döviz Kuru lazım"],.open(currency,""))
        match(["/kur 15 USD","/DÖVİZ KURU 15 USD","/araç kur 15 USD","/arac döviz kuru 15 USD"],.open(currency,"15 USD"))
        match(["/kur  Şu  Türkçe: ₺12,50\nUSD "],.open(currency,"Şu  Türkçe: ₺12,50\nUSD"))
        match(["kur hakkında bilgi ver","döviz kuru hesapla","döviz kurunu düzelt","Kur 15 USD"],.none)
        let extended = try store.save(id:nil,name:"Kur Tablosu",aliases:["çizelge"],root:root,path:"index.html")
        match(["/kur tablosu 15 USD","/Çizelge 15 USD"],.open(extended,"15 USD"))
        match(["/kur\nTablosu"],.open(currency,"Tablosu"))
        match(["çizelgeyi aç","bana çizelge getir"],.open(extended,""))
        for name in ["KUR","DoViZ kuru","CALC","HESAP MAKİNASI","çizelge","araç","araclar","tools",
                     "araçlarım","araçları aç","","   ","/bozuk","sa\u{202E}ğ","iki\nsatır"] {
            reject {_ = try store.save(id:nil,name:name,aliases:[],root:root,path:page)}
        }
        reject {_ = try store.save(id:currency.id,name:"Yeni ad",aliases:["TABLO","çizelge"],root:root,path:page)}
        reject {_ = try store.save(id:UUID(),name:"Yeni",aliases:[],root:root,path:page)}
        let label = String(repeating:"ş",count:40) // 80 UTF-8 bytes.
        let purpose = String(repeating:"ö",count:119)+"." // 239 UTF-8 bytes.
        var bounds = LocalTools()
        let valid = try bounds.save(id:nil,name:label,aliases:[String(repeating:"m",count:80)],
                                    root:root,path:page,purpose:purpose)
        precondition(valid.purpose == purpose && valid.name == label)
        reject {_ = try store.save(id:nil,name:label+"a",aliases:[],root:root,path:page)}
        reject {_ = try store.save(id:nil,name:"Süre",aliases:[label+"a"],root:root,path:page)}
        for invalid in [purpose+"!", "İki\nsatır", "Gizli\u{202E}metin", "Satır\u{2028}sonu", "<b>Başlık</b>", "Kod ```"] {
            reject {_ = try store.save(id:extended.id,name:"Süre",aliases:[],root:root,path:page,purpose:invalid)}
        }
        precondition(store.items == [calculator,currency,extended])
        precondition(store.catalog(for:"çizelge") == store.items)

        let custom = try store.save(id:calculator.id,name:"Özel hesap",aliases:["topla"],root:root,path:"index.html")
        precondition(custom.calculator && custom.root == root && store.calculator == custom)
        precondition(custom.purpose == calculator.purpose)
        match(["/calc 3","/topla 3","/araç Hesap Makinesi 3"],.open(custom,"3"))
        precondition(LocalTools(defaults:settings).items == store.items)
        store.remove(calculator.id)
        match(["/topla"],.unknown("/topla"))
        precondition(store.calculator == calculator)
        let updated = try store.save(id:currency.id,name:"Para",aliases:["fiyat"],root:root,path:"index.html")
        store = LocalTools(defaults:settings)
        precondition(store.items == [calculator,updated,extended])
        match(["/kur 15 USD"],.unknown("/kur 15 USD"))
        match(["fiyati aç","parayı aç"],.open(updated,""))
        store.remove(updated.id)
        precondition(store.items == [calculator,extended])
        match(["/kur tablosu"],.open(extended,""))
        match(["/fiyat"],.unknown("/fiyat"))

        // No page-size or discovery limit applies to explicit registrations.
        var collection = LocalTools()
        for i in 1...151 {
            try collection.save(id:nil,name:"Araç \(i)",aliases:["test-\(i)"],root:root,path:page)
            if i == 31 {precondition(collection.catalog(for:"test-31") == collection.items)}
        }
        precondition(collection.items.count == 152)
        precondition(collection.resolve("/test-151") == .open(collection.items[151],""))
        precondition(collection.resolve("/Araç 151 Gir") == .open(collection.items[151],"Gir"))
        precondition(collection.resolve("/araç araç 151") == .open(collection.items[151],""))
        precondition(LocalTools(defaults:settings).items == [calculator,extended])

        // The shortlist uses labels and purpose only. It must never re-route
        // a request, examine file contents or rearrange the saved collection.
        let first = Array(collection.items.prefix(32))
        let note = try collection.save(id:nil,name:"Günlük",aliases:["Defter"],root:root,path:"index.html",
                                       purpose:"Yürüyüş mesafesi ve süre kaydı.")
        let timer = try collection.save(id:nil,name:"Süre",aliases:["Kronometre"],root:root,path:page)
        let second = try collection.save(id:nil,name:"Zaman",aliases:["İkinci süre"],root:root,path:page)
        let saved = collection.items
        precondition(collection.catalog(for:"") == first)
        precondition(collection.catalog(for:"index html") == first)
        precondition(collection.catalog(for:"araç 151")[1] == collection.items[151])
        precondition(collection.catalog(for:"Bana yuruyus icin bir arac lazim")[1] == note)
        precondition(collection.catalog(for:"KRONOMETREYİ başlat")[1] == timer)
        let candidates = collection.catalog(for:"SÜRE, süre!")
        precondition(candidates.count == 32 && Set(candidates.map(\.id)).count == 32)
        precondition(Array(candidates.prefix(4)) == [calculator,timer,second,note])
        precondition(candidates == collection.catalog(for:"sure"))
        precondition(collection.resolve("Yürüyüş mesafesi ve süre kaydı.") == .none)
        precondition(collection.items == saved)
        let edit = try collection.save(id:note.id,name:"Günlük",aliases:[],root:root,path:page,purpose:"Fatura takibi")
        precondition(collection.catalog(for:"yürüyüş") == first)
        precondition(collection.catalog(for:"FATURA")[1] == edit)
        collection.remove(edit.id)
        precondition(collection.catalog(for:"fatura") == first)
        precondition(Array(collection.catalog(for:"süre").prefix(3)) == [calculator,timer,second])

        // Invalid targets and rejected edits never modify the catalog.
        try write("bad.py",content)
        try write("broken.html",Data([0,255]))
        try write("large.htm",Data(repeating:65,count:262145))
        try write("deneme.html",Data("password=fixture".utf8))
        try write(".hidden.html",content)
        try write("build/main.html",content)
        let outside = base.appendingPathComponent("outside.html")
        try content.write(to:outside)
        try fm.createSymbolicLink(at:root.appendingPathComponent("link.htm"),withDestinationURL:outside)
        try fm.linkItem(at:outside,to:root.appendingPathComponent("hard.html"))
        for path in ["bad.py","broken.html","large.htm","deneme.html","build/main.html",".hidden.html",
                     "link.htm","hard.html","../outside.html","./index.html","/index.html","missing.html",""] {
            reject {_ = try store.save(id:extended.id,name:"Geçersiz",aliases:[],root:root,path:path)}
        }
        let link = base.appendingPathComponent("alias",isDirectory:true)
        try fm.createSymbolicLink(at:link,withDestinationURL:root)
        for folder in [link,URL(string:"file://invalid.invalid/example")!,URL(string:"https://invalid.invalid")!] {
            reject {_ = try store.save(id:nil,name:"Uzaktan",aliases:[],root:folder,path:"index.html")}
        }
        try fm.removeItem(at:root.appendingPathComponent("index.html"))
        try fm.createSymbolicLink(at:root.appendingPathComponent("index.html"),withDestinationURL:outside)
        store = LocalTools(defaults:settings)
        precondition(store.items == [calculator,extended])
        match(["Çizelge"],.open(extended,""))
        reject {_ = try LocalTools.read(extended)}
        for value in settings.persistentDomain(forName:suite)?.values ?? [:].values {
            if let data = value as? Data {
                let text = String(decoding:data,as:UTF8.self)
                precondition(!text.contains("LOCAL_TOOL_HTML_BODY") && !text.contains("15 USD"))
            }
        }
        store.remove(extended.id)
        precondition(LocalTools(defaults:settings).items == [calculator])
        let invalid = LocalTool(id:UUID(),name:"Kırık",aliases:["calc"],root:root,path:"index.html")
        let badPath = LocalTool(id:UUID(),name:"Dışarı",aliases:[],root:root,path:"../outside.html")
        settings.set(try JSONEncoder().encode([invalid,badPath,currency,currency]),forKey:"local.yorunge.tools.v1")
        precondition(LocalTools(defaults:settings).items == [calculator,currency])
        settings.set(Data([255]),forKey:"local.yorunge.tools.v1")
        precondition(LocalTools(defaults:settings).items == [calculator])
        print("OK local tools, Turkish routing, slash arguments, bounded catalog, persistence and HTML safety")
    }
}
