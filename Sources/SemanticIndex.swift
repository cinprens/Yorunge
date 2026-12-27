import Foundation

/// Only visible, finalized message text is eligible. A result points to its
/// source, so the UI never needs to reconstruct chat history from a cache.
struct MemoryPassage: Identifiable, Sendable {
    let id = UUID()
    let threadID: UUID?
    let postID: UUID?
    let title: String
    let label: String
    let text: String
    var score: Float = 0
    var key: String { SemanticText.key(text) }
}

struct MemoryResults: Sendable {
    let matches: [MemoryPassage]
    let scanned: Int
    let reused: Int
    let elapsedMS: Int
    let limited: Bool
    let cacheIssue: Bool
}

struct SearchCorpus: Sendable {
    let threads: [ThreadData]
    var notes = ""
    var persistent = false
    var sample = false
    var autoRecall = false

    // Apply the scope before chunking, deduplication and embedding. A scoped
    // search never includes profile notes, even after switching from All.
    static func manual(_ chats:[ThreadData], scope:ProjectScope, notes:String = "", persistent:Bool = false) -> Self {
        let eligible = chats.filter {!$0.messages.isEmpty && scope.includes($0)}
        return Self(threads:eligible,notes:scope == .all ? notes:"",persistent:persistent)
    }

    // Also used by the in-app diagnostic. No account, chat or profile data.
    static let examples = [
        "Uygulamayı kapatıp yeniden açınca geçen haftaki mesajlarımı ve yazdığım taslağı bulamıyorum.",
        "Projede dosya düzenlemek ya da terminal komutu çalıştırmak için önce kullanıcıdan izin iste.",
        "Mutfakta akşam yemeği için mercimek çorbası pişirdim.",
        "Birincil ajanın alt görevleri aynı anda iki yardımcıya dağıtmasını istiyorum.",
        "Metin üretim hızını ve ilk token gelene kadar geçen süreyi ekranda göster.",
        "Bağlantı ayarları değişince oturumlar eski sunucuya bağlı kalsın."
    ]
    static let demoQuery = "Yörünge önceki konuşmalarımı nasıl hatırlayacak?"
    static var demo:Self {Self(threads:[],sample:true)}

    func passages(limit: Int) throws -> ([MemoryPassage],Bool) {
        if sample {
            return (Self.examples.enumerated().map { i, text in
                MemoryPassage(threadID:nil,postID:nil,title:"Örnek metin \(i+1)",label:"Deneme",text:text)
            },false)
        }
        var result = [MemoryPassage]()
        var seen = Set<String>()
        for text in SemanticText.chunks(notes) where seen.insert(text).inserted {
            if result.count >= limit {return (result,true)}
            result.append(MemoryPassage(threadID:nil,postID:nil,title:"Kişisel notlar",label:"Profil",text:text))
        }
        for thread in threads.sorted(by:{$0.modified > $1.modified}) {
            let title = thread.title
            for post in thread.messages.reversed() where post.ready && post.problem.isEmpty {
                try Task.checkCancellation()
                for text in SemanticText.chunks(post.body) where seen.insert(text).inserted {
                    if result.count >= limit {return (result,true)}
                    result.append(MemoryPassage(threadID:thread.id,postID:post.id,title:title,
                                                label:post.user ? "Sen":"Asistan",text:text))
                }
            }
        }
        return (result,false)
    }
}

/// Searches run outside the main actor. Deleting history advances the cache
/// generation under the same lock as publication. An older, cancelled query
/// cannot recreate a deleted cache when its last embedding arrives.
final class SemanticIndex: @unchecked Sendable {
    typealias Embed = @Sendable ([String]) async throws -> [[Float]]
    typealias Progress = @Sendable (Int,Int) async -> Void
    private let disk: VectorCache?
    private let encode: Embed
    private let lock = NSLock()
    private static let capacity = 5000
    private var generation = 0
    private var resident: [String:[Float]]?
    private var checkedPosts = [UUID:(digest:String,eligible:Bool)]()

    // Reuse the safety check only while the exact bytes of a post are unchanged.
    // Never store a rejected post or its fingerprint in the persistent cache.
    func eligible(_ post:Post) -> Bool {
        guard post.body.utf8.count<=65536 else {return false}
        let digest=SemanticText.key(post.body)
        let (id,old)=lock.withLock {(generation,checkedPosts[post.id])}
        if let old,old.digest==digest {return old.eligible}
        let ok=MemoryPrivacy.eligible(post.body)
        lock.withLock {
            guard id==generation else {return}
            if checkedPosts.count>=Self.capacity {checkedPosts.removeAll(keepingCapacity:true)}
            checkedPosts[post.id]=(digest,ok)
        }
        return ok
    }

