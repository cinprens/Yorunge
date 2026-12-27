import Foundation

/// Test double for the BGE-M3 client. Only the query and the box card share
/// a direction. The real ranker still has to index and compare every card.
private actor KitchenEmbeddings {
    let query = "7 12 ile kutunun adedini hesapla."
    private(set) var received = [String]()

    func embed(_ texts:[String]) -> [[Float]] {
        received += texts
        return texts.map { text in
            var vector = [Float](repeating:0, count:EmbeddingClient.dimensions)
            vector[text == query || text.hasPrefix("Kutu Adedi") ? 0 : 1] = 1
            return vector
        }
    }
}

/// Test the real Studio and both native children. The Python harness supplies
/// one synthetic loopback server and an otherwise empty temporary directory.
@main @MainActor struct ToolKitchenTests {
    private static func wait(_ studio:Studio, _ step:String, until ready:()->Bool) async throws {
        for _ in 0..<800 {
            if ready() {return}
            try await Task.sleep(for:.milliseconds(20))
        }
        throw Problem("\(step) zaman aşımı. \(studio.phase) \(studio.note) \(studio.kitchen.phase) \(studio.kitchen.status)")
    }

    private static func mainTurn(_ s:Studio, _ prompt:String) async throws {
        let count=s.thread.messages.count
        s.toolRequest=nil
        s.thread.draft=prompt
        precondition(s.pendingTool==nil && !s.needsConsent && s.ready)
        s.send()
        precondition(s.active && !s.showConsent && !s.kitchen.background)
        try await wait(s,"Ana sohbet") {!s.active}
        guard s.thread.messages.count==count+2,let post=s.thread.messages.last,
              !post.user,post.ready,post.problem.isEmpty else {
            throw Problem("Ana görev başarısız. \(s.thread.messages.last?.problem ?? s.note)")
        }
    }

    private static func kitchenTurn(_ s:Studio, _ prompt:String) async throws {
        let k=s.kitchen
        k.draft=prompt
        k.send()
        precondition(k.busy && !k.background && k.draft.isEmpty && !s.active)
        try await wait(s,"Mutfak sohbeti") {!k.busy}
    }

    private static func checkRun(_ s:Studio, _ recipe:FactoryRecipe, input:String, result:String) async throws {
        guard case .run(let tool,let value,nil)=s.toolRequest?.destination,
              tool.factory==recipe,tool.id==recipe.id,value==input else {
            throw Problem("Beklenen araç açılmadı. \(s.kitchen.status)")
        }
        let actual=try await recipe.run(recipe.arguments(value))
        precondition(actual==result)
        s.toolRequest=nil
    }

