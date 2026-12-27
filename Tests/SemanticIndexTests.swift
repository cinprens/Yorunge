import Foundation

private actor FakeEncoder {
    private(set) var calls = [[String]]()
    func run(_ input:[String]) -> [[Float]] {
        precondition(input.count <= 8 && input.count > 0)
        calls.append(input)
        return input.map { text in
            var v = [Float](repeating:0,count:1024)
            v[text.contains("izin") || text.contains("onay") ? 0:1]=1
            return v
        }
    }
}

@main struct SemanticIndexTests {
    @MainActor static func main() async throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent("Search-"+UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:folder)}
        let cache=VectorCache(directory:folder)
        let fake=FakeEncoder()
        let index=SemanticIndex(cache:cache,embed:{await fake.run($0)})
        var thread=ThreadData()
        let question=Post(user:true,body:"Terminal önce izin istesin.",ready:true)
        let reply=Post(user:false,body:"Tamam.",runs:[Activity(id:"test",name:"read_file",label:"SECRET")],ready:true)
        thread.draft="PRIVATE DRAFT"
        thread.messages = [question,reply,Post(user:true,body:question.body,ready:true),
                           Post(user:false,body:"unpublished",problem:"stopped",ready:true),
                           Post(user:true,body:"Q",ready:true),Post(user:false,body:"incomplete")]
        var source=SearchCorpus(threads:[thread],persistent:true)
        let q="Komut onay ekranı"
        let first=try await index.search(q,in:source)
        precondition(first.scanned == 3 && first.reused == 0)
        precondition(first.matches.count == 1 && first.matches[0].text == question.body)
        let calls=await fake.calls
        precondition(calls.count==1 && Set(calls[0])==Set([q,question.body,reply.body,"Q"]))
        let cached=try cache.load()
        precondition(cached.count==3 && cached[SemanticText.key(q)] == nil)
        let reloaded=SemanticIndex(cache:cache,embed:{await fake.run($0)})
        source.notes="Notum: her zaman izin iste"
        let second=try await reloaded.search(q,in:source)
        precondition(second.scanned==4 && second.reused==3 && second.matches.count==2)
        let secondCalls=await fake.calls
        precondition(secondCalls.last==[q,source.notes])
        let disk=try cache.load()
        precondition(disk.count==3 && disk[SemanticText.key(source.notes)]==nil)
        let app=Studio(index:reloaded)
        app.saved=[thread]
        app.thread.draft="Mevcut görev"
        let previous=app.thread.id
        let hit=first.matches[0]
        app.quoteMemory(hit)
        precondition(app.thread.draft.hasPrefix("Mevcut görev") && app.thread.draft.contains(question.body))
        precondition(app.thread.id==previous && app.thread.messages.isEmpty && !app.active)
        app.openMemory(hit)
        precondition(app.thread.id==thread.id && app.destinationPost==hit.postID)
        app.delete(thread.id)
        let empty=try cache.load()
        precondition(empty.isEmpty)
        var many=ThreadData()
        many.messages=(0..<45).map {Post(user:true,body:"Metin \($0)",ready:true)}
        let big=SearchCorpus(threads:[many],persistent:true)
        let initial=try await reloaded.search("Sorgu",in:big)
        precondition(initial.scanned==45 && initial.reused==0 && initial.matches.count==12)
        let hot=try await reloaded.search("Farklı",in:big)
        precondition(hot.reused==45)
        app.profile.rememberChats=false
        let cold=try cache.load()
        precondition(cold.isEmpty)
        _=try await reloaded.search("Deneme",in:.demo)
        _=try await reloaded.search(q,in:SearchCorpus(threads:[thread]))
        let transient=try cache.load()
        precondition(transient.isEmpty)
        let slow=SemanticIndex(cache:cache,embed:{ batch in
            try await Task.sleep(for:.milliseconds(180))
            return await fake.run(batch)
        })
        let search=Task {try await slow.search(q,in:SearchCorpus(threads:[thread],persistent:true))}
        try await Task.sleep(for:.milliseconds(60))
        try slow.clear()
        do {_=try await search.value; fatalError("Recreated cache after clear")}
        catch is CancellationError {}
        let after=try cache.load()
        precondition(after.isEmpty)
        print("OK semantic recall, private inputs, opt-in notes, bounded batches, restart, cache invalidation, jump and editable quotes")
    }
}
