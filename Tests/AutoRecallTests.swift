import Foundation

private enum Scenario { case hit, remembered, miss, disabled, failure, cancel, edited }

private actor RecallEncoder {
    private(set) var input = [String]()
    private(set) var cancelled = false

    func encode(_ texts:[String], scenario:Scenario) async throws -> [[Float]] {
        input += texts
        if scenario == .failure { throw Problem("SAKLI hata ayrıntısı") }
        if scenario == .cancel {
            do { try await Task.sleep(nanoseconds:30_000_000_000) }
            catch { cancelled = true; throw error }
        }
        return texts.map { text in
            var v = [Float](repeating:0,count:EmbeddingClient.dimensions)
            // Only the answer matches. Its question must travel as context.
            let query = text.contains("hatırlıyor musun")
            let match = (scenario == .hit || scenario == .remembered) && text.contains("gök atlası")
            v[query || match ? 0 : 1] = 1
            return v
        }
    }
}

@main @MainActor struct AutoRecallTests {
    static let model = "synthetic/QwEn-7B"
    static let host = "192.168.7.8:1234"
    static let target = UnslothTarget(address:"http://192.168.7.8:8888/v1",model:model)
    static let prompt = "Projedeki hedefimi hatırlıyor musun?"
    static let past = "Uygulamanın amacı ne olacak?"
    static let reply = "Amacımız bir gök atlası çizmek."

