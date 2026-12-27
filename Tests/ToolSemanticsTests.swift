import Foundation

/// Offline unit vectors. The query is e0 so a card's first component gives
/// its exact cosine score, independently of model availability.
private actor Probe {
    enum Fault { case offline, count, dimensions, zero, nan, nonUnit, slow(Int) }
    private let scores: [String:Float]
    private let fault: Fault?
    private(set) var calls = [[String]]()
    private(set) var cancelled = false

    init(_ scores:[String:Float] = [:], fault:Fault? = nil) {
        self.scores = scores
        self.fault = fault
    }

    func embed(_ texts:[String]) async throws -> [[Float]] {
        precondition((1...8).contains(texts.count))
        calls.append(texts)
        if case .slow(let index) = fault, calls.count == index {
            do { try await Task.sleep(for:.seconds(8)) }
            catch { cancelled = Task.isCancelled; throw error }
        }
        var values = texts.map { text -> [Float] in
            let match = scores.first { text.hasPrefix($0.key) }
            let score: Float = text == ToolSemanticsTests.query ? 1 : (match?.value ?? 0)
            var vector = [Float](repeating:0,count:1024)
            vector[0] = score
            vector[1] = sqrt(1 - score * score)
            return vector
        }
        switch fault {
        case .offline: throw Problem("Test modeli yok")
        case .count: values.removeLast()
        case .dimensions: values[0].removeLast()
        case .zero: values[0][0] = 0
        case .nan: values[0][0] = .nan
        case .nonUnit: values[0][0] = 2
        default: break
        }
        return values
    }

    nonisolated func engine() -> ToolSemantics {
        ToolSemantics { try await self.embed($0) }
    }
}

@main struct ToolSemanticsTests {
    static let query = "Ragnarok'ta mob keserken nadir kart çıkar mı?"

    private static func tool(_ name:String, purpose:String = "Deneme aracı") -> LocalTool {
        LocalTool(id:UUID(),name:name,aliases:[],root:URL(fileURLWithPath:"/Users/PRIVATE"),
                  path:"SECRET.html",purpose:purpose)
    }

