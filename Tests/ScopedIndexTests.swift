import Foundation

private actor ScopedEncoder {
    static let unit: [Float] = [1] + [Float](repeating:0,count:1023)
    private var inputs = [String]()
    func encode(_ batch:[String]) -> [[Float]] {
        precondition((1...EmbeddingClient.batchSize).contains(batch.count))
        inputs += batch
        return Array(repeating:Self.unit,count:batch.count)
    }
    func take() -> [String] {
        defer {inputs=[]}
        return inputs
    }
}

@main struct ScopedIndexTests {
    private static func chat(_ ids:Range<Int>) -> ThreadData {
        var thread=ThreadData()
        thread.messages = ids.map {Post(user:true,body:"Kayıt \($0)",ready:true)}
        return thread
    }

    static func main() async throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent("Scope-"+UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:folder)}
        let disk=VectorCache(directory:folder)
        let fake=ScopedEncoder()
        let index=SemanticIndex(cache:disk,embed:{await fake.encode($0)})
        let query="Kayıt 2"

        // Warm one older result, leaving a cold gap between it and the newest 24.
        let seed=SearchCorpus(threads:[chat(0..<1)],persistent:true)
        _=try await index.search("Önce",in:seed)
        _=await fake.take()
        let scope=SearchCorpus(threads:[chat(0..<51)],persistent:true,autoRecall:true)
        let first=try await index.search(query,in:scope)
        let cold=await fake.take()
        precondition(cold == [query] + (27..<51).reversed().map {"Kayıt \($0)"})
        precondition(first.scanned==25 && first.reused==1 && first.limited)
        precondition(first.matches.count==12 && first.matches[0].text=="Kayıt 50")
        precondition(first.matches.allSatisfy { $0.score>1 && $0.score<1.10 })
        let warmGap=try await index.search("Kayıt 0",in:scope)
        precondition(warmGap.reused==25 && warmGap.scanned==49 && warmGap.limited)
        precondition(warmGap.matches[0].text=="Kayıt 0" && abs(warmGap.matches[0].score-1.1)<0.00001)
        let last=try await index.search(query,in:scope)
        precondition(last.reused==49 && last.scanned==51 && !last.limited && last.matches[0].text==query)

        // Manual searches have no 24-chunk budget. Neither scope replaces the
        // other. Queries and personal notes do not become cache entries.
        let manual=SearchCorpus(threads:[chat(100..<140)],notes:"Kişisel not",persistent:true)
        let other=try await index.search("Gizli sorgu",in:manual)
        precondition(other.scanned==41 && other.reused==0 && !other.limited)
        _=try await index.search("Kişisel",in:SearchCorpus(threads:[chat(200..<201)],notes:"Yeni not",
                                                          persistent:true,autoRecall:true))
        let cached=try disk.load()
        precondition(cached.count==92 && cached[SemanticText.key("Kayıt 0")] != nil)
        precondition(cached[SemanticText.key("Kayıt 100")] != nil && cached[SemanticText.key("Kayıt 200")] != nil)
        for text in ["Gizli sorgu","Kişisel not","Kişisel","Yeni not"] {
            precondition(cached[SemanticText.key(text)]==nil)
        }

        // The picker narrows the source before deduplication and embedding,
        // not only the displayed matches. Switching back must reuse vectors.
        let a=UUID(), b=UUID()
        var atlas=chat(300..<301), mira=chat(301..<302)
        atlas.projectID=a
        mira.projectID=b
        mira.messages.append(Post(user:true,body:"Kayıt 300",ready:true))
        let chats=[mira,atlas,chat(302..<303),ThreadData()]
        func scoped(_ scope:ProjectScope) -> SearchCorpus {
            .manual(chats,scope:scope,notes:"Özel not",persistent:true)
        }
        precondition(scoped(.all).threads.count==3 && scoped(.all).notes=="Özel not")
        precondition(scoped(.ungrouped).threads.map(\.id)==[chats[2].id] && scoped(.ungrouped).notes.isEmpty)
        precondition(scoped(.project(UUID())).threads.isEmpty)
        _=await fake.take()
        let atlasResult=try await index.search("Atlas",in:scoped(.project(a)))
        let sent=await fake.take()
        precondition(sent == ["Atlas","Kayıt 300"] && atlasResult.matches.map(\.threadID)==[atlas.id])
        let miraResult=try await index.search("Mira",in:scoped(.project(b)))
        precondition(miraResult.matches.count==2 && miraResult.matches.allSatisfy {$0.threadID==mira.id})
        let again=try await index.search("Tekrar",in:scoped(.project(a)))
        precondition(again.reused==1 && again.matches.first?.threadID==atlas.id)
        let kept=try disk.load()
        precondition(kept.count==94 && kept[SemanticText.key("Özel not")]==nil)

        // Clearing during a search must also stop results with no disk writes.
        do {
            _=try await index.search("Örnek",in:.demo) { done,total in
                if done==total {try! index.clear()}
            }
            fatalError("Stale transient results survived clear")
        } catch is CancellationError {}
        let empty=try disk.load()
        precondition(empty.isEmpty)

        // At capacity, an older cached exact match outside the most recent
        // 2,000 passages cannot appear. New entries still displace old scopes.
        var full = [String:[Float]]()
        for i in 0..<5000 { full[SemanticText.key("Kayıt \(i)")]=ScopedEncoder.unit }
        try disk.save(full)
        let large=SearchCorpus(threads:[chat(0..<2001)],persistent:true,autoRecall:true)
        let recent=try await index.search("Kayıt 0",in:large)
        precondition(recent.reused==2000 && recent.scanned==2000 && recent.limited)
        precondition(recent.matches.count==12 && recent.matches[0].text=="Kayıt 2000")
        let extra=SearchCorpus(threads:[chat(4999..<5002)],persistent:true,autoRecall:true)
        let added=try await index.search("Yeni",in:extra)
        precondition(!added.cacheIssue && added.reused==1 && added.scanned==3)
        let trimmed=try disk.load()
        precondition(trimmed.count==5000)
        for i in 4999..<5002 { precondition(trimmed[SemanticText.key("Kayıt \(i)")] != nil) }
        print("OK incremental auto recall, scoped cache preservation, fresh results, scores and storage bounds")
    }
}
