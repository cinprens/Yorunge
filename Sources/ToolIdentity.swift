import Foundation
import CryptoKit

/// Compare public catalog data only. Never execute a proposed recipe or open
/// an HTML tool to decide if a task is already covered.
enum ToolIdentity {
    private static let vocabulary:[String:String] = {
        var table = [String:String]()
        for group in [
            "iksir iksiri iksirin iksirden iksirler iksirleri pot potu potlar pottan potion",
            "kapasite kapasitesi kapasitem kapasiteme kapasitesine kapasitesini kapasitemi kapasitemin canta cantaya cantama cantada cantamda envanter envantere envanterime",
            "sigar sigacak sigacagini sigabilir sigdirabilirim sigdirma sigdirilabilir tasiyabilirim tasirim tasinabilir",
            "agirlik agirligi agirligina agirliginda kutle kutlesi", "adet adedi adedini adedim sayi sayisi sayisini tane miktari miktar",
            "kutu kutunun kutuda kutular kutularda koli kolinin kolide koliler kolilerde",
            "parca urun urunun parcasi", "hacim hacmi hacmini", "cevre cevresi cevresini", "alan alani alanini",
            "en eni genislik genisligi", "boy boyu uzunlugu", "yukseklik yuksekligi",
            "maliyet maliyeti maliyetini masraf masrafi masrafini gideri giderini", "yakit yakitin benzin",
            "fiyat fiyati tutar tutari", "oran orani oranini", "sure suresi suresini",
            "olasilik olasiligi olasiligini ihtimal ihtimali ihtimalini sans sansi sansini",
            "drop dusme dusurme", "fark farki farkini", "donustur donusturucu donusum donusumu cevir cevirici",
            "kelime sozcuk", "siklik sikligi frekans frekansi", "kdv kdvyi"
        ] {
            let forms=group.components(separatedBy:" ")
            for form in forms {table[form]=forms[0]}
        }
        for word in "abi aga lutfen bana benim bu bir ve ile icin misin olur eder kadar ne kac arac araci aracini aracina olustur yap uret yeni lazim istiyorum bul hesapla hesaplar hesaplayan hesaplama hesaplayici hesaplayicisi hesap hesabi hesabini".split(separator:" ") {
            table[String(word)]=""
        }
        return table
    }()

    private static func terms(_ text:String)->[String] {
        text.folding(options:[.widthInsensitive,.caseInsensitive,.diacriticInsensitive],locale:Locale(identifier:"en_US_POSIX"))
            .replacingOccurrences(of:"ı",with:"i")
            .split{!$0.isLetter && !$0.isNumber}
            .map {vocabulary[String($0)] ?? String($0)}.filter{!$0.isEmpty}
    }

    // Explicitly allow context for the single-item carrying limit. New
    // qualifiers (price, mixed weights, stock duration, etc.) must abstain.
    private static let carrying:Set<String> = [
        "iksir","kapasite","sigar","adet","tasima","agirlik","bos","kalan","birim","maksimum","maks",
        "en","fazla","gore","kg","gr","g","limit","limiti","var","yerim","yer","tanesi","olan",
        "oyunda","oyun","tam","degistikce","bolup","asagi","yuvarlama","yuvarlayarak","formulunu",
        "sayisal","ornek","kullanmadan","tek","cumlede","acikla","nasil","hesapliyorum","hesaplarim"
    ]

    private static func task(_ words:[String])->String? {
        let w=Set(words.filter{$0.contains(where:\.isLetter)})
        if w.contains("iksir"),w.isSubset(of:carrying),
           w.contains("sigar") || w.contains("kapasite") && w.contains("adet") {
            return "iksir-kapasite"
        }
        if w.contains("kutu") {
            if w.contains("hacim"),w.isSubset(of:["kutu","hacim","en","boy","yukseklik","cm","m"]) {return "kutu-hacim"}
            if w.contains("cevre"),w.isSubset(of:["kutu","cevre","en","boy","cm","m"]) {return "kutu-cevre"}
            if w.contains("adet") || w.contains("parca") && w.contains("toplam"),
               w.isSubset(of:["kutu","parca","adet","toplam","her","var"]) {return "kutu-adet"}
        }
        return nil
    }

    /// Preserve word order for conversions (CSV → JSON differs from JSON → CSV).
    static func hintKey(_ hint:String)->String {
        let words=terms(hint)
        let key=task(words) ?? (words.isEmpty ? hint:words.joined(separator:" "))
        return SHA256.hash(data:Data(key.utf8)).map{String(format:"%02x",$0)}.joined()
    }

    private static func same(_ words:[String],taskID:String?,_ item:LocalTool)->Bool {
        if let taskID,taskID==task(terms(item.name)) {return true}
        guard words.count>=2 || words==["kdv"] else {return false}
        return ([item.name]+item.aliases).contains{terms($0)==words}
    }

    static func matches(_ prompt:String,items:[LocalTool])->LocalTool? {
        let words=terms(prompt),taskID=task(words)
        var found:LocalTool?
        for item in items where same(words,taskID:taskID,item) {
            if let found,found.id != item.id {return nil}
            found=item
        }
        return found
    }

    // Whitespace around arithmetic tokens is immaterial. Keep literals,
    // comments, line-sensitive returns, and operator pairs byte-for-byte.
    private static func arithmetic(_ code:String)->String {
        let body=code.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !body.contains(where:{"'\"\u{60}\\".contains($0)}),
              !["//","/*","++","--"].contains(where:body.contains),
              body.range(of:#"\breturn[ \t]*\n"#,options:.regularExpression)==nil else {return body}
        return body.replacingOccurrences(of:#"[ \t]+"#,with:" ",options:.regularExpression)
            .replacingOccurrences(of:#"\s*([(),;\[\]*+\-/=%])\s*"#,with:"$1",options:.regularExpression)
            .trimmingCharacters(in:CharacterSet(charactersIn:";"))
    }

    static func equivalent(_ recipe:FactoryRecipe,items:[LocalTool])->LocalTool? {
        let words=terms(recipe.name), fields=recipe.labels.map(terms)
        let body=arithmetic(recipe.code),taskID=task(words)
        for item in items {
            if item.id==recipe.id {return item}
            if let count=item.numberCount,count != recipe.labels.count {continue}
            if same(words,taskID:taskID,item) {return item}
            guard let other=item.factory,recipe.labels.count==other.labels.count else {continue}
            let previous=other.labels.map(terms)
            if fields==previous && body==arithmetic(other.code) {return item}
            // Common arithmetic and small synthetic examples recur in very
            // different domains. Require corroboration from every input.
            if recipe.tests.count==2,other.tests.count==2,recipe.tests.allSatisfy({other.tests.contains($0)}),
               !Set(words).isDisjoint(with:terms(other.name)),
               zip(fields,previous).allSatisfy({!Set($0).isDisjoint(with:$1)}) {return item}
        }
        return nil
    }
}
