import Foundation

enum Specialist:String,Codable,CaseIterable,Identifiable,Sendable {
    case architect, developer, design, game, qa, performance

    var id:String {rawValue}
    var title:String {
        switch self {
        case .architect:return "Mimar"
        case .developer:return "Yazılım"
        case .design:return "Arayüz"
        case .game:return "Oyun"
        case .qa:return "Test"
        case .performance:return "Performans"
        }
    }
    var icon:String {
        switch self {
        case .architect:return "square.3.layers.3d"
        case .developer:return "chevron.left.forwardslash.chevron.right"
        case .design:return "rectangle.3.group"
        case .game:return "gamecontroller"
        case .qa:return "checkmark.seal"
        case .performance:return "speedometer"
        }
    }
    var hint:String {
        switch self {
        case .architect:return "Proje yapısı, bağımlılıklar ve iş planı"
        case .developer:return "Kod akışı ve uygulama önerileri"
        case .design:return "Ekran düzeni, kullanım ve erişilebilirlik"
        case .game:return "Oynanış, kurallar ve denge"
        case .qa:return "Hata olasılıkları ve test senaryoları"
        case .performance:return "Darboğazlar, hız ve bellek kullanımı"
        }
    }
}

enum TeamMode:String,Codable,Sendable {case auto, manual, solo}

struct TeamRoute:Codable,Equatable,Sendable {
    let mode:TeamMode
    let roles:[Specialist]
    let reason:String
    var job:[String:Any] {["mode":mode.rawValue,"roles":roles.map(\.rawValue)]}
}