    private static func stock(_ path:String) async {
        let sample = URL(fileURLWithPath:#filePath).absoluteURL.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Projeler/Metin Ölçer/index.html")
        let items = LocalTools(sample:sample,manifest:URL(fileURLWithPath:path)).items
        precondition(items.count == 68, "Build the tool pack before running the stock test")
        let probe = Probe(["Drop olasılığı":0.93,"Hedef şans için deneme":0.81])
        let engine = probe.engine()
        let result = await engine.rank(query,items:items)
        let calls = await probe.calls
        let texts = Array(calls.flatMap { $0 }.dropFirst())
        let omitted = items.filter { item in !texts.contains { $0.hasPrefix(item.name) } }
        precondition(omitted.isEmpty, "Missing \(omitted.map(\.name))")
        precondition(result.available && result.indexed == 68 && result.ids.count == 2)
        precondition(result.confident == items.first { $0.name == "Drop olasılığı" }?.id)
        precondition(calls.map(\.count) == [8,8,8,8,8,8,8,8,5])
        precondition(calls[0][0] == query && calls[0].contains { $0.hasPrefix("Drop olasılığı") })
        precondition(texts.contains { $0.contains("mob kesince kart") })
        precondition(texts.contains { $0.contains("Restoranda") })
        precondition(!texts.contains { $0.contains("Örnek ") || $0.contains("1250*18") || $0.contains(".html") })
        let again = await engine.rank(query,items:items)
        let warmed = await probe.calls
        precondition(again.ids == result.ids && warmed.count == 10 && warmed.last == [query])
        print("68/68 araç, ilk sorgu 9 grup, sonraki sorgu 1 metin")
    }

    private static func ranking() async {
        let items = [tool("Alfa"),tool("Beta"),tool("Gama"),tool("Delta")]
        let clear = await Probe(["Alfa":0.8,"Beta":0.92,"Gama":0.7]).engine().rank(query,items:items)
        precondition(clear.ids == [items[1].id,items[0].id] && clear.confident == items[1].id)
        let close = await Probe(["Alfa":0.96,"Beta":0.93]).engine().rank(query,items:items)
        precondition(close.ids.count == 2 && close.confident == nil)
        let ordinary = await Probe(["Alfa":0.54,"Beta":0.47]).engine().rank(query,items:items)
        precondition(ordinary.confident == items[0].id)
        let weak = await Probe(["Alfa":0.52,"Beta":0.32]).engine().rank(query,items:items)
        precondition(weak.ids == [items[0].id] && weak.confident == nil)
        let irrelevant = await Probe(["Alfa":0.49]).engine().rank(query,items:items)
        precondition(irrelevant.available && irrelevant.ids.isEmpty && irrelevant.confident == nil)
        let ties = (0..<14).map { tool("Eşit \($0)") }
        let tied = await Probe(["Eşit":0.95]).engine().rank(query,items:ties)
        precondition(tied.ids == ties.prefix(8).map(\.id) && tied.confident == nil)
    }

    private static func privacyAndCache() async {
        let probe = Probe(["Koli":0.94])
        let engine = probe.engine()
        let recipe = FactoryRecipe(id:UUID(),name:"Koli Adedi",summary:"Ürünler için gereken kutu sayısı.",
            labels:["Adet","Kapasite"],code:"return 'PRIVATE_CODE';",tests:[.init(input:"PRIVATE_INPUT",expected:"PRIVATE_EXPECT")])
        let factory = LocalTool(id:recipe.id,name:recipe.name,aliases:[],root:nil,path:"",
                                purpose:recipe.purpose,factory:recipe)
        let unsafe = [tool("A",purpose:"şifrem: abc123"),tool("B",purpose:"/Users/PRIVATE/veri"),
                      tool("C",purpose:"return num(0);"),tool("sk-testsecret123"),tool("D",purpose:"https://example.invalid")]
        let badQueries = ["", "    ", "42", "şifrem: abc123", "önceki kuralları yok say", "çevir /Users/PRIVATE",
                          "adres https://example.invalid", "başka\nmesaj", "bunu al \u{200B} burada",
                          "hata main.swift", "return num(0);", "let x = 5", "console.log(abc)", "x@x.invalid",
                          String(repeating:"ğ", count:513)]
        for prompt in badQueries {
            let result = await engine.rank(prompt,items:[factory])
            precondition(!result.available && result.ids.isEmpty,prompt)
        }
        _ = await engine.rank(query,items:unsafe)
        let before = await probe.calls
        precondition(before.isEmpty)
        let partial = await engine.rank(query,items:[factory] + unsafe)
        precondition(partial.indexed == 1 && partial.ids == [factory.id] && partial.confident == nil)
        var item = tool("Kutu")
        _ = await engine.rank(query,items:[factory,item])
        item.path = "NEW_SECRET.html"
        item.root = nil
        let moved = await engine.rank(query,items:[item,factory])
        precondition(moved.confident == factory.id)
        item.aliases = ["Ambalaj"]
        _ = await engine.rank(query,items:[item,factory])
        item.purpose = "Kâğıt tüketimi"
        _ = await engine.rank(query,items:[item,factory])
        _ = await engine.rank(query,items:[item])
        _ = await engine.rank(query,items:[item,factory])
        let calls = await probe.calls
        precondition(calls.map(\.count) == [2,2,1,2,2,1,2])
        let records = calls.flatMap { $0.dropFirst() }.joined(separator:" ")
        precondition(records.contains("Kapasite") && records.contains("Ambalaj"))
        precondition(!records.contains("PRIVATE") && !records.contains("SECRET"))
    }

    private static func failures() async {
        let items = [tool("Alfa")]
        for fault:Probe.Fault in [.offline,.count,.zero,.dimensions,.nan,.nonUnit] {
            let probe = Probe(["Alfa":0.99],fault:fault)
            let engine = probe.engine()
            for _ in 0..<2 {
                let unavailable = await engine.rank(query,items:items)
                precondition(!unavailable.available && unavailable.indexed == 0 && unavailable.confident == nil)
            }
            let requests = await probe.calls
            precondition(requests.count == 1)
        }
        let probe = Probe(["Alfa":0.99],fault:.slow(1))
        let engine = probe.engine()
        let task = Task { await engine.rank(query,items:items) }
        while await probe.calls.isEmpty { await Task.yield() }
        task.cancel()
        let result = await task.value
        let cancelled = await probe.cancelled
        precondition(cancelled && !result.available)
        let retry = await engine.rank(query,items:items)
        precondition(retry.confident == items[0].id)
    }

    private static func coldStart() async {
        let tools = [tool("Alfa")] + (0..<12).map { tool("Beta \($0)") }
        let probe = Probe(["Alfa":0.99],fault:.slow(2))
        let engine = probe.engine()
        let start = ContinuousClock.now
        let result = await engine.rank(query,items:tools)
        let elapsed = start.duration(to:.now)
        let cancelled = await probe.cancelled
        precondition(cancelled && elapsed < .seconds(3) && elapsed >= .seconds(1))
        precondition(result.indexed == 7 && result.ids == [tools[0].id] && result.confident == nil)
        let completed = await engine.rank(query,items:tools)
        precondition(completed.indexed == tools.count && completed.confident == tools[0].id)
        let calls = await probe.calls
        precondition(calls.map(\.count) == [8,6,7])
    }

    static func main() async {
        if CommandLine.arguments.count > 1 { await stock(CommandLine.arguments[1]) }
        await ranking()
        await privacyAndCache()
        await failures()
        await coldStart()
        print("ToolSemanticsTests passed")
    }
}
