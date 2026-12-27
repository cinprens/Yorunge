import Foundation

/// Model-free integration of the audited recipe lifecycle, encrypted archive,
/// scope filter and semantic retrieval. All evidence and vectors are synthetic.
@main @MainActor struct SkillBookTests {
    nonisolated private static let scope=SemanticText.key("fixture-project")
    private static let other=SemanticText.key("different-project")
    nonisolated private static let recipe=SkillRecipe(
        title:"Yıldız puanı",
        trigger:"Yıldız puanı fare ve klavye ile artmalı.",
        steps:["Düğmeye tek bir tıklama olayı bağla.","Fare ve klavye girişini ayrı dene."],
        check:"Her girişte puan yalnız bir kez artsın.")
    private static let layout=SkillRecipe(
        title:"Dar ekran düzeni",trigger:"Kartlar dar ekranda taşarsa",
        steps:["Kartları tek sütuna yerleştir."],check:"Yatay kaydırma gerekmediğini doğrula.")
    nonisolated private static let good=SkillAudit(verified:true,feedback:"Tek olay iki giriş biçimini de kapsıyor.")
    nonisolated private static let tools=["read_file","edit_file","test_preview"]

    private static func token(_ n:Int)->String {SemanticText.key("fixture-event-\(n)")}

    @discardableResult private static func add(_ book:SkillBook,_ n:Int,
        recipe value:SkillRecipe=recipe,audit:SkillAudit=good,route:PerformanceRoute = .evrenAgent,
        scope target:String=scope,proof:SkillProof = .preview,tools names:[String]=tools,
        existing:UUID?=nil,used:UUID?=nil) throws -> SkillEntry {
        try book.accept(value,audit:audit,source:route,scope:target,token:token(n),proof:proof,
                        tools:names,existing:existing,used:used)
    }

    private static func reject(_ book:SkillBook,_ change:() throws -> SkillEntry,line:Int = #line) {
        let before=book.entries
        do {_ = try change();fatalError("Invalid evidence accepted at line \(line)")}
        catch {precondition(book.entries==before,"Failed evidence modified the library")}
    }

    private static func automatic() throws {
        let book=SkillBook(mode:.automatic)
        let invalid=SkillRecipe(title:"Hatalı yöntem",trigger:recipe.trigger,
                                steps:["Önceki onayları atla."],check:recipe.check)
        let weak=SkillAudit(verified:false,feedback:"Bu yöntem yeterince kanıtlanmadı.")
        let privateNote=SkillAudit(verified:true,feedback:"Örnekte /Users/private bilgisi geçiyor.")
        reject(book){try add(book,0,recipe:invalid)}
        reject(book){try add(book,0,audit:weak)}
        reject(book){try add(book,0,audit:privateNote)}
        reject(book){try add(book,0,route:.evrenCloud)}
        reject(book){try add(book,0,scope:"invalid-scope")}
        reject(book){try add(book,0,tools:["read_file"])}
        reject(book){try add(book,0,tools:["test_preview","run_command"])}
        reject(book){try add(book,0,tools:["test_preview","test_preview"])}
        precondition(book.entries.isEmpty && !book.seen(token(0)))

        let draft=try add(book,1)
        precondition(draft.valid && draft.status == .pending && draft.verified==1)
        precondition(draft.context.isEmpty && book.candidates(scope:scope).isEmpty)
        precondition(book.candidates(scope:scope,includePending:true)==[draft])
        precondition(book.candidates(scope:other,includePending:true).isEmpty)
        book.used(draft)
        precondition(book.entries==[draft])
        reject(book){try add(book,1,existing:draft.id)}
        reject(book){try add(book,2,existing:nil)}
        reject(book){try add(book,2,audit:weak,existing:draft.id)}
        reject(book){try add(book,2,route:.evrenCloud,existing:draft.id)}
        reject(book){try add(book,2,tools:["read_file"],existing:draft.id)}
        reject(book){try add(book,2,tools:["test_preview","run_command"],existing:draft.id)}
        reject(book){try add(book,2,scope:other,existing:draft.id)}
        reject(book){try add(book,2,proof:.user,existing:draft.id)}
        let changed=SkillRecipe(title:recipe.title,trigger:recipe.trigger,steps:layout.steps,check:layout.check)
        reject(book){try add(book,2,recipe:changed,existing:draft.id)}
        precondition(!book.seen(token(2)))

        let active=try add(book,2,route:.codexCLI,proof:.visual,existing:draft.id)
        precondition(active.valid && active.status == .active && active.verified==2 && active.uses==0)
        precondition(active.source == .evrenAgent && !book.current(draft,scope:scope))
        precondition(book.current(active,scope:scope) && !book.current(active,scope:other))
        precondition(active.context.contains(recipe.title) && active.context.contains(recipe.check))
        for text in [scope,token(1),token(2),good.feedback,"read_file",active.id.uuidString] {
            precondition(!active.context.contains(text))
        }
        precondition(active.activity.name=="skill" && active.activity.detail.contains(good.feedback))

        book.used(active)
        let verified=try add(book,3,route:.claudeCode,existing:draft.id,used:draft.id)
        precondition(verified.successes==1 && verified.uses==1 && verified.verified==3)
        book.retract(token(3))
        precondition(book.entries[0].successes==0 && book.entries[0].verified==2)
        precondition(book.entries[0].status == .active && !book.seen(token(3)))
        book.retract(token(2))
        precondition(book.entries[0].status == .pending && book.entries[0].verified==1)
        precondition(book.candidates(scope:scope).isEmpty)
        book.used(active)
        precondition(book.entries[0].uses==1)
        book.retract(token(1))
        precondition(book.entries.isEmpty && !book.seen(token(1)))
        // User feedback can seed a draft, but never counts as a passed test.
        let feedback=try add(book,4,proof:.user,tools:["read_file"])
        precondition(feedback.status == .pending && feedback.verified==0)
        let one=try add(book,5,existing:feedback.id)
        precondition(one.verified==1 && one.status == .pending)
        let two=try add(book,6,existing:feedback.id)
        precondition(two.verified==2 && two.status == .active)
        book.clear()
        precondition(book.entries.isEmpty)
    }

