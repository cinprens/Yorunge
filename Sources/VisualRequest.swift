import Foundation

enum VisualKind:String,CaseIterable,Equatable {
    case bar,line,donut,flow,timeline,table
    var title:String {
        switch self {
        case .bar: return "Sütun"
        case .line: return "Çizgi"
        case .donut: return "Halka"
        case .flow: return "Akış şeması"
        case .timeline: return "Zaman çizelgesi"
        case .table: return "Tablo"
        }
    }
    var icon:String {
        switch self {
        case .bar:return "chart.bar.fill"
        case .line:return "chart.xyaxis.line"
        case .donut:return "chart.pie.fill"
        case .flow:return "arrow.triangle.branch"
        case .timeline:return "calendar"
        case .table:return "tablecells"
        }
    }
    var schema:String {
        switch self {
        case .bar,.line,.donut:
            let limit = self == .donut ? "2-8 pozitif değerli tek seri" : "en çok 36 etiket, 1-4 seri"
            return """
            {"type":"\(rawValue)","title":"Başlık","unit":"adet","labels":["A","B"],"series":[{"name":"Seri adı","values":[12,18]}]}
            \(limit). Etiketler benzersiz, her seride her etikete bir sayı ve tek ortak birim. Ondalık ayırıcı nokta.
            """
        case .flow:
            return """
            {"type":"flow","title":"Başlık","nodes":["Başla","Kontrol","Bitti"],"edges":[[0,1],[1,2]],"edgeLabels":["","Evet"]}
            2-12 farklı düğüm, 1-18 ok. Her ok iki sıfır tabanlı düğüm indeksidir. edgeLabels isteğe bağlı, ok başına bir kısa metin.
            """
        case .timeline:
            return """
            {"type":"timeline","title":"Başlık","events":[{"date":"1. gün","label":"Başlangıç","detail":"Kısa açıklama"}]}
            En çok 12 olayı zaman sırasıyla ver. Tarih bilinmiyorsa aşama adını kullan.
            """
        case .table:
            return """
            {"type":"table","title":"Başlık","columns":["Ad","Durum"],"rows":[["A","Hazır"],["B","Bekliyor"]]}
            2-6 sütun, en fazla 36 satır. Her satırda sütun sayısı kadar kısa metin.
            """
        }
    }
}

enum VisualRequest:Equatable {
    case automatic, text, choose, kind(VisualKind)

    private static func infer(_ prompt:String)->VisualRequest {
        let q=prompt.folding(options:[.diacriticInsensitive,.caseInsensitive],locale:Locale(identifier:"tr_TR"))
            .lowercased().replacingOccurrences(of:"ı",with:"i")
        let words=q.split(whereSeparator:{!$0.isLetter && !$0.isNumber}).map(String.init)
        func has(_ roots:String...)->Bool {words.contains { w in roots.contains {w.hasPrefix($0)} }}
        if has("mermaid","plotly","matplotlib","chartjs","grafiksiz","semasiz","swiftui","javascript","python","vega") && !has("gorsellestir")
            || q.contains("sadece metin") || q.contains("yalnizca metin") || q.contains("grafik istem") ||
            q.contains("grafik cizme") || q.contains("grafik kart") || q.contains("grafik tasar") || q.contains("grafik motor") || q.contains("veritabani sema") || q.contains("kod yaz") || q.contains("kodu yaz") {return .text}
        var types=[VisualKind]()
        if has("diyagram","diagram","flowchart","semas","semay","semal","mindmap") || words.contains("sema") || q.contains("akis harita") || q.contains("zihin harita") {types.append(.flow)}
        if has("timeline") || q.contains("zaman cizelge") || q.contains("zaman seridi") || q.contains("zaman cizgi") {types.append(.timeline)}
        if has("halka","pasta","donut","dilim") && has("grafi","ciz","chart","gorsellestir") {types.append(.donut)}
        if has("cizgi","line") && has("grafi","chart","gorsellestir") {types.append(.line)}
        if has("sutun","cubuk","bar") && has("grafi","chart","gorsellestir") {types.append(.bar)}
        if types.count == 1 {return .kind(types[0])}
        if !types.isEmpty || has("infografik","gorsellestir","grafik","grafig","chart","visualize","visualise","plot") {return .choose}
        if q.contains("tablo halinde") || q.contains("tablo olarak") || q.contains("tabloya dok") || q.contains("tablo yap") {return .kind(.table)}
        return .text
    }

    func instruction(for prompt:String)->String? {
        if self == .text {return "Bu yanıtta yalnızca metin kullan. Yörünge görsel bloğu oluşturma."}
        let mode = self == .automatic ? Self.infer(prompt):self
        let description:String
        switch mode {
        case .automatic,.text: return nil
        case .kind(let type): description = type.schema
        case .choose:
            description = """
            En uygun türü seç. Karşılaştırma için bar, zaman serisi için aynı yapıda type=line, parça-bütün için tek pozitif seride type=donut. Süreç için flow, kronoloji için timeline, metin karşılaştırması için table.
            """ + "\n" + [VisualKind.bar,.flow,.timeline,.table].map(\.schema).joined(separator:"\n")
        }
        return """
        Yörünge yanıt biçimi (yalnız bu istek): Görseli uygulama çizer. Kısa bir açıklama ve aşağıdaki şemalardan uygun olanını kullanarak tek bir ```yorunge kod bloğu ver. Birden çok farklı görsel açıkça istenirse her birini ayrı blokla ver. Yalnızca geçerli JSON kullan, HTML veya çizim kodu yazma. Şema açıklamalarını ve örnek değerleri tekrarlama. Çıktı bloğunda sadece JSON olsun. İstekteki veya güvenilir kaynaktaki verileri aynen koru, olmayan sayı, tarih veya kaynak uydurma. Eksik veriyi sor. Örnek istenirse örnek olduğunu açıkça belirt. Kısa başlık ve etiketler kullan. Gereksiz plan modu, araç veya izin açıklaması ekleme.
        Şema örneği ve sınırlar
        \(description)
        """
    }
}