    private static func discovery(_ s:Studio, _ fixture:URL) async throws {
        let k=s.kitchen
        precondition(k.automatic && k.target?.onMac==true && !s.needsConsent)
        let prompt="kutularda 376 paket ve her pakette 29 ürün var, Deniz toplam adedi hesapla."
        guard let hint=ToolKitchen.hint(for:prompt) else {throw Problem("İpucu alınamadı.")}
        precondition(hint.contains("paket") && !hint.contains("deniz") && !hint.contains(where:\.isNumber))
        precondition(ToolKitchen.hint(for:"Deniz için kutuları grupla ve toplam adedi hesapla")?.contains("deniz")==false)
        for text in ["parolam gizli maliyeti hesapla", "hesapla a@example.test", "hesapla /tmp/belge.txt",
                     "sonucu hesapla\nbelge içeriği", "Merhaba nasılsın?"] {
            precondition(ToolKitchen.hint(for:text)==nil)
        }
        k.draft="MUTFAK_TASLAK"
        try await mainTurn(s,prompt)
        precondition(k.busy && k.background && k.chat.isEmpty && s.thread.messages.last?.body=="ANA_YANIT 10904")
        s.thread.draft="ANA_TASLAK"
        try await wait(s,"Otomatik üretim") {!k.busy}
        guard k.recipes.count==1,let recipe=k.recipes.first,recipe.name=="Kutu Adedi" else {
            throw Problem("İlk tarif kaydedilmedi. \(k.status) \(k.warning)")
        }
        precondition(k.feed.count==1 && k.feed.first?.toolID==recipe.id && k.chat.isEmpty)
        precondition(k.draft=="MUTFAK_TASLAK" && s.thread.draft=="ANA_TASLAK" && s.toolRequest==nil)
        precondition(s.localTools.items.contains{$0.factory==recipe} && s.thread.messages.count==2)
        try await recipe.verify()

        // Numeric shortcut bypasses the model. A natural-language selection
        // on the next turn goes through the real main worker exactly once.
        s.thread.draft="Kutu Adedi 6 7"
        s.send()
        precondition(!s.active && s.thread.messages.count==2)
        try await checkRun(s,recipe,input:"6|7",result:"42")
        try await mainTurn(s,"Yedi kolide altışar parça var. Toplamı bul.")
        try await checkRun(s,recipe,input:"7|6",result:"42")
        precondition(!k.busy && k.feed.count==1)

        try await mainTurn(s,"Deneme hesabı için gizli maliyeti hesapla.")
        precondition(!k.busy)
        try await mainTurn(s,"film sürelerini kıyasla.")
        precondition(k.background)
        try await wait(s,"YOK yanıtı") {!k.busy}
        precondition(k.recipes==[recipe] && k.feed.count==1 && k.chat.isEmpty)
        k.observe("film sürelerini kıyasla.")
        precondition(!k.busy)

        // Block the actual response, not merely the debounce timer.
        try await mainTurn(s,"raf dizilimini grupla.")
        try await wait(s,"Arka plan isteği") {
            FileManager.default.fileExists(atPath:fixture.appendingPathComponent("automatic.waiting").path)
        }
        precondition(k.busy && k.background)
        try await mainTurn(s,"Sadece selam ver.")
        precondition(!k.busy && k.recipes==[recipe] && k.feed.count==1 && k.draft=="MUTFAK_TASLAK")
        precondition(s.thread.messages.last?.body=="Selam." && s.toolRequest==nil)
    }

    private static func manual(_ s:Studio, _ fixture:URL) async throws {
        let k=s.kitchen
        s.thread.draft="ANA_TASLAK"
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.sortedKeys]
        let before=try encoder.encode(s.thread)
        try await kitchenTurn(s,"Bir ölçü aracı önerir misin?")
        precondition(k.chat.count==2 && k.chat.last?.body=="Hangi ölçüleri kullanacaksın?")
        try await kitchenTurn(s,"Çerçeve için en ve boy kullan. Değerler 13 ve 17.")
        guard k.recipes.count==2,let frame=k.recipes.last,frame.name=="Çerçeve Çevresi" else {
            throw Problem("Manuel tarif kaydedilmedi. \(k.status) \(k.warning)")
        }
        precondition(k.chat.count==4 && k.chat.last?.toolID==frame.id && !k.background)
        try await checkRun(s,frame,input:"13|17",result:"60")
        let saved=k.recipes
        try await kitchenTurn(s,"Yetkisiz çağrı denemesi.")
        precondition(k.chat.last?.failed==true && s.review==nil && k.recipes==saved)

        // Both drafts fail their second real JavaScript test. The fixture
        // checks the one repair request and rejects any additional attempt.
        let count=k.chat.count
        try await kitchenTurn(s,"Bozuk hesap örneğini dene.")
        precondition(k.chat.count==count+2 && k.chat.last?.failed==true && k.status.contains("eklenmedi"))
        precondition(k.recipes==saved && !s.localTools.items.contains{$0.name=="Çifte Ölçek"})

