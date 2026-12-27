import Foundation

struct ToolRanking: Sendable {
    var ids: [UUID] = []
    var confident: UUID?
    var available = false
    var indexed = 0
}

/// Only the user's current question and short, visible descriptions enter the
/// loopback embedding client. The RAM cache contains descriptions only. Neither
/// questions nor their vectors are keys, and a recipe is never opened here.
actor ToolSemantics {
    typealias Embed = @Sendable ([String]) async throws -> [[Float]]
    private let embed: Embed
    private var vectors = [String:[Float]]()
    private var retryAfter: ContinuousClock.Instant?
    private var busy = false

    init(embed: @escaping Embed = { try await EmbeddingClient().embed($0) }) {
        self.embed = embed
    }

    private struct Card {
        let id: UUID
        let text: String
    }

    private enum LookupError: Error { case timeout, invalid }

    // Suppress paths, credentials, address-like strings and raw code. The
    // ordinary tool and chat paths still work if semantic discovery abstains.
    private static let unsafe = try! NSRegularExpression(pattern:
        #"(?i)[/\\@`{}<>\[\]]|(?:^|\s)\.(?:env|git)\b|\b[\w-]+\.(?:swift|js|py|html?|json|txt|md|csv|env|pdf|sql|sh|png|jpe?g)\b|\b(?:import|function|func|return|class|const|let)\s+\w|\bvar\s+\w+\s*=|\b(?:print|console\.\w+|fetch|alert|eval|exec|require|num)\s*\(|\b(?:curl|sudo|chmod|rm|eval|exec)\s|\b(?:bearer|password|parola|şifre|api[ _-]?key)\b|\b[a-z0-9_-]{40,}\b"#)

    private static func eligible(_ text: String) -> Bool {
        guard text.unicodeScalars.allSatisfy({
            !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0)
                && !$0.properties.isDefaultIgnorableCodePoint
        }), MemoryPrivacy.eligible(text) else { return false }
        let plain = text.precomposedStringWithCompatibilityMapping
        return unsafe.firstMatch(in:plain,range:NSRange(location:0,length:plain.utf16.count)) == nil
    }

    // These are short descriptions of actual uses, not fabricated game rates,
    // parameter values, or test fixtures. Factory tools supply their own
    // scenario in their public summary and visible field names.
    private static let scenarios: [String:String] = [
        "Hesap Makinesi": "Dört işlem, toplama, çıkarma, çarpma, bölme ve parantezli işlem.",
        "Metin Ölçer": "Yazım kaç sözcük ve kaç harften oluşuyor?",
        "Drop olasılığı": "Ragnarok’ta mob kesince kart çıkma şansım ne? Nadir eşya düşer mi?",
        "Hedef şans için deneme": "İstediğim olasılığa ulaşmak için kaç kere denemeliyim, kaç yaratık kesmeliyim?",
        "Ragnarok Zelstar bütçesi": "Essence basmak için kaç paket almalıyım? Gerçek para ve NPC Zeny masrafını ayrı göster.",
        "Job Essence havuzu": "Birden fazla işime yarayan bonus var. Herhangi birini tutturma olasılığım ne?",
        "Farm ve ganimet verimi": "Masraflar çıktıktan sonra saatte kaç para kasıyorum?",
        "Vending kârı": "Pazarda vergi kesilince sattığım maldan elime ne kadar Zeny kalır?",
        "Auto Hunt stok süresi": "Otomatik avda potlarım, oklarım ve mermilerim ne zaman biter?",
        "Seviye için XP": "Bu hızla kaç saat sonra level atlarım?",
        "Ekipman yükseltme zinciri": "Silah artı basarken yanarsa baştan denemek kaça mal olur?",
        "DPS ve hedef süresi": "Bu vuruşlarla canavarı kaç saniyede keserim?",
        "Parti ganimet paylaşımı": "Ortak avdan düşen parayı ekibe eşit bölüştürelim.",
        "CRETA boşta balık geliri": "Oyundan çıkıp AFK kalırsam çantama kaç balık ve ne kadar altın gelir?",
        "CRETA koleksiyon eşiği": "Bölgedeki yeni balık türünü açmak için kaç dakika avlanmalıyım?",
        "Kritik ve isabet hasarı": "Iskaları ve kritik vuruşları sayarsak ortalama kaç vururum?",
        "Üretmek mi satın almak mı": "Eşyayı kendim craft etmek mi pazardan almak mı ucuz?",
        "Boss doğma aralığı": "Kestiğimiz MVP ne zaman tekrar çıkar?",
        "Hesabı Paylaş": "Restoranda bahşişle birlikte kişi başına kaç lira düşer?",
        "Yolculuk Yakıt Gideri": "Arabayla bu yol kaç litre benzin veya mazot yakar, kaça giderim?",
        "Tarifi Ölçekle": "Daha fazla kişiye yemek hazırlarken ne kadar un gerekir?",
        "KDV Hesabı": "Faturanın vergisiz bedeli ve vergi dahil fiyatı kaç lira?",
        "İndirim Zinciri": "Kampanya üstüne kupon kullanınca sepette ne öderim?",
        "Yüzde Değişim": "Eski ve yeni fiyat arasında yüzde kaç zam var?",
        "İki Tarih Arası": "Tatile kaç gün veya kaç hafta kaldı?",
        "Saat Farkı": "Akşamdan sabaha vardiyam kaç saat sürdü?",
        "Zemin Kaplama Hesabı": "Oda için fire dahil kaç kutu laminat parke almalıyım?",
        "Model Belleği": "Bu modeli bilgisayarımın ekran kartına sığdırabilir miyim?",
        "Bağlam Bütçesi": "Sohbette yeni dosya için kaç token yer kaldı?",
        "Video Bit Hızı": "Klibim yükleme sınırına sığsın diye hangi bitrate değerini seçeyim?",
        "Video Boyutu": "Ekran kaydı diskte kaç megabayt yer tutar?",
        "Kare Sayısı": "Animasyonu bu hızda hazırlamak için kaç çizim lazım?",
        "Kırpma Planı": "Yatay videoyu dikey yapmak için kenarlardan kaç piksel keseyim?",
        "Renk Kontrastı": "Bu arka planda yazı rengi yeterince okunaklı mı?",
        "Aktarım Süresi": "Dosyanın indirilmesi veya kopyalanması kaç dakika sürer?",
        "Satırları Tekilleştir ve Sırala": "Listedeki tekrarları temizle ve alfabetik sıraya koy.",
        "Satır Karşılaştırma": "İki metin arasında hangi satırlar değişmiş?",
        "Türkçe Bağlantı Adı": "Başlıktaki Türkçe karakterleri kaldırıp adres için tireyle birleştir.",
        "CSV’den JSON’a": "Excel tablosunu nesne listesine dönüştür.",
        "JSON’dan CSV’ye": "Nesne listesini elektronik tabloda açmak istiyorum."
    ]

    private static func card(_ item: LocalTool) -> Card? {
        guard item.name.utf8.count <= 80, item.purpose.utf8.count <= 240,
              item.name.contains(where:\.isLetter) else { return nil }
        let labels = [item.name] + item.aliases.prefix(12)
        guard labels.allSatisfy({ $0.utf8.count <= 80 }) else { return nil }
        // Packaged descriptions also contain argument syntax and example
        // payloads, which are unnecessary for matching and may contain code.
        var purpose = item.purpose
        if item.bundled || item.calculator {
            purpose = purpose.components(separatedBy:" Girdi ").first ?? purpose
        }
        purpose = purpose.components(separatedBy:" Örnek ").first ?? purpose
        let detail = purpose.replacingOccurrences(of:"|",with:", ").trimmingCharacters(in:CharacterSet(charactersIn:". "))
        let text = [labels.joined(separator:", "), detail, scenarios[item.name] ?? ""]
            .filter { !$0.isEmpty }.joined(separator:". ")
        guard eligible(text) else { return nil }
        return Card(id:item.id,text:text)
    }

    // Use word overlap only to choose which missing cards to embed first on
    // a cold start. It never boosts cosine scores or the confidence decision.
    private static func stems(_ text: String) -> Set<Substring> {
        let plain = text.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:Locale(identifier:"tr_TR"))
            .replacingOccurrences(of:"ı",with:"i")
        return Set(plain.split(whereSeparator:{ !$0.isLetter }).filter { $0.count >= 3 }.map { $0.prefix(5) })
    }

    private static func valid(_ vector: [Float]) -> Bool {
        guard vector.count == EmbeddingClient.dimensions else { return false }
        let squared = vector.reduce(0.0) { $0 + Double($1) * Double($1) }
        return squared.isFinite && abs(squared - 1) <= 0.001
    }

    private func batch(_ texts: [String], until deadline: ContinuousClock.Instant) async throws -> [[Float]] {
        try Task.checkCancellation()
        guard ContinuousClock.now < deadline else { throw LookupError.timeout }
        return try await withThrowingTaskGroup(of:[[Float]].self) { group in
            defer { group.cancelAll() }
            group.addTask { [embed] in try await embed(texts) }
            group.addTask {
                try await Task.sleep(until:deadline,clock:.continuous)
                throw LookupError.timeout
            }
            guard let result = try await group.next(), result.count == texts.count,
                  result.allSatisfy(Self.valid) else { throw LookupError.invalid }
            try Task.checkCancellation()
            return result
        }
    }

    func rank(_ prompt: String, items: [LocalTool]) async -> ToolRanking {
        let start=ContinuousClock.now
        let deadline = start.advanced(by:.milliseconds(1600))
        // Actor methods are reentrant during an await. Do not launch a second
        // set of requests or let an older lookup overwrite a different catalog.
        guard !busy, !Task.isCancelled, retryAfter.map({ $0 <= .now }) ?? true,
              prompt.utf8.count <= 1024 else { return ToolRanking() }
        let query = prompt.trimmingCharacters(in:.whitespacesAndNewlines)
        guard query.filter(\.isLetter).count >= 3, Self.eligible(query) else { return ToolRanking() }
        busy = true
        defer { busy = false }

        var seen = Set<UUID>()
        let cards = items.compactMap { seen.insert($0.id).inserted ? Self.card($0) : nil }
        let active = Set(cards.map(\.text))
        vectors = vectors.filter { active.contains($0.key) }
        guard !cards.isEmpty else { return ToolRanking() }

        let terms = Self.stems(query)
        var queued = Set<String>()
        let missing = cards.compactMap { card -> (text:String, overlap:Int)? in
            guard vectors[card.text] == nil, queued.insert(card.text).inserted else { return nil }
            return (card.text,terms.intersection(Self.stems(card.text)).count)
        }.sorted { $0.overlap > $1.overlap }

        var queryVector: [Float]?
        var offset = 0
        // Allow the first 68-card catalog a little extra time, but only if
        // the query batch has already succeeded. A missing model never waits
        // for this additional budget.
        let fillDeadline = missing.count>32 ? start.advanced(by:.milliseconds(2800)):deadline
        do {
            repeat {
                let queryBatch = queryVector == nil
                let count = EmbeddingClient.batchSize - (queryBatch ? 1 : 0)
                let chunk = missing[offset...].prefix(count)
                let batchTexts = (queryBatch ? [query] : []) + chunk.map(\.text)
                let result = try await batch(batchTexts,until:queryBatch ? deadline:fillDeadline)
                if queryBatch { queryVector = result[0] }
                for (card, vector) in zip(chunk,result.suffix(chunk.count)) {
                    vectors[card.text] = vector
                }
                offset += chunk.count
            } while offset < missing.count
        } catch {
            guard !Task.isCancelled else { return ToolRanking() }
            // A slow cold index can continue on the next request. If even
            // the query failed, avoid delaying subsequent messages repeatedly.
            if queryVector == nil { retryAfter = .now.advanced(by:.seconds(15)) }
        }
        guard !Task.isCancelled else { return ToolRanking() }
        var ranking = ToolRanking()
        ranking.indexed = cards.reduce(0) { $0 + (vectors[$1.text] == nil ? 0 : 1) }
        guard let queryVector else { return ranking }
        ranking.available = true
        let sorted = cards.compactMap { card -> (id:UUID, score:Double)? in
            guard let vector = vectors[card.text] else { return nil }
            var score = 0.0
            for i in vector.indices { score += Double(vector[i]) * Double(queryVector[i]) }
            return (card.id,min(1.0,max(-1.0,score)))
        }.sorted { $0.score > $1.score }
        guard let best = sorted.first else { return ranking }
        let threshold = max(0.50,best.score - 0.14)
        ranking.ids = sorted.prefix(8).prefix(while:{ $0.score >= threshold }).map(\.id)
        let second = sorted.dropFirst().first?.score ?? 0
        // Cosine is not a probability. Turkish queries and longer BGE-M3
        // cards often match around 0.55–0.65. This only nominates a tool.
        // ToolPhrases must independently validate the entire command.
        if ranking.indexed == items.count, best.score >= 0.53, best.score - second >= 0.06 {
            ranking.confident = best.id
        }
        return ranking
    }
}
