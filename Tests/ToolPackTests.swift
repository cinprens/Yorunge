import AppKit
import WebKit

@main @MainActor struct ToolPackTests {
    static func main() throws {
        _=NSApplication.shared.setActivationPolicy(.prohibited)
        let manifest=URL(fileURLWithPath:CommandLine.arguments[1]).standardizedFileURL
        let suite="local.yorunge.tests.pack."+UUID().uuidString
        let defaults=UserDefaults(suiteName:suite)!
        defer {defaults.removePersistentDomain(forName:suite)}
        func restore()->LocalTools {LocalTools(defaults:defaults,manifest:manifest)}
        var tools=restore()
        let entries=tools.items.filter(\.bundled)
        let expected=try JSONDecoder().decode([LocalTool].self,from:Data(contentsOf:manifest))
        precondition(entries.count==expected.count && entries.count>=66)
        precondition(Set(entries.map(\.id)).count==entries.count)
        precondition(Set(entries.compactMap(\.category)).count==4)
        func find(_ path:String)->LocalTool {entries.first{$0.path==path+".html"}!}
        let drop=find("oyun-drop"), kdv=find("gun-kdv"), model=find("std-bellek")
        precondition(tools.resolve("Drop 0,05 2000") == .open(drop,"0,05|2000"))
        precondition(tools.resolve("KDV 1500 20") == .open(kdv,"1500|20"))
        precondition(tools.resolve("Model belleği 35 4,5") == .open(model,"35|4,5"))
        for text in ["drop değerlerini 2000","KDV 300 20 ekle","Drop 0,05 2000 5","KDV 1e3 10","Drop 0,05 |2000"] {
            precondition(tools.resolve(text) == .none,text)
        }
        for (text,tool) in [("Zelstar paketlerim kaça mal olur?",find("oyun-zelstar")),
                            ("JSON verisini düzenle",find("yaz-json")),("KDV ekler misin?",kdv),
                            ("35 milyar parametreli GGUF kaç GB?",model),
                            ("CRETA balık koleksiyonu",find("oyun-creta-koleksiyon")),
                            ("Bu eşyayı 2000 denemede düşürme ihtimalim ne?",drop)] {
            let list=tools.catalog(for:text)
            precondition(list.contains(tool) && list.count<=32 && list.first==tools.calculator,text)
        }
        for item in entries {
            precondition(tools.resolve(item.name) == .open(item,""),item.name)
            precondition(tools.catalog(for:item.name).contains(item),item.name)
        }
        let guide=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Araclar/Rehber.md")
        let rows=try String(contentsOf:guide,encoding:.utf8).components(separatedBy:"\n")
        for item in entries {
            let example=rows.first{$0.hasPrefix("| \(item.name) |")}!.components(separatedBy:"\u{60}")[1]
            guard case .open(let tool,let args)=tools.resolve(example),tool==item,
                  args.isEmpty == (item.numberCount==nil) else {fatalError("Guide · \(example)")}
        }
        tools.toggleFavorite(kdv.id)
        tools.remove(drop.id)
        tools=restore()
        precondition(!tools.items.contains(drop) && tools.favorites.contains(kdv.id))
        tools.restorePack()
        precondition(tools.items.contains(drop) && restore().items.contains(drop))
        precondition(defaults.data(forKey:"local.yorunge.tools.v1")==nil)
        var custom=LocalTools(defaults:defaults)
        let mine=try custom.save(id:nil,name:"KDV Hesabı",aliases:["KDV"],root:kdv.root!,path:kdv.path)
        let next=restore()
        precondition(next.resolve("KDV") == .open(mine,"") && next.items.count==entries.count+2)
        print("OK \(entries.count) tools · routing, discovery, preferences, user name precedence")
        for tool in entries {
            try autoreleasepool {
                let source=try LocalTools.read(tool)
                let example=String(decoding:source,as:UTF8.self)
                try check(tool,html:example)
            }
        }
        print("OK \(entries.count) offline WebKit pages · example, field reset, required fields, narrow layout")
        let checks=[
            ("gun-kdv","1500|20","1.800 TL"),("oyun-drop","0,05|2000","%63,221255"),
            ("std-kare","13 24","312"),("std-kv","32|8|128|32768|2","4 GiB"),
            ("std-kontrast","#000|#fff","21:1"),("std-montaj","5;3,5;6|0,75","00:00:13"),
            ("yaz-harf","ışık|buyuk","IŞIK"),("yaz-json","{\"id\":\"</script><svg onload=alert(1)>\"}|sikistir","{\"id\":\"</script><svg onload=alert(1)>\"}"),
            ("std-aktarma","12|0",""),("gun-kdv","1500|20|5",""),("oyun-drop","-1|2",""),
            ("std-hiz","1.000|10",""),("gun-kdv","1.000|10",""),("std-kare","0,58|25","15"),
            ("std-bitrate","1|1|128|7","7.312 kbps"),("std-bitrate","1|1|7439|7","1 kbps"),
            ("yaz-json","{\"a\":\"b|c\"}|sikistir","{\"a\":\"b|c\"}")
        ]
        for (slug,input,result) in checks {
            let item=find(slug)
            try check(item,html:String(decoding:try LocalTools.read(item),as:UTF8.self),input:input,expected:result)
        }
        print("OK \(checks.count) direct inputs · outputs, untrusted text, invalid values")
    }

    static func check(_ tool:LocalTool,html:String,input:String="",expected:String?=nil) throws {
        let test=expected == nil ? """
          q('#example').click();
          if (!q('.featured pre') || q('.message').textContent) return 'example '+q('.message').textContent;
          if (document.documentElement.scrollWidth>window.innerWidth+1) return 'width';
          q('#clear').click();
          if (q('.featured') || q('.message').textContent) return 'clear';
          q('#run').click();
          return !q('.featured') && q('.message').textContent ? 'pass':'empty input';
        """ : """
          if (q('svg')) return 'unsafe HTML';
          const target=\(String(decoding:try JSONEncoder().encode(expected!),as:UTF8.self));
          if (!target) return q('.message').textContent && !q('.featured') ? 'pass':'invalid input';
          return q('.featured pre')?.textContent===target ? 'pass' : 'value '+q('.featured pre')?.textContent+' '+q('.message').textContent;
        """
        let probe="""
        <script>
        try {
          document.title='test-'+(()=>{
            const q=s=>document.querySelector(s);
            \(test)
          })();
        } catch(e) {document.title='test-error '+e;}
        </script>
        """
        var failure:String?, loaded=false
        let web=PreviewWeb(root:tool.root,path:tool.path,html:Data((html+probe).utf8),
                           standalone:true,toolInput:input) {if let message=$0 {failure=message} else {loaded=true}}
        let loader=web.makeCoordinator()
        let view=web.makeView(loader:loader)
        view.frame=CGRect(x:0,y:0,width:484,height:580)
        defer {PreviewWeb.dismantleNSView(view,coordinator:loader)}
        let deadline=ProcessInfo.processInfo.systemUptime+10
        while (!loaded || view.title?.hasPrefix("test-") != true) && ProcessInfo.processInfo.systemUptime<deadline && failure==nil {
            RunLoop.main.run(until:Date(timeIntervalSinceNow:0.02))
        }
        guard loaded,view.title=="test-pass",view.url?.scheme=="yorunge-preview",failure==nil else {
            throw Problem("\(tool.name) · \(failure ?? view.title ?? "no script")")
        }
    }
}