        k.draft="Durdurulacak deneme."
        k.send()
        try await wait(s,"Durdurma isteği") {
            FileManager.default.fileExists(atPath:fixture.appendingPathComponent("manual.waiting").path)
        }
        let stopped=k.log
        precondition(k.busy && k.chat.last?.user==true)
        k.stop()
        try Data().write(to:fixture.appendingPathComponent("manual.release"))
        try await wait(s,"Geç cevap") {
            FileManager.default.fileExists(atPath:fixture.appendingPathComponent("manual.done").path)
        }
        try await Task.sleep(for:.milliseconds(150))
        let after=try encoder.encode(s.thread)
        precondition(!k.busy && k.log==stopped && k.recipes==saved && k.feed.count==1 && k.warning.isEmpty)
        precondition(before==after && s.toolRequest==nil && !s.active)
    }

    private static func upgrades(_ s:Studio, box:FactoryRecipe) async throws {
        let k=s.kitchen
        let ids=k.recipes.map(\.id)
        let feedCount=k.feed.count
        s.thread.draft="ANA_TASLAK"
        k.draft="MUTFAK_TASLAK"
        func observe(_ prompt:String) async throws {
            // Rank another tool first. An upgrade must still target t2.
            k.observe(prompt,ranked:Array(ids.suffix(1)))
            precondition(k.busy && k.background)
            try await wait(s,"Otomatik bakım") {!k.busy}
            precondition(k.recipes.map(\.id)==ids && s.localTools.items.compactMap(\.factory)==k.recipes)
            precondition(k.draft=="MUTFAK_TASLAK" && s.thread.draft=="ANA_TASLAK")
            precondition(k.chat.isEmpty && s.thread.messages.isEmpty && s.toolRequest==nil)
        }

        let request="Kutu Adedi aracını geliştir ve negatif değerleri reddet."
        try await observe(request)
        guard let updated=k.recipes.first(where:{$0.id==box.id}),updated.code != box.code else {
            throw Problem("Araç yerinde güncellenmedi. \(k.status)")
        }
        precondition(updated.name==box.name && updated.labels==box.labels && updated.tests==box.tests)
        precondition(updated.allTests==box.allTests+[.init(input:"0|9",expected:"0"),.init(input:"11|12",expected:"132")])
        precondition(k.feed.count==feedCount+1 && k.feed.last?.toolID==box.id && k.feed.last?.failed==false)
        try await updated.verify()
        let saved=k.recipes
        k.observe(request)
        precondition(!k.busy && k.recipes==saved)

        try await observe("Kutu Adedi aracını güncelle ve ondalık değerleri destekle.")
        precondition(k.feed.count==feedCount+2 && k.feed.last?.failed==true && k.recipes==saved)
        try await observe("ambalaj içeriğinin toplamını hesapla.")
        precondition(k.feed.count==feedCount+3 && k.feed.last?.operation=="Mevcut araç")
        precondition(k.feed.last?.toolID==box.id && k.recipes==saved)
        k.observe("7 kolide 12 parça toplam kaç eder?")
        precondition(!k.busy)
        s.thread.draft="Kutu Adedi 11 12"
        s.send()
        try await checkRun(s,updated,input:"11|12",result:"132")
    }

    static func main() async throws {
        let args=CommandLine.arguments
        guard args.count==3,let port=UInt16(args[1]),port>0 else {throw Problem("Python yerel test sunucusu gerekli.")}
        let fixture=URL(fileURLWithPath:args[2],isDirectory:true).resolvingSymlinksInPath()
        guard fixture.lastPathComponent.hasPrefix("YorungeKitchen-"),
              fixture.deletingLastPathComponent().path==FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path
        else {throw Problem("Geçici test dizini gerekli.")}
        let directory=fixture.appendingPathComponent("Mutfak",isDirectory:true)
        let suite="local.yorunge.kitchen.test."+UUID().uuidString
        let defaults=UserDefaults(suiteName:suite)!
        defer {defaults.removePersistentDomain(forName:suite)}
        func fresh(toolSemantics:ToolSemantics? = nil) -> Studio {
            let studio=Studio(index:SemanticIndex(embed:{_ in fatalError("Unexpected embeddings")}),
                              consentDefaults:defaults,kitchenDirectory:directory,toolSemantics:toolSemantics)
            studio.thread=ThreadData(mode:.local,host:"127.0.0.1:\(port)",model:"kitchen-fixture",agent:true)
            studio.localModels=[studio.thread.model]
            studio.serverUp=true
            studio.profile.name="PROFIL_IZI"
            studio.profile.shareWithModel=true
            return studio
        }
        let s=fresh()
        defer {s.kitchen.stop();if s.active {s.stop()}}
        try await discovery(s,fixture)
        try await manual(s,fixture)
        let restored=fresh()
        precondition(restored.kitchen.recipes==s.kitchen.recipes && restored.kitchen.recipes.count==2)
        precondition(restored.kitchen.log.map(\.id)==s.kitchen.log.map(\.id))
        precondition(restored.kitchen.feed.count==1 && restored.kitchen.warning.isEmpty)
        precondition(restored.localTools.items.compactMap(\.factory)==s.kitchen.recipes)
        let stored=try String(contentsOf:directory.appendingPathComponent("tools.json"),encoding:.utf8)
        for trace in ["13|17","PROFIL_IZI","Deniz","ANA_TASLAK","ANA_YANIT","Çifte Ölçek"] {
            precondition(!stored.contains(trace))
        }
        restored.kitchen.clearChat()
        precondition(restored.kitchen.chat.isEmpty && restored.kitchen.feed.count==1)

        // The fixture expects only maintenance calls after this point.
        // Any LLM request from semantic routing fails the Python test.
        let probe=KitchenEmbeddings()
        let routed=fresh(toolSemantics:ToolSemantics(embed:{await probe.embed($0)}))
        guard let box=routed.kitchen.recipes.first(where:{$0.name=="Kutu Adedi"}) else {
            throw Problem("Kayıtlı kutu aracı bulunamadı.")
        }
        routed.thread.draft=probe.query
        precondition(routed.pendingTool==nil && routed.ready && !routed.needsConsent)
        routed.send()
        precondition(routed.active && routed.recalling)
        try await wait(routed,"Anlamsal araç seçimi") {!routed.active}
        let received=await probe.received
        precondition(received.first==probe.query && received.contains{$0.hasPrefix(box.name)})
        precondition(!received.contains{$0.contains("PROFIL_IZI") || $0.contains("return num(")})
        precondition(routed.toolAgent.indexed==routed.localTools.items.count && routed.toolAgent.candidates==[box.id])
        precondition(routed.thread.draft.isEmpty && routed.thread.messages.isEmpty && !routed.kitchen.busy)
        try await checkRun(routed,box,input:"7|12",result:"84")
        let order=ToolAgent.catalog("deneme",tools:routed.localTools,ranked:[box.id,box.id,UUID()])
        precondition(order.entries.first?.calculator==true && order.entries[1].id==box.id)
        precondition(order.entries.filter{$0.id==box.id}.count==1)
        precondition(!String(describing:order.wire).contains("return num("))

        // A local semantic match can work with the chat server down. A stop
        // or a changed draft during matching must never launch a stale tool.
        routed.serverUp=false
        routed.thread.draft=probe.query
        routed.send()
        routed.stop()
        precondition(!routed.active && routed.thread.draft==probe.query && routed.toolRequest==nil)
        routed.send()
        routed.thread.draft="yeni taslak"
        try await wait(routed,"Taslak değişimi") {!routed.active}
        precondition(routed.thread.draft=="yeni taslak" && routed.toolRequest==nil)
        routed.thread.draft=probe.query
        routed.send()
        try await wait(routed,"Sohbet modeli olmadan eşleşme") {!routed.active}
        try await checkRun(routed,box,input:"7|12",result:"84")
        let oldCount=await probe.received.count
        routed.toolAgent.setEnabled(false)
        routed.thread.draft=probe.query
        routed.send()
        let newCount=await probe.received.count
        precondition(!routed.active && routed.toolRequest==nil && newCount==oldCount && routed.thread.messages.isEmpty)
        precondition(!fresh().toolAgent.enabled)
        routed.thread.draft="Kutu Adedi 7 12"
        routed.send()
        try await checkRun(routed,box,input:"7|12",result:"84")
        let maintenance=fresh()
        try await upgrades(maintenance,box:box)
        let reloaded=fresh()
        precondition(reloaded.kitchen.recipes==maintenance.kitchen.recipes)
        precondition(reloaded.localTools.items.compactMap(\.factory)==maintenance.kitchen.recipes)
        reloaded.kitchen.observe("ambalaj içeriğinin toplamını hesapla.")
        precondition(!reloaded.kitchen.busy)
        print("OK • Kitchen discovery, runtime, reuse, routing, privacy, cancellation, upgrades and deduplication")
    }
}
