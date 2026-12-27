import Foundation

@main struct ToolPhrasesTests {
    static func main() throws {
        func pack(_ id:String, _ name:String, _ aliases:[String], _ count:Int?) -> LocalTool {
            LocalTool(id:UUID(),name:name,aliases:aliases,root:nil,path:id+".html",category:"Paket",numberCount:count)
        }
        let kdv = pack("gun-kdv","KDV Hesabı",["KDV","KDV dahil"],2)
        let drop = pack("oyun-drop","Drop olasılığı",["drop","düşme ihtimali"],2)
        let frame = pack("std-kare","Kare Sayısı",["FPS hesabı","Animasyon planı"],2)
        let video = pack("std-video","Video Boyutu",["Video dosya boyutu"],3)
        let mixed = pack("gun-indirim","İndirim Zinciri",["Ardışık indirim"],nil)
        let custom = LocalTool(id:UUID(),name:"Özel",aliases:["Test"],root:URL(fileURLWithPath:"/tmp"),
                               path:"std-kare.html",numberCount:2)
        var tools = LocalTools()
        func recipe(_ name:String, _ labels:[String], _ a:String, _ b:String) throws -> LocalTool {
            let recipe = FactoryRecipe(id:UUID(),name:name,summary:"Örnek işlem.",labels:labels,code:"return args.join(' ');",
                tests:[.init(input:a,expected:a.replacingOccurrences(of:"|",with:" ")),
                       .init(input:b,expected:b.replacingOccurrences(of:"|",with:" "))])
            return try tools.addFactory(recipe)
        }
        let volume = try recipe("Kutu Hacmi",["En","Boy","Yükseklik"],"1|2|3","3|4|5")
        let boxes = try recipe("Kutu Adedi",["Kutu","Adet"],"2|3","4|5")
        let discount = try recipe("İndirim Hesabı",["Fiyat","Oran"],"100|10","200|30")
        let label = try recipe("Etiket Bas",["Kod","Adet"],"2|3","abc|5")
        let potion = try recipe("Taşıma Kapasitesi İksir Sayısı",["Taşıma kapasitesi","İksir ağırlığı"],"100|12","1037|12")
        let items = tools.items + [kdv,drop,frame,video,mixed,custom]
        var checks = 0
        func check(_ text:String, _ tool:LocalTool, _ args:String, explicit:Bool = true, line:UInt = #line) {
            let expected:LocalToolMatch = .open(tool,args)
            precondition(ToolPhrases.explicit(text,items:items) == (explicit ? expected : .none),text,line:line)
            precondition(ToolPhrases.semantic(text,tool:tool) == expected,text,line:line)
            checks += 2
        }
        func reject(_ text:String, line:UInt = #line) {
            precondition(ToolPhrases.explicit(text,items:items) == .none,text,line:line)
            for item in items {
                precondition(ToolPhrases.semantic(text,tool:item) == .none,"\(text) → \(item.name)",line:line)
            }
            checks += 1+items.count
        }

        check("Kutu hacmini 25 40 50 ile hesapla",volume,"25|40|50")
        check("Bana 25 40 50 için KUTU HACMİNİ hesaplar mısın?",volume,"25|40|50")
        check("KDV 1500 20 hesaplar mısın?",kdv,"1500|20")
        check("  KDV’yi 1500,50  12,5 hesapla lütfen. ",kdv,"1500,50|12,5")
        check("Lütfen bana KDV dahil 800 18 ne kadar?",kdv,"800|18")
        check("KDV 1500 TL %20 hesapla",kdv,"1500|20")
        check("Drop 0,05 2000 kaç?",drop,"0,05|2000")
        check("Drop %0,05 2000 denemede kaç?",drop,"0,05|2000")
        check("Hesapla düşme ihtimali 0.05 2000",drop,"0.05|2000")
        check("FPS hesabını 13 24 bulur musun?",frame,"13|24")
        check("Kare sayısı 13 sn 24 fps kaç yapar?",frame,"13|24")
        check("Video boyutu 180 saniye 12 Mbps 192 kbps hesapla",video,"180|12|192")
        check("7 12 ile kutunun adedini hesapla.",boxes,"7|12",explicit:false)
        check("7 kolide 12 parça toplam kaç eder?",boxes,"7|12")
        check("Her kolide 12 parça var, 7 kolide toplam kaç eder?",boxes,"7|12")
        check("1037 boş yerim var, tanesi 12 ağırlık olan iksirden kaç tane sığar?",potion,"1037|12")
        check("Çantamda 1037 boş yer var, bir iksir 12 ağırlığında, kaç tane sığar?",potion,"1037|12")
        check("Her iksir 12 ağırlığında, 1037 boş yerim var, kaç tane alabilirim?",potion,"1037|12")
        check("1037 kapasitem var, iksir başına 12 ağırlık, kaç tane sığar?",potion,"1037|12")
        check("1037 boş yer var tanesi 12 olan iksirden kaç tane alırım",potion,"1037|12")
        check("Pot başına 0,1 ağırlık, 0,3 kapasitem var, kaç tane alırım?",potion,"0,3|0,1")
        let short = "1037 12 ile iksir sayısını hesapla"
        precondition(ToolPhrases.explicit(short,items:items) == .open(potion,"1037|12"))
        precondition(ToolPhrases.semantic(short,tool:potion) == .none)
        var otherPotion = custom
        otherPotion.aliases = ["İksir Sayısı"]
        precondition(ToolPhrases.explicit(short,items:items+[otherPotion]) == .none)
        otherPotion.aliases = ["Şişedeki İksir Sayısı"]
        precondition(ToolPhrases.explicit(short,items:items+[otherPotion]) == .none)
        check("İksirin tanesi 12 ağırlık, çantamda 1037 boş yer var, kaç pot alırım?",potion,"1037|12")
        check("abi 0,3 kapasiteye 0,1 ağırlığında kaç iksir sığar?",potion,"0,3|0,1")
        check("Ağırlığı 12 olan iksirden çantamda 1037 boş yer var kaç tane alabilirim?",potion,"1037|12")
        check("Taşıma kapasitem 1037, iksir ağırlığı 12 kaç adet alabilirim?",potion,"1037|12")
        check("7 koli var, her birinde 12 parça toplam kaç eder?",boxes,"7|12")
        check("KDV oranı %20, tutar 1500 TL hesapla",kdv,"1500|20")
        check("24 fps 13 saniye kaç kare?",frame,"13|24")
        check("24fps ile 13 saniyelik animasyon kaç kare eder?",frame,"13|24")
        check("%20 KDV dahil 1500 TL kaç olur?",kdv,"1500|20")
        check("2000 denemede %0,05 şansla kart düşme ihtimalim kaç?",drop,"0,05|2000")
        check("Kutunun eni 25, boyu 40, yüksekliği 50 hacmi kaç?",volume,"25|40|50")
        check("Kutu hacmi için yükseklik: 50, en: 25 ve boy: 40 hesapla",volume,"25|40|50")
        check("50 yükseklik 40 boy 25 en kutu hacmi kaç?",volume,"25|40|50")
        check("Boyu 40, eni 25 ve yüksekliği 50 hesaplar mısın?",volume,"25|40|50")
        check("İksir ağırlığı 0,1, taşıma kapasitesi 0,3 hesapla",potion,"0,3|0,1")
        check("İndirim hesabı oran %20 fiyat 1500,50 hesapla",discount,"1500,50|20")
        check("25 40 50 ile kutunun hacmini hesapla",volume,"25|40|50",explicit:false)
        check("Kutunun hacmi aracını açar mısın?",volume,"",explicit:false)
        check("13 saniyelik animasyon 24 fps olursa kaç kare eder?",frame,"13|24")
        check("13 saniye 24 fps kaç kare?",frame,"13|24")
        check("180 saniye 12 Mbps 192 kbps video kaç MB?",video,"180|12|192")
        check("1500 TL'ye %20 indirim ne kadar?",discount,"1500|20",explicit:false)
        check("1500 TL yüzde 20 KDV dahil kaç olur?",kdv,"1500|20")
        check("%0,05 şansla 2000 denemede eşya düşme ihtimalim kaç?",drop,"0,05|2000")
        check("İndirim zinciri aracını aç",mixed,"",explicit:false)
        precondition(ToolPhrases.explicit("13 saniye 24 fps kaç kare?",items:[custom]) == .none)
        precondition(ToolPhrases.explicit("13 saniye 24 fps kaç kare?",items:[frame,frame]) == .none)

        let reversed = try recipe("İksir Çantası",["İksir ağırlığı","Taşıma kapasitesi"],"12|100","12|1037")
        let capacityQuery = "1037 boş yerim var, tanesi 12 ağırlık olan iksirden kaç tane sığar?"
        precondition(ToolPhrases.explicit(capacityQuery,items:[reversed]) == .open(reversed,"12|1037"))
        precondition(ToolPhrases.semantic(capacityQuery,tool:reversed) == .open(reversed,"12|1037"))
        precondition(ToolPhrases.explicit(capacityQuery,items:items+[reversed]) == .none)
        precondition(ToolPhrases.explicit(capacityQuery,items:[boxes,kdv,video,custom]) == .none)
        let sameFields = try recipe("Başka Hacim",["Boy","En","Yükseklik"],"4|5|6","7|8|9")
        precondition(ToolPhrases.explicit("En 25 boy 40 yükseklik 50 hesapla",items:items+[sameFields]) == .none)
        precondition(ToolPhrases.explicit("Kutu hacmi en 25 boy 40 yükseklik 50 hesapla",items:items+[sameFields]) == .open(volume,"25|40|50"))
        precondition(tools.resolve("Kutu Hacmi 1 2 3") == .open(volume,"1|2|3"))
        precondition(tools.resolve("Etiket Bas: ham|3") == .open(label,"ham|3"))
        let other = pack("other","KDVyi",[],2)
        precondition(ToolPhrases.explicit("KDVyi 500 10 hesapla",items:items+[other]) == .none)
        let swapped = try recipe("Etiket İndirimi",["Oran","Fiyat"],"10|100","20|200")
        precondition(ToolPhrases.semantic("1500 TL %20 indirim ne kadar?",tool:swapped) == .none)
        precondition(ToolPhrases.semantic("13 saniye 24 fps kaç kare?",tool:kdv) == .none)
        precondition(ToolPhrases.semantic("13 saniye 24 fps kaç kare?",tool:custom) == .none)

        for text in ["İksirin tanesi 12 ağırlık kaç pot alırım?", "1037 boş yerim var kaç iksir sığar?",
                     "1037 0 ile iksir sayısını hesapla", "1037 12 ile iksir hesapla",
                     "1037 boş yer var tanesi 12 lira olan iksirden kaç tane alırım",
                     "1037 kapasitem var, iksir başına 12 altın, kaç tane sığar?",
                     "1037 boş yerim var, tanesi 0 ağırlık olan iksirden kaç tane sığar?",
                     "1037 boş yerim var, tanesi -12 ağırlık olan iksirden kaç tane sığar?",
                     "1037 boş yerim var, tanesi 12 ağırlık olan iksirden kaç tane sığmaz?",
                     "1037 boş yerim var, tanesi 12 ağırlık olan iksirden kaç tane sığar hesaplama",
                     "1037 boş yerim var, tanesi 12 ağırlık olan oktan kaç tane sığar?",
                     "1037 boş yerim var 12 ağırlığında kaç iksir sığar ve kaç KDV tutar?",
                     "1037 boş yerim var 12 ağırlığında 5 iksir sığar mı?",
                     "1037 boş yerim var 12 ağırlık kaç tane sığar?",
                     "7 kolide -12 parça toplam kaç eder?", "7 kolide 12,5 parça toplam kaç eder?",
                     "7 kolide 12 parça toplam kaç eder ama hesaplama", "7 kolide 12 silah toplam kaç eder?",
                     "Kutu hacmi en 25 boy 40 hesapla", "En 12 boy 15 boy 3 hesapla",
                     "En 12 boy 15 yükseklik 6 renk mavi hesapla","En 12 15 boy yükseklik 6 hesapla",
                     "Kutu hacmi en 25 eksik boy 40 yükseklik 50 hesapla", "Kutu hacmi en 25 boy 40 yükseklik -50 hesapla",
                     "2000 denemede %0,05 şansla KDV ihtimalim kaç?", "24 fps ile 13 dakika kaç kare?",
                     "","Merhaba nasılsın?", "Dün 7 12 konuştuk", "7 12 kaç?", "25 40 50 hesapla",
                     "KDV kaç?", "KDV 100 20", "KDV 300 20 ekle", "KDV 100 20 ne demek?",
                     "KDV 100 20 hesaplama", "KDV 100 20 hesapla ama çalıştırma", "KDV 100 20 hesaplamadan bul",
                     "KDV 100 20 nasıl hesaplanır?", "KDV 100 20 hesaplayacak bir araç yaz", "KDV aracını oluştur",
                     "KDV 100 20 düzenle", "KDV aracını açma", "KDV aracını aç ve düzelt", "dosyamı aç",
                     "kutu aç", "dosya aç", "video aç", "Kutu 5 10 hesapla", "Kutu hacmi için bir test aç",
                     "Drop 1500 TL %20 hesapla", "KDV %0,05 2000 denemede kaç?", "KDV %20 1500 hesapla",
                     "KDV 100 20 hesapla ve Drop 10 5 hesapla", "KDV Drop 20 30 hesapla", "KDV x 20 30 hesapla",
                     "KDV 100 20 // hesapla", "KDV 100 20\nhesapla", "KDV 100 20 hesapla\n", "KDV 100\t20 hesapla",
                     "KDV 100 20\u{200b} hesapla", "KDV 100 20 \u{202e}hesapla", "KDV 100 20 /tmp/a hesapla",
                     "KDV (100, 20) hesapla", "KDV 1e3 20 hesapla", "KDV -100 20 hesapla", "KDV 1.000 20 hesapla",
                     "KDV 12345678901 20 hesapla", "KDV 0012 20 hesapla", "KDV 0,1,5 20 hesapla",
                     "KDV 100 hesapla", "KDV 100 20 10 hesapla", "KDV 100|20 hesapla", "KDV 05.12.2026 20 hesapla",
                     "Kutu hacmi 2026 12 25 hesapla", "Kutu hacmi 25 12 2026 hesapla", "Kutu hacmi 25/12/2026 hesapla",
                     "Kutu hacmi 1 2 3 4 hesapla", "Kutu hacmi 1a 2 3 hesapla", "Kutu hacmi a1 2 3 hesapla",
                     "Kutu hacmi 1 2 3 için bir araç oluştur", "Kutunun hacmi 25 40 kaç?", "Etiket Bas 1 2 hesapla",
                     "İndirim Zinciri 1200 20 hesapla", "Özel 20 30 hesapla", "Test aracını aç", "Özel aracını aç",
                     "13 dakika 24 fps kaç kare?", "13 saniye 24 fps kaç MB?",
                     "180 saniye 192 kbps 12 Mbps video kaç MB?", "180 saniye 12 MBps 192 kbps video kaç MB?",
                     "%20 1500 TL indirim ne kadar?",
                     "1500 TL 20 indirim ne kadar?", "1500 TL %20 indirim ne kadar kesildi?",
                     "13 saniyelik animasyon 24 fps olursa kaç kare eder? Bir de video hazırla."] {
            reject(text)
        }
        if CommandLine.arguments.count == 2 {
            let catalog = LocalTools(manifest:URL(fileURLWithPath:CommandLine.arguments[1]).standardizedFileURL)
            let numeric = catalog.items.filter {$0.bundled && $0.numberCount != nil}
            precondition(!numeric.isEmpty)
            for tool in numeric {
                let values = (1...tool.numberCount!).map(String.init)
                for name in [tool.name]+tool.aliases {
                    let query = ([name]+values+["hesapla"]).joined(separator:" ")
                    let result = ToolPhrases.explicit(query,items:catalog.items)
                    precondition(result == .open(tool,values.joined(separator:"|")),query)
                    checks += 1
                }
            }
        }
        print("OK \(checks) local tool phrase checks")
    }
}