    static func main() async throws {
        // Refuse to invoke a packaged launcher or a different test's fixture.
        let source = URL(fileURLWithPath:#filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/RecallFixture.py")
        guard let relay = Bundle.main.url(forResource:"evren-yerel",withExtension:"py"),
              try Data(contentsOf:relay) == Data(contentsOf:source) else { fatalError("Missing offline recall fixture") }

        let s = Studio(index:SemanticIndex(embed:{ _ in fatalError("Unexpected search") }))
        s.thread.model = model
        precondition(!s.profile.autoRecall && !s.autoRecallActive)
        s.profile.autoRecall = true
        for mode in Engine.allCases {
            s.thread.mode = mode
            precondition(s.autoRecallActive == (mode != .evren))
            s.thread.model = "unrelated"
            precondition(!s.autoRecallActive)
            s.thread.model = model
        }
        s.profile.rememberChats = false
        precondition(!s.autoRecallActive)

        try await checkWindow()
        try await check(.hit, mode:.unsloth)
        try await check(.remembered, mode:.unsloth)
        try await check(.hit, mode:.evrenLocal)
        try await check(.miss, mode:.unsloth)
        try await check(.disabled, mode:.evrenLocal)
        try await check(.failure, mode:.evrenLocal)
        try await check(.cancel, mode:.unsloth)
        try await check(.edited, mode:.evrenLocal)
        print("OK automatic Qwen recall, source isolation, consent, matched pair, fallback, cancellation and persistence")
    }

    static func checkWindow() async throws {
        let encoder = RecallEncoder()
        let index = SemanticIndex(embed:{ try await encoder.encode($0,scenario:.hit) })
        var current = ThreadData(mode:.evrenLocal,host:host,model:model)
        var old = current
        old.id = UUID()
        old.nickname = "SAKLI özel başlık"
        old.messages = [Post(user:true,body:past,ready:true),Post(user:false,body:reply,model:model,ready:true)]
        var other = old
        other.id = UUID()
        other.host = "192.168.7.9:1234"
        other.modified = old.modified.addingTimeInterval(60)
        other.messages = [Post(user:true,body:"SAKLI soru",ready:true),Post(user:false,body:"SAKLI yanıt",ready:true)]
        let last = try await Recall.prepare("Nerede kalmıştık?",current:current,saved:[old,other],index:index)
        let calls = await encoder.input
        precondition(calls.isEmpty && last.turns.count == 1 && last.turns.first?.answer == reply)
        precondition(!last.context.contains("SAKLI"))
        current.messages = old.messages
        for n in 1...8 {
            current.messages.append(Post(user:true,body:"Soru \(n)",ready:true))
            current.messages.append(Post(user:false,body:"Yanıt \(n)",model:model,ready:true))
        }
        let hit = try await Recall.prepare(prompt,current:current,saved:[],index:index)
        let sent = await encoder.input
        precondition(Set(sent) == [prompt,past,reply])
        precondition(hit.turns.count == 1 && hit.turns.first?.answer == reply)
    }

    private static func check(_ scenario:Scenario, mode:Engine) async throws {
        let files = FileManager.default
        let dir = files.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("Yorunge-recall-" + UUID().uuidString)
        defer { try? files.removeItem(at:dir) }
        let root = dir.appendingPathComponent("Project",isDirectory:true)
        let delivery = root.appendingPathComponent("delivery.txt")
        try files.createDirectory(at:root,withIntermediateDirectories:true)
        let store = LocalLibrary(directory:dir.appendingPathComponent("Library"))
        let encoder = RecallEncoder()
        let index = SemanticIndex(embed:{ try await encoder.encode($0,scenario:scenario) })
        let s = Studio(library:store,index:index)
        s.version = "test"
        s.profile.name = "Nehir"
        s.profile.instructions = "SAKLI profil notu"
        s.profile.autoRecall = scenario != .disabled
        precondition(!s.profile.shareWithModel)
        s.localModels = [model]
        s.serverUp = true
        s.applyUnslothProfile(target)

        let catalogEntry=try s.createProject(name:"Proje",root:root)
        func turn(_ question:String, _ answer:String) -> [Post] {
            [Post(user:true,body:question,ready:true),Post(user:false,body:answer,model:model,ready:true)]
        }
        func chat(_ posts:[Post]) -> ThreadData {
            ThreadData(mode:mode,host:host,model:model,unsloth:mode == .unsloth ? target : nil,
                       root:root,messages:posts,draft:"SAKLI taslak",projectID:catalogEntry.id,unslothAgent:mode == .unsloth ? false:nil)
        }
        var relevant = chat(turn(past, reply))
        relevant.nickname = "SAKLI özel başlık"
        relevant.messages[1].runs = [Activity(id:"tool",name:"read_file",label:"SAKLI araç",detail:"SAKLI çıktı")]
        var failed = chat(turn("SAKLI başarısız istek","SAKLI hata"))
        failed.messages[1].problem = "Başarısız"
        var unfinished = chat(turn("SAKLI yarım istek","SAKLI yarım yanıt"))
        unfinished.messages[1].ready = false
        var project = chat(turn("SAKLI başka proje","SAKLI proje yanıtı"))
        project.root = dir
        var separate = chat(turn("SAKLI başka grup","SAKLI başka yanıt"))
        separate.projectID = try s.createProject(name:"Başka").id
        var switched = chat(turn("SAKLI başka model isteği","SAKLI eski yanıt"))
        switched.messages[1].model = "synthetic/Qwen-8B"
        let sensitive = chat(turn("SAKLI özel soru","Parolam: SAKLI"))
        var backend = chat(turn("SAKLI başka bağlantı","SAKLI bağlantı yanıtı"))
        backend.mode = .local
        backend.unsloth = nil
        var server = chat(turn("SAKLI başka sunucu","SAKLI sunucu yanıtı"))
        var changed = chat(turn("SAKLI başka model","SAKLI model yanıtı"))
        changed.model = "synthetic/Qwen-8B"
        changed.messages[1].model = changed.model
        if mode == .unsloth {
            server.unsloth = UnslothTarget(address:"https://192.168.7.8:8888/v1",model:model)
            changed.unsloth = UnslothTarget(address:target.address,model:changed.model)
        } else { server.host = "192.168.7.9:1234" }
        s.saved = [relevant,chat(turn("Alakasız yemek sorusu","Alakasız yemek tarifi")),
                   failed,unfinished,project,separate,backend,server,changed,switched,sensitive]
        s.thread = chat(turn("Güncel soru","Güncel yanıt"))
        s.thread.draft = prompt
        precondition(s.ready && s.external && (s.isUnsloth || s.thread.mode == .evrenLocal))
        s.send()
        try await Task.sleep(nanoseconds:30_000_000)
        let before = await encoder.input
        precondition(s.showConsent && !s.active && before.isEmpty && !files.fileExists(atPath:delivery.path))
        s.showConsent = false
        if scenario == .remembered {
            s.rememberUnsloth()
            s.new()
            s.folder(root)
            s.thread.draft=prompt
            precondition(!s.needsConsent)
            s.send()
            precondition(!s.showConsent)
        } else {s.send(confirm:true)}
        precondition(s.active)
        if scenario == .cancel {
            for _ in 0..<200 {
                if await !encoder.input.isEmpty { break }
                try await Task.sleep(nanoseconds:10_000_000)
            }
            s.stop()
            for _ in 0..<200 {
                if await encoder.cancelled { break }
                try await Task.sleep(nanoseconds:10_000_000)
            }
            let cancelled = await encoder.cancelled
            precondition(cancelled && !s.active && !files.fileExists(atPath:delivery.path))
            precondition(s.thread.draft == prompt && s.thread.messages.count == 2)
            s.shutdown()
            return
        }
        if scenario == .edited { s.thread.draft = "Yeni taslak" }
        for _ in 0..<500 where s.active { try await Task.sleep(nanoseconds:10_000_000) }
        if scenario == .edited {
            precondition(!s.active && !files.fileExists(atPath:delivery.path))
            precondition(s.thread.draft == "Yeni taslak" && s.thread.messages.count == 2)
            s.shutdown()
            return
        }
        precondition(!s.active && s.thread.messages.count == (scenario == .remembered ? 2:4))
        let answer = s.thread.messages.last!
        precondition(answer.ready && answer.problem.isEmpty && answer.body == "Sınama tamamlandı.",
                     "Offline relay failed for \(mode), \(scenario): \(answer.problem)")
        precondition(s.thread.messages[s.thread.messages.count-2].body == prompt)
        let transcript = try String(contentsOf:delivery,encoding:.utf8)
        let input = await encoder.input
        let encoded = input.joined()
        precondition(!encoded.contains("SAKLI") && (scenario == .remembered || !encoded.contains("Güncel")))
        precondition(!transcript.contains("SAKLI") && !transcript.contains("Alakasız"))
        precondition(transcript.contains(prompt) && transcript.components(separatedBy:"Güncel soru").count == (scenario == .remembered ? 1:2))
        precondition(input.isEmpty == (scenario == .disabled))
        precondition(transcript.contains("Nehir") == (scenario != .disabled))
        let memory = answer.runs.first { $0.name == "memory" }
        precondition((memory == nil) == (scenario == .disabled))
        if scenario == .failure { precondition(memory?.status == "skipped") }
        if scenario == .hit || scenario == .remembered {
            precondition(encoded.contains(reply) && encoded.contains(prompt))
            precondition(transcript.contains(past) && transcript.contains(reply))
            precondition(memory?.detail.contains(reply) == true)
        } else {
            precondition(!transcript.contains(past) && !transcript.contains(reply))
        }
        s.shutdown()
        precondition(s.storageIssue.isEmpty)
        let restored = Studio(library:store,index:index)
        precondition(restored.profile.autoRecall == s.profile.autoRecall && restored.profile.name == "Nehir")
        precondition(restored.thread.messages.map(\.body) == (scenario == .remembered ? [prompt,answer.body] : ["Güncel soru","Güncel yanıt",prompt,answer.body]))
        precondition(restored.thread.messages.allSatisfy { $0.runs.isEmpty })
    }
}