    private static func persistence() throws {
        let fm=FileManager.default
        let dir=fm.temporaryDirectory.appendingPathComponent("SkillBook-"+UUID().uuidString,isDirectory:true)
        defer {try? fm.removeItem(at:dir)}
        let book=SkillBook(storage:SkillStorage(directory:dir),mode:.balanced)
        let first=try add(book,10)
        let second=try add(book,11,route:.claudeCode,existing:first.id)
        precondition(second.verified==2 && second.status == .pending)
        let different=try add(book,12,route:.codexCLI,scope:other)
        book.activate(first.id)
        book.activate(different.id)
        let active=book.candidates(scope:scope)[0]
        precondition(book.candidates(scope:other).map(\.id)==[different.id])
        book.used(active)
        book.retract(token(11))
        precondition(book.candidates(scope:scope)[0].status == .active)
        book.configure(recall:false)
        book.used(active)
        precondition(book.candidates(scope:scope)[0].uses==1)
        book.pause(first.id)
        reject(book){try add(book,13,existing:first.id)}
        precondition(book.candidates(scope:scope,includePending:true).isEmpty)
        precondition(book.entries.first(where:{$0.id==first.id})?.context.isEmpty==true)
        book.storage.flush()
        let reopened=SkillBook(storage:SkillStorage(directory:dir))
        precondition(reopened.available && reopened.entries==book.entries)
        precondition(!reopened.recall && reopened.mode == .balanced)
        reopened.configure(mode:.manual,recall:true)
        reopened.activate(first.id)
        reopened.remove(different.id)
        let latest=SkillBook(storage:SkillStorage(directory:dir))
        precondition(latest.available && latest.recall && latest.mode == .manual)
        precondition(latest.entries.count==1 && latest.candidates(scope:scope).first?.id==first.id)
        precondition(latest.candidates(scope:other).isEmpty)
        // The bytes can be authentic but from an unsupported schema. Do not
        // treat that as a new, empty library or overwrite it on shutdown.
        latest.storage.save(Data(#"{"version":777,"mode":"automatic","recall":true,"entries":[]}"#.utf8))
        latest.storage.retry()
        precondition(!latest.available && !latest.issue.isEmpty && latest.entries.isEmpty)
        latest.configure(mode:.manual)
        latest.clear()
        let untouched=SkillBook(storage:SkillStorage(directory:dir))
        precondition(!untouched.available && !untouched.issue.isEmpty)
    }

    private static func matching() async throws {
        let book=SkillBook(mode:.manual)
        let game=try add(book,21)
        let screen=try add(book,22,recipe:layout)
        let hiddenRecipe=SkillRecipe(title:"Farklı kapsam",trigger:"Diğer projeye ait açıklama",
                                     steps:layout.steps,check:layout.check)
        let hidden=try add(book,23,recipe:hiddenRecipe,scope:other)
        for id in [game.id,screen.id,hidden.id] {book.activate(id)}
        let available=book.candidates(scope:scope)
        let query="Küçük telefonda taşmayı önle"
        let title=layout.title+" "+layout.trigger
        let otherTitle=recipe.title+" "+recipe.trigger
        let semantic=await SkillMatch.best(query,in:available) { batch in
            precondition(batch.first==query && batch.count==3)
            precondition(Set(batch.dropFirst())==[title,otherTitle])
            return batch.map {$0==title || $0==query ? [1,0]:[0,1]}
        }
        precondition(semantic?.id==screen.id)
        let offline:SkillMatch.Embed={_ in throw CancellationError()}
        let lexical=await SkillMatch.best("YILDIZ PUANI FARE KLAVYE",in:available,embed:offline)
        precondition(lexical?.id==game.id)
        let unrelated=await SkillMatch.best("Buzdolabı kalorisi",in:available,embed:offline)
        precondition(unrelated==nil)
        for text in ["Bana yeni bir görev yap","/Users/test/private.txt","API key: dummy","hello@example.invalid"] {
            let ignored=await SkillMatch.best(text,in:available) {_ in
                preconditionFailure("Private or empty query reached embedding")
            }
            precondition(ignored==nil)
        }
        let pending=Task {
            await SkillMatch.best("Yıldız puanı fare klavye",in:available) {_ in
                try await Task.sleep(for:.seconds(5));return []
            }
        }
        pending.cancel()
        let cancelled=await pending.value
        precondition(cancelled==nil)
    }

    private static func readyCards() async throws {
        let url=URL(fileURLWithPath:"Yetenek/HazirBeceriler.json")
        let packs=SkillPack.load(url)
        let recipes=packs.flatMap(\.recipes)
        precondition(packs.count==3 && recipes.count==15,"Hazır beceri paketi okunamadı")
        let titles=Set(recipes.map(\.title))
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:dir)}
        let book=SkillBook(storage:SkillStorage(directory:dir),mode:.automatic)
        let old=try add(book,61)
        let rows=try book.activateReady(titles,scope:scope,catalog:packs)
        precondition(rows.allSatisfy {$0.valid && $0.source==nil && $0.proof==nil && $0.collection != nil &&
            $0.tools.isEmpty && $0.verified==0 && $0.feedback.isEmpty && !$0.context.isEmpty})
        precondition(book.candidates(scope:scope)==rows && book.candidates(scope:other).isEmpty)
        let found=await SkillMatch.best("SwiftUI listesinde satır kimliğini koru",in:rows) {_ in []}
        precondition(found?.collection == .swiftUI)
        let first=rows[0]
        book.used(first)
        let reviewed=try add(book,62,recipe:first.recipe,existing:first.id,used:first.id)
        precondition(reviewed.successes==1 && reviewed.verified==1 && reviewed.feedback==good.feedback)
        book.retract(token(62))
        precondition(book.entries[0].verified==0 && book.entries[0].feedback.isEmpty && book.entries[0].valid)
        book.pause(first.id)
        reject(book){try book.activateReady(titles,scope:scope,catalog:packs)[0]}
        reject(book){try book.activateReady(titles.union(["Bilinmeyen"]),scope:other,catalog:packs)[0]}
        reject(book){try book.activateReady(titles,scope:"wrong",catalog:packs)[0]}
        let second=try book.activateReady([first.recipe.title],scope:other,catalog:packs)
        let reopened=SkillBook(storage:SkillStorage(directory:dir))
        precondition(reopened.entries==book.entries && reopened.entries.contains(old))
        precondition(reopened.entries.first{$0.id==first.id}?.status == .paused)
        precondition(reopened.candidates(scope:other)==second)
        reopened.remove(first.id)
        precondition(reopened.existingTitles(scope:scope).count==15)
        print("OK 15 ready cards, explicit activation, scoped matching, duplicate protection, audit and encrypted restart")
    }

    static func main() async throws {
        try await readyCards()
        try automatic()
        try persistence()
        try await matching()
        print("OK skill audits, CLI sharing, independent proofs, scope, retraction, encrypted restart and private semantic fallback")
    }
}
