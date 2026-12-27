import Foundation

/// Display only the plan reported by the agent. Message completion, tool results
/// and approval decisions are not evidence that a particular task is finished.
struct AgentPlan:Codable, Equatable {
    enum State:String,Codable {case pending, completed, working="in_progress"}
    let steps:[String]
    let statuses:[State]
    var completed:Int {statuses.filter{$0 == .completed}.count}
    var activeIndex:Int? {statuses.firstIndex(of:.working)}
    var valid:Bool {
        (1...8).contains(steps.count) && steps.count==statuses.count &&
        steps.allSatisfy { !$0.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && $0.unicodeScalars.count <= 100 &&
            $0.rangeOfCharacter(from:.controlCharacters) == nil }
    }
}

struct UndoReview:Identifiable {
    let id:String
    let threadID:UUID
    let root:URL
    let info:UndoStore.Info
}

/// Private GUI protocol. Each approval is scoped to one path and scenario.
/// Project content is never interpreted as a test instruction.
struct TestInvitation:Decodable,Identifiable,Equatable {
    let id:String
    let root:String
    let test:PreviewTest
}

// Keep only the bounded status and round in the chat archive. Pixels, file
// names and independent review text are local, transient UI state.
struct PlayReport:Codable,Equatable {
    enum Status:String,Codable {case verified, repair, uncertain, changed, missing}
    let status:Status
    let round:Int
}

struct PlayEvidence {
    let post:UUID
    let feedback:String
    let frames:[Data]
}

struct Trial:Identifiable {
    let invitation:TestInvitation
    let html:Data
    var automatic=false
    var id:String {invitation.id}
    var test:PreviewTest {invitation.test}
    var frames=[Data]()
    var reviewing=false
    var visualVerdict:VisualReview.Verdict?
    var step=0
    var passed:Bool?
    var verdict=""
    var count:Int {passed == true ? test.steps.count : max(0,step-1)}
}

extension Studio {
    func offerUndo(_ id:String) {
        guard !active,undoReview==nil,let root=thread.root,hasCheckpoint(id) else {return}
        do {
            let info=try undoStore.inspect(id,root:root)
            undoReview=UndoReview(id:id,threadID:thread.id,root:root,info:info)
        } catch {note=error.localizedDescription}
    }
    private func hasCheckpoint(_ id:String)->Bool {
        thread.messages.contains {post in post.runs.contains {$0.undoID == id && $0.status == "done"}}
    }
    func revert(_ item:UndoReview) {
        guard !active, undoReview?.id==item.id, thread.id==item.threadID, item.root==thread.root,
              hasCheckpoint(item.id) else {return}
        undoReview=nil
        do {
            try undoStore.undo(item.id,root:item.root)
            brain.reset()
            for i in thread.messages.indices {
                if let j=thread.messages[i].runs.firstIndex(where:{$0.undoID==item.id}) {
                    retractSkillEvidence(post:thread.messages[i].id)
                    thread.messages[i].runs[j].status="undone"
                    thread.messages[i].runs[j].undoID=nil
                    break
                }
            }
            thread.taskCheckpoint=nil
            revertedPath=item.info.path
            undoRevision=UUID()
            note=""
            recordRevision(.undo,title:item.info.path)
        } catch {note=error.localizedDescription}
    }

    func draftPlayTest(path:String,fix:Bool,region:String?=nil) {
        guard canPlayTest,!active,!showConsent,thread.draft.isEmpty,draftImages.isEmpty,!importingImages,
              PreviewFiles.mimeType(for:path)=="text/html",let value=try? JSONEncoder().encode(path) else {return}
        requestPlayTest(true)
        let target=String(decoding:value,as:UTF8.self)
        thread.draft="Bu projedeki "+target+" sayfasını incele ve sağ panelde gerçekten oyna. " +
            (region.map{"Özellikle şu alanı kontrol et. "+$0+" "} ?? "") +
            "test_preview aracında visual=true kullan. Oyunu başlat, bir hamle yap ve sonucunu denetle. " +
            "Önceki ve sonraki kareleri Muşmula’nın bulgularıyla karşılaştır. " +
            (fix ? "Somut hata varsa aynı dosyada küçük bir düzeltme öner, onaylanan değişiklikten sonra yeniden oyna. " :
                "Sadece test et. Dosyaları değiştirme. ") +
            "Terminal kullanma. Geçen, başarısız ve doğrulayamadığın adımları kısaca bildir."
        composerFocus=UUID()
    }

    func draftWebTest(path:String) {
        guard !active, nativeAgentMode, thread.root != nil, thread.draft.isEmpty,
              PreviewFiles.mimeType(for:path)=="text/html", let value=try? JSONEncoder().encode(path) else {return}
        requestPlayTest(false)
        thread.draft="Bu projedeki " + String(decoding:value,as:UTF8.self) +
            " sayfasını sağ panelde test et. Önce todo_write ile kısa bir plan oluştur ve ilerledikçe güncelle. " +
            "Dosyayı inceleyip test_preview ile görünen bir başlangıç metnini ve mümkünse bir düğmeye tıkladıktan sonraki sonucu doğrula. " +
            "Yalnızca gerçek test sonucunu bildir. Dosya değiştirme, terminal veya yardımcı ajan kullanma."
        composerFocus=UUID()
    }
}
