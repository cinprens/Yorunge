import Foundation

/// An accepted tool keeps its identity, input order and earlier assertions.
/// Neither a new model answer nor a successful self-test can discard them.
enum ToolMaintenance {
    static func check(_ draft:FactoryRecipe, previous:FactoryRecipe?=nil, original:FactoryRecipe?=nil,
                      input:String="") async throws -> FactoryRecipe {
        try Task.checkCancellation()
        try draft.validate()
        var candidate=draft
        if let old=previous ?? original {
            guard draft.labels.map(ChatProject.nameKey)==old.labels.map(ChatProject.nameKey),
                  ChatProject.nameKey(draft.name)==ChatProject.nameKey(old.name) else {
                throw Problem("Araç adı, alanlar veya sıraları değişti. Önceki tanımı koru.")
            }
            candidate=FactoryRecipe(id:old.id,name:old.name,summary:draft.summary,labels:old.labels,
                                    code:draft.code,tests:old.tests)
            candidate.origins=old.origins
            var cases=old.allTests
            for example in draft.allTests {
                if let test=cases.first(where:{$0.input==example.input}) {
                    guard test.expected==example.expected else {throw Problem("Önceki testin beklenen sonucu değiştirilemez.")}
                } else {cases.append(example)}
            }
            candidate.regression=cases.count>2 ? Array(cases.dropFirst(2)):nil
        }
        try candidate.validate()
        let passed:Int
        var fixed=false
        do {passed=try await ToolQuality.verify(candidate)}
        catch {
            try Task.checkCancellation()
            guard let corrected=ToolQuality.repair(candidate) else {throw error}
            candidate=corrected
            passed=try await ToolQuality.verify(candidate)
            fixed=true
        }
        try Task.checkCancellation()
        if !input.isEmpty {_=try await candidate.run(candidate.arguments(input))}
        try Task.checkCancellation()
        candidate.audit = .init(passed:passed,repaired:fixed || original != nil || candidate.audit?.repaired==true)
        return candidate
    }

    static func due(_ recipe:FactoryRecipe)->Bool {
        guard let audit=recipe.audit,audit.version==FactoryRecipe.Audit.current else {return true}
        return Date().timeIntervalSince(audit.updated) > 7*86400
    }

    static func requested(_ text:String)->Bool {
        let key=ChatProject.nameKey(text)
        return key.range(of:#"\b(?:(?:gelistir|iyilestir|genislet|guncelle|duzelt|ekle|destekle)(?:in|ir|r|sin|yelim|elim|sene|sana|leyelim|ebilir|yebilir)?|hata|hatali|hatasi|yanlis|eksik|bozuk|algilamiyor|calismiyor)\b"#,options:.regularExpression) != nil &&
            key.range(of:#"\b(?:gelistirme|iyilestirme|duzeltme|ekleme|yapma|degistirme|istemem|istemiyorum|olusturma|guncelleme|hatasiz|gerek yok|hata yok|hata kalmadi)\b"#,options:.regularExpression)==nil
    }

    static func named(_ text:String,in items:[LocalTool])->LocalTool? {
        let key=" "+ChatProject.nameKey(text).split(whereSeparator:{!$0.isLetter && !$0.isNumber}).joined(separator:" ")+" "
        let matching=items.filter { item in
            guard item.factory != nil else {return false}
            let name=ChatProject.nameKey(item.name).split(whereSeparator:{!$0.isLetter && !$0.isNumber}).joined(separator:" ")
            return !name.isEmpty && [" ","ni ","nu ","yi ","yu ","i ","u ","na ","ne ","nda ","nde ","nin ","nun "].contains{key.contains(" "+name+$0)}
        }
        return matching.count==1 ? matching.first:nil
    }

    static func catalog(_ menu:ToolCatalog,revising recipe:FactoryRecipe?,tools:LocalTools)->ToolCatalog {
        guard let recipe,let entry=tools.items.first(where:{$0.factory==recipe}) else {return menu}
        let other=menu.entries.filter{!$0.calculator && $0.id != recipe.id}
        return ToolCatalog(entries:[tools.calculator,entry]+other.prefix(30))
    }
}