/// A local recommendation from the current user message only. No history,
/// model output, file content, or matched text enters the routing payload.
enum SpecialistRouter {
    private static func pattern(_ alternatives:String...) -> NSRegularExpression {
        try! NSRegularExpression(pattern:#"\b(?:"# + alternatives.joined(separator:"|") + #")\b"#)
    }

    private static let helper = #"(?:yardimci[a-z]{0,8}|(?:alt )?ajan(?:i|a|la|in|lar[a-z]{0,6})?|uzman(?:i|a|la|lar[a-z]{0,6})?|(?:sub ?)?agents?|helpers?|specialists?)"#
    private static let exclusion = pattern(
        "tek basina|yalniz basina|tek ajanla|tek ajan olarak|(?:sadece|yalnizca|yalniz) (?:ana ajan|sen|kendin)",
        "kendin (?:yap|coz|incele|yanitla|cevapla)|(?:yardimci|ajan|arac|uzman|ekip)siz",
        "gorevi (?:dagitma|bolme|devretme|paylastirma)|(?:kimseye|baskasina) (?:devretme|verme)",
        "(?:" + helper + #"|arac(?:i|lar[a-z]{0,6})?|tool[a-z]{0,5}|task|ekip) (?:(?:asla|da|de|hic|kesinlikle|lutfen|sakin|falan|filan|simdilik|bu turda) ){0,3}"# +
            #"(?:kullanma|cagirma|calistirma|baslatma|gorevlendirme|yonlendirme|atama|acma|devretme|sorma|dahil etme|devreye sokma)(?:dan|den|yin|yiniz|sin|lar|ni istemiyorum|nizi istemiyorum)?"#,
        "(?:yardimci|ajan|uzman|arac)[a-z]{0,8} (?:istemiyorum|isteme|gerek yok|olmasin|olmadan|yok|devre disi birak)",
        "agentless|tool free|(?:work|do it) (?:alone|solo|yourself)|(?:only (?:the )?main agent|main agent only)",
        #"(?:no|without|avoid|never|don ?t|do not|disable) (?:[a-z]+ ){0,4}(?:sub ?agents?|agents?|helpers?|specialists?|tools?|delegat(?:e|ing|ion))"#
    )
    private static let countWords = "(?:(?:ayri|farkli|tane|bir|adet|explore|uzman|alt|distinct|separate|different|mimar|yazilim|arayuz|oyun|test|performans|qa) ){0,3}" + helper
    private static let pair = pattern("(?:iki|2|two) " + countWords)
    private static let single = pattern("(?:tek|bir|1|one|single) " + countWords)
    private static let request = pattern(
        helper + " (?:[a-z]+ ){0,3}(?:cagir|kullan|calistir|baslat|ata|gorevlendir|incele|bak|devret|danis|sor|ayir|dagit|gelsin|yardim etsin)[a-z]{0,9}",
        "(?:use|ask|spawn|call|assign|launch|consult|delegate to) (?:[a-z]+ ){0,3}" + helper
    )
    private static let named:[(Specialist,NSRegularExpression)] = [
        (Specialist.architect,"mimar|mimari|architecture|architect"), (.developer,"yazilim|developer|kod"),
        (.design,"arayuz|tasarim|ui|design"), (.game,"oyun|game"), (.qa,"test|qa"), (.performance,"performans|performance")
    ].map { ($0.0,pattern("(?:"+$0.1+") "+helper)) }

    // Match complete words or inflected Turkish stems. Keep requests for
    // explanations and casual mentions out of proactive delegation.
    private static let simple = pattern("nedir|ne demek|ne ise yarar|kimsin|cevir|tercume|what is|what are|translate|define",
                                        "bir yardimci (?:ol|olur|olabilir)|nasil (?:cagrilir|cagirilir|calisir|kullanilir)")
    private static let action = pattern(
        "(?:incele|arastir|degerlendir|iyilestir|denetle|oner|hazirla|planla|tasarla|dogrula|dengele|analiz|duzelt|optimi[sz]|hizlandir|gelistir|kodla|olustur|uygula(?!ma)|gider|cozum|duzenle|yenile|calistir|ekle|degistir)[a-z]{0,10}",
        "yap|yapalim|yapsana|yapar|yaz|yazalim|yazar|yazsana|bak|bakar|bul|coz|oyna|test et|kontrol et|gozden gecir",
        "review|inspect|check|audit|analy[sz]e|investigate|improve|plan|design|verify|validate|run|balance|fix|debug|resolve|speed up|build|implement|refactor|create|write|make|develop|add|redesign|update|tune"
    )
    private static let architecture = pattern(
        "mimari[a-z]*|mimar|architect[a-z]*|bagimlilik[a-z]*|veri model[a-z]*|yol harita[a-z]*|baslangic nokta[a-z]*|temel ozellik[a-z]*",
        "(?:proje[a-z]*|klasor[a-z]*|sistem[a-z]*|dosya) yapi[a-z]*|project structure|entry point|dependencies|system design|data model|roadmap"
    )
    private static let development = pattern(
        "kod(?:u|un|um|umu|unu|da|lar[a-z]*|la[a-z]*)?|yazilim[a-z]*|fonksiyon[a-z]*|derle[a-z]*|uygula|programla|refactor[a-z]*",
        "developer|implementation|implement|code|coding|function|compile|api|backend|frontend|swift|swiftui|python|html|javascript|typescript|react"
    )
    private static let interface = pattern(
        "arayuz[a-z]*|kullanici deneyim[a-z]*|tasarim[a-z]*|dugme[a-z]*|buton[a-z]*|ekran[a-z]*|renk[a-z]*|erisebilir[a-z]*|tipografi[a-z]*",
        "ui|ux|css|interface|layouts?|screens?|buttons?|dashboard|accessibility|contrast|typography|responsive|redesign|hud"
    )
    private static let game = pattern(
        "oyun[a-z]*|oynanis[a-z]*|oynanabilir[a-z]*|oyna|mekanik[a-z]*|zorluk egrisi|bolum denge[a-z]*",
        "games?|gameplay|playtest[a-z]*|level design|platformer|puzzle|sprite[s]?|godot|unity"
    )
    private static let testing = pattern(
        "test(?:i|in|ini|im|e|ten|te|ler[a-z]*|ci[a-z]*)?|senaryo[a-z]*|dogrula[a-z]*|regresyon[a-z]*|qa|tests|testing|regression|coverage|edge cases?|verify|validate|playtest[a-z]*"
    )
    private static let fault = pattern(
        "hata(?:yi|ya|yla|lar[a-z]*|nin|mi|si[a-z]*|li[a-z]*)?|cok(?:me|uyor|tu|erken)[a-z]*|acilmiyor|calismiyor|bozuk|bozuldu|tiklanmiyor|bugs?|errors?|crash(?:es|ing)?|broken|debug|fail(?:s|ed|ing)?"
    )
    private static let speed = pattern(
        "performans[a-z]*|hizlandir[a-z]*|yavas[a-z]*|takiliyo[r]?|donuyor|kasma[a-z]*|kasiyor|gecikme[a-z]*|belle[kg][a-z]*|darbogaz[a-z]*|optimi[sz][a-z]*",
        "performance|fps|cpu|gpu|ram|memory|slow[a-z]*|latency|speed up|bottlenecks?|profiling|stutter[a-z]*|lag|lags"
    )
    private static let build = pattern(
        "yap|yapar|yapsana|yapalim|yaz|yazar|yazsana|yazalim|(?:ekle|duzelt|gelistir|olustur|uygula(?!ma)|kodla|gider|hizlandir)[a-z]*|coz|optimize et",
        "add|build|fix|implement|make|create|develop|write|optimi[sz]e|repair|resolve|debug"
    )
    private static let projectEdit = pattern("duzelt|uygula|refactor|fix|implement|repair")
    private static let project = pattern("proje[a-z]*|uygulama[a-z]*|program|site|web|klasor[a-z]*|app|application|website|project|repository|repo|codebase")

    static func route(_ prompt:String,mode:TeamMode,selected:[Specialist],hasProject:Bool) -> TeamRoute {
        func solo(_ why:String) -> TeamRoute {TeamRoute(mode:.solo,roles:[],reason:why)}
        if mode == .solo {return solo("Yalnızca ana ajan çalışacak.")}
        let folded = prompt.folding(options:[.caseInsensitive,.widthInsensitive,.diacriticInsensitive],
                                    locale:Locale(identifier:"en_US_POSIX")).replacingOccurrences(of:"ı",with:"i")
        let text = folded.split(whereSeparator:{!$0.isLetter && !$0.isNumber}).joined(separator:" ")
        let range = NSRange(location:0,length:text.utf16.count)
        func has(_ rule:NSRegularExpression) -> Bool {rule.firstMatch(in:text,range:range) != nil}
        if has(exclusion) {return solo("İsteğin doğrultusunda yardımcılar bu turda kapalı.")}

        var roles=[Specialist]()
        func add(_ role:Specialist) {
            if roles.count < 2 && !roles.contains(role) {roles.append(role)}
        }
        if mode == .manual {
            selected.forEach(add)
            if roles.isEmpty {return solo("Uzman seçilmedi. Görevi ana ajan üstlenecek.")}
            return TeamRoute(mode:.manual,roles:roles,reason:"Bu sohbette uzman seçimini sen yaptın.")
        }

        let two=has(pair), one = !two && has(single), explicit=(two || one || has(request)) && !has(simple)
        let direct=TeamRoute(mode:.auto,roles:[],reason:"Önceden uzman atanmadı. Gerektiğinde ana ajan karar verir.")
        let issue=has(fault), performance=has(speed)
        guard explicit || (!has(simple) && text.contains(" ") && (has(action) || issue || performance)) else {return direct}

        // Prioritize requested analysis over the implementation language.
        // A second specialist needs its own signal or an explicit request.
        let code=has(development), gameTask=has(game), designTask=has(interface)
        let checks=has(testing), planning=has(architecture), projectTask=has(project)
        let requested=explicit ? named.compactMap { has($0.1) ? $0.0 : nil } : []
        requested.forEach(add)
        if performance {add(.performance)}
        if checks {add(.qa)}
        if planning {add(.architect)}
        if designTask {add(.design)}
        if gameTask {add(.game)}
        if issue {add(.qa)}
        if code || (hasProject && has(projectEdit)) || (has(build) && (projectTask || gameTask || designTask || issue || performance)) {
            add(.developer)
        }
        if roles.isEmpty && projectTask {add(.architect)}
        if explicit && roles.isEmpty {add(.architect)}
        if two {add(.architect); add(.qa)}
        if one || (!two && requested.count == 1) {roles=Array(roles.prefix(1))}
        guard !roles.isEmpty else {return direct}
        let reason = roles.count == 1 ? roles[0].hint+" için uzman görüşü alınabilir." :
            (two ? "İstediğin iki yardımcı görevi farklı açılardan inceleyebilir." :
             "Görev iki uzmanlık alanını kapsıyor. Qwen ayrı görüşler alabilir.")
        return TeamRoute(mode:.auto,roles:roles,reason:reason)
    }
}
