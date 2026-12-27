import Foundation
import Combine

/// A router, not another chat session. Its only model dependency is an
/// optional loopback embedding client. It cannot create tools or run code.
@MainActor final class ToolAgent: ObservableObject {
    private static let preference="local.yorunge.toolAgent.semantic.v1"
    private let semantics:ToolSemantics?
    private let defaults:UserDefaults?
    private var generation=UUID()
    @Published private(set) var enabled:Bool
    @Published private(set) var candidates=[UUID]()
    @Published private(set) var indexed=0
    @Published private(set) var status="Bir istek yaz. Hangi aracın öne çıktığını burada görebilirsin."

    init(semantics:ToolSemantics?,defaults:UserDefaults?) {
        self.semantics=semantics
        self.defaults=defaults
        enabled=defaults?.object(forKey:Self.preference) as? Bool ?? true
    }
    func setEnabled(_ value:Bool) {
        generation=UUID()
        enabled=value
        defaults?.set(value,forKey:Self.preference)
        candidates=[]
        status=value ? "Sonraki istekte BGE-M3 ile anlam eşleştirmesi yapılacak.":"Adlar ve Türkçe komut kalıpları kullanılacak."
    }

    func canRank(_ prompt:String)->Bool {
        enabled && semantics != nil && prompt.utf8.count<=1024 && !prompt.contains(where:\.isNewline)
    }

    func record(_ request:ToolRequest,reason:String) {
        guard case .run(let tool,_,_)=request.destination else {return}
        generation=UUID()
        candidates=[tool.id]
        status=reason+" · "+tool.name
    }

    /// Do not retain prompts, input values, recipes or matching histories.
    func rank(_ prompt:String,tools:LocalTools) async -> ToolRanking {
        let id=UUID()
        generation=id
        guard let semantics,canRank(prompt) else {
            candidates=[]
            status="Ad ve komut kalıplarında kesin eşleşme yok."
            return ToolRanking()
        }
        status="Bu Mac’te anlam benzerliği aranıyor…"
        candidates=[]
        let result=await semantics.rank(prompt,items:tools.items)
        guard id==generation,enabled else {return ToolRanking()}
        guard !Task.isCancelled else {status="Eşleştirme durduruldu.";return ToolRanking()}
        indexed=result.indexed
        candidates=result.ids
        if !result.available {
            status="Anlam eşleştirmesi yapılamadı. Adlar ve komut kalıpları kullanılabilir."
        } else if result.ids.isEmpty {
            status="BGE-M3 yeterince yakın bir araç bulamadı."
        } else if result.confident != nil {
            status="Anlamı yakın bir araç öne çıktı. Doğrudan açmak için istek de açık olmalı."
        } else {
            status="\(result.ids.count) aday var. Kesin eşleşme olmadığı için otomatik açılmadı."
        }
        return result
    }

    static func direct(_ prompt:String,ranking:ToolRanking,tools:LocalTools)->ToolRequest? {
        guard ranking.available,ranking.indexed==tools.items.count,let id=ranking.confident,
              id==ranking.ids.first,let item=tools.items.first(where:{$0.id==id}),
              case .open(let tool,let input)=ToolPhrases.semantic(prompt,tool:item),tool==item else {return nil}
        return ToolRequest(.run(tool,input,nil))
    }

    /// Keep t1 for the calculator. Only valid, currently visible entries
    /// receive request-local IDs. Relevance scores never cross the wire.
    static func catalog(_ prompt:String,tools:LocalTools,ranked:[UUID])->ToolCatalog {
        let words=tools.catalog(for:prompt)
        guard !ranked.isEmpty else {return ToolCatalog(entries:words)}
        let related=ranked.prefix(8).compactMap { id in tools.items.first{$0.id==id} }
        var seen=Set<UUID>()
        let ordered=([tools.calculator]+related+words).filter{seen.insert($0.id).inserted}
        return ToolCatalog(entries:Array(ordered.prefix(32)))
    }
}