    init(cache:VectorCache? = nil, embed:@escaping Embed = {try await EmbeddingClient().embed($0)}) {
        disk=cache
        encode=embed
    }
    func clear() throws {
        try lock.withLock {
            generation += 1
            resident=nil
            checkedPosts.removeAll()
            try disk?.clear()
        }
    }
    private func snapshot(persist:Bool) -> (Int,[String:[Float]],Bool) {
        lock.withLock {
            generation += 1
            guard persist, let disk else {return (generation,[:],false)}
            if let resident {return (generation,resident,false)}
            do {
                let existing=try disk.load()
                resident=existing
                return (generation,existing,false)
            } catch {
                // The cache is disposable. Rebuild from the private chat archive.
                return (generation,[:],true)
            }
        }
    }
    private func publish(_ vectors:[String:[Float]], id:Int) throws -> Bool {
        try lock.withLock {
            try Task.checkCancellation()
            guard id == generation else {throw CancellationError()}
            do {try disk?.save(vectors);resident=vectors;return true}
            catch {return false}
        }
    }
    private func checkCurrent(_ id:Int) throws {
        try Task.checkCancellation()
        guard lock.withLock({generation == id}) else {throw CancellationError()}
    }

    func search(_ raw:String, in corpus:SearchCorpus,
                progress: @escaping Progress = {_,_ in}) async throws -> MemoryResults {
        let started = DispatchTime.now().uptimeNanoseconds
        let query = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !query.isEmpty, query.utf8.count <= 2048 else {throw Problem("En fazla 2 KB uzunluğunda bir arama yaz.")}
        let persist = corpus.persistent && !corpus.sample && disk != nil
        let (version,prior,damaged) = snapshot(persist:persist)
        let (eligible,capped) = try corpus.passages(limit:corpus.autoRecall ? 2000 : Self.capacity)
        try checkCurrent(version)
        guard !eligible.isEmpty else {throw Problem("Henüz aranacak mesaj yok. Örneklerle deneyebilirsin.")}
        var passages = [MemoryPassage]()
        var vectors = [[Float]]()
        var pending = [Int]()
        var next = [String:[Float]]()
        // Keep the original recency order, including warm entries that follow
        // the cold budget. Deferred chunks never enter the ranking input.
        for source in eligible {
            // Notes are opt-in, transient, and never looked up or stored on disk.
            let key = source.postID != nil && !prior.isEmpty ? source.key : nil
            if let key, let vector=prior[key] {
                vectors.append(vector)
                next[key]=vector
            } else {
                if corpus.autoRecall && pending.count >= 24 {continue}
                pending.append(passages.count)
                vectors.append([])
            }
            passages.append(source)
        }
        let limited = capped || passages.count < eligible.count
        let reused = passages.count - pending.count
        await progress(reused,passages.count)
        var done = reused
        var queryVector = [Float]()
        let batchSize = EmbeddingClient.batchSize
        // Combine the query with the first group to avoid an extra round trip
        // for a small library. Even with a fully warm cache, embed the query.
        var offset = 0
        repeat {
            try checkCurrent(version)
            let first = queryVector.isEmpty
            let end = min(pending.count,offset+batchSize-(first ? 1:0))
            let ids = pending[offset..<end]
            let input = (first ? [query]:[]) + ids.map {passages[$0].text}
            let response = try await encode(input)
            try checkCurrent(version)
            guard response.count == input.count else {throw Problem("Eksik arama yanıtı.")}
            if first {queryVector = response[0]}
            for (i,vector) in zip(ids,response.suffix(ids.count)) {
                vectors[i]=vector
                if persist && passages[i].postID != nil {next[passages[i].key]=vector}
            }
            done += ids.count
            await progress(done,passages.count)
            offset=end
        } while offset < pending.count
        var failed = false
        if persist && (damaged || next.count > reused) {
            // A search can see only one project or a subset of chats. Prefer
            // those entries but retain other scopes until capacity is reached.
            for (key,vector) in prior {
                if next.count == Self.capacity {break}
                next[key]=vector
            }
            failed = try !publish(next,id:version)
        }
        try checkCurrent(version)
        let entries = passages.indices.map { (text:passages[$0].text,vector:vectors[$0]) }
        let ranked = SemanticText.rank(query:query,vector:queryVector,entries:entries)
        let cutoff = max(Float(0.48),(ranked.first?.score ?? 0)-0.10)
        var seen = Set<UUID>()
        var hits = [MemoryPassage]()
        for row in ranked where row.score >= cutoff {
            var source = passages[row.index]
            if let post=source.postID, !seen.insert(post).inserted {continue}
            source.score = min(1.10,max(0,row.score))
            hits.append(source)
            if hits.count == 12 {break}
        }
        let elapsed = (DispatchTime.now().uptimeNanoseconds-started)/1_000_000
        try checkCurrent(version)
        return MemoryResults(matches:hits,scanned:passages.count,reused:reused,elapsedMS:Int(elapsed),
                             limited:limited,cacheIssue:failed)
    }
}
