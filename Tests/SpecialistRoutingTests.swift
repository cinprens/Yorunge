import Foundation

@main struct SpecialistRoutingTests {
    static func main() throws {
        var count=0, failures=0
        func check(_ prompt:String,_ roles:[Specialist],_ mode:TeamMode = .auto,
                   _ selected:[Specialist] = [],project:Bool=false,expect:TeamMode?=nil) {
            let route=SpecialistRouter.route(prompt,mode:mode,selected:selected,hasProject:project)
            if route.mode != (expect ?? mode) || route.roles != roles {
                print("Mismatch \(prompt) -> \(route.mode), \(route.roles), expected \(expect ?? mode), \(roles)")
                failures += 1
            }
            precondition(route.roles.count <= 2 && Set(route.roles).count == route.roles.count)
            precondition(route.reason.count <= 110 && !route.reason.isEmpty)
            precondition(Set(route.job.keys) == ["mode","roles"])
            precondition(route.job["mode"] as? String == route.mode.rawValue)
            precondition(route.job["roles"] as? [String] == route.roles.map(\.rawValue))
            count += 1
        }
        // Chat, words inside unrelated tokens and questions about features.
        for short in ["", "   ", "Merhaba 👋", "yardımcı olur musun?", "2+2 kaç?", "Nasıl gidiyor?",
                      "teşekkürler", "Bana bir fıkra yaz", "Bunu çevir", "bir test", "bu kod ne işe yarar?",
                      "UI nedir?", "Oyun oynamayı seviyorum.", "Testleri kim yazmış?", "FPS ne demek?",
                      "Bir yardımcı olabilir misin?", "Yardımcı ajan nedir?", "bir ajan nasıl çağırılır?",
                      "What is a memory leak?", "Translate this code", "The latest contest", "acquittal",
                      "Review contest results", "Build a guitar", "testereyi incele", "Hatay tarihini incele",
                      "Proje çok güzel", "Sunum için teşekkürler", "RAM", "performance", "code"] {
            check(short,[])
        }
        check("PROJENİN MİMARİSİNİ İNCELE", [.architect])
        check("Proje yapisini ve bagimliliklari analiz et", [.architect])
        check("Review the project structure and test coverage", [.qa,.architect])
        check("Bu Python fonksiyonunu refactor et", [.developer])
        check("API kodunu incele ve testleri yaz", [.qa,.developer])
        check("OTURUM AÇARKEN ÇÖKÜYOR düzelt", [.qa,.developer])
        check("Hatayı bul", [.qa])
        check("Fix a bug in the login flow", [.qa,.developer])
        check("test senaryoları öner", [.qa])
        check("Oyunu oyna ve test et", [.qa,.game])
        check("abi şu oyunun ekonomisini dengele", [.game])
        check("bir oyun yap", [.game,.developer])
        check("Design the gameplay mechanics", [.game])
        check("oyunun arayüzünü gözden geçir", [.design,.game])
        check("Yazılım ile UI düzenini gözden geçir", [.design,.developer])
        check("Arayuzu daha erisilebilir hale getir, butonlari yenile", [.design])
        check("Redesign the dashboard for accessibility", [.design])
        check("Bana güzel bir site yap", [.developer])
        check("oyun takılıyor FPS düşük, bi bak", [.performance,.game])
        check("Performans darboğazını incele", [.performance])
        check("Optimize memory usage in Swift", [.performance,.developer])
        check("Review the FPS regressions and test coverage", [.performance,.qa])
        check("Gecikme sorununu incele. Terminal kullanma.", [.performance])
        check("Oyunun testlerini ve belleğini incele, arayüzü de değiştir", [.performance,.qa])
        check("İki ayrı explore yardımcısını paralel çağır. Biri projenin yapısını, diğeri testleri incelesin.", [.qa,.architect],project:true)
        check("İki yardımcıyı aynı anda çağır. Basit bir görev takip uygulaması için biri temel özellikleri, diğeri test senaryolarını önersin.", [.qa,.architect])
        check("İKİ YARDIMCI ÇAĞIR!", [.architect,.qa])
        check("iki farklı uzman kullan, arayüzü incele", [.design,.architect])
        check("Use two sub-agents to review performance", [.performance,.architect])
        check("Bir yardımcı kullan, oyun arayüzünü gözden geçir", [.design])
        check("tek bir yardımcı ile performansı ve kodu incele", [.performance])
        check("Ask one agent to review the game and test its controls", [.qa])
        check("Test uzmanı çağır", [.qa])
        check("Bir oyun uzmanı çağır, performansı incele", [.game])
        check("Ask a QA agent to review the game", [.qa])
        check("Yardımcılar oyun konusunda yardım etsin, terminal çalıştırma", [.game])
        check("İki yardımcı çalıştır, terminal kullanma", [.architect,.qa])
        check("Şu şiiri yaz", [],project:true)
        check("Bu uygulama çok güzel", [],project:true)
        check("Bunu düzelt", [.developer],project:true)
        check("yardımcı kullanmanı istiyorum", [.architect])
        check("Testleri incele", [.qa],.auto,[.game,.performance])
        check("İki uzman çağır", [],.solo,[.game,.design])
        check("Oyunu tasarla", [.qa],.manual,[.qa])
        check("İki uzman çağır", [.game,.architect],.manual,[.game,.game,.architect,.qa])
        check("Oyun yap", [],.manual,[],expect:.solo)
        for exclusion in [
            "Yardımcı / araç kullanma.", "YARDIMCI AJAN ÇAĞIRMA", "Yardimci kullanmadan", "ajanları görevlendirme",
            "yardımcı kullanmanı istemiyorum", "alt ajan çalıştırma", "araçları kullanmayın",
            "yalnızca ana ajan", "sadece sen yap", "tek başına yap", "araçsız", "yardımcısız",
            "yardımcıya devretme", "Yardımcı istemiyorum", "uzman olmasın", "başka ajana sorma",
            "Ajanlara gerek yok", "tek ajanla", "kimseye devretme", "terminal veya yardımcı ajan kullanma",
            "No agents", "Don't use tools", "Don’t spawn any sub-agents", "Work alone",
            "no delegation", "only the main agent", "do not delegate", "without using any tools",
            "Please don’t use a helper", "Main agent only", "Agentless"
        ] {
            let input = "İki yardımcıyla oyunu tasarla. " + exclusion
            check(input,[],expect:.solo)
            check(input,[],.manual,[.design,.performance],project:true,expect:.solo)
        }
        check(String(repeating:"oyun yap ",count:7000)+"yardımcı kullanma",[],expect:.solo)
        let secret="SECRET_EXAMPLE_123"
        let route=SpecialistRouter.route(secret+" oyun yap",mode:.auto,selected:[],hasProject:true)
        let encoded=try JSONEncoder().encode(route)
        let restored=try JSONDecoder().decode(TeamRoute.self,from:encoded)
        precondition(restored == route && !String(decoding:encoded,as:UTF8.self).contains(secret))
        precondition(JSONSerialization.isValidJSONObject(route.job))
        precondition(Specialist.allCases.map(\.title) == ["Mimar","Yazılım","Arayüz","Oyun","Test","Performans"])
        precondition(Specialist.allCases.allSatisfy{ !$0.icon.isEmpty && !$0.hint.isEmpty && $0.id == $0.rawValue })
        precondition(failures == 0, "\(failures) routing failures")
        print("OK specialist routing, \(count) requests and compact job schema")
    }
}
