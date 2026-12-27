import AppKit
import WebKit

@main @MainActor struct WorkspaceTaskTests {
    static func wait(_ s:Studio,_ condition:()->Bool) async throws {
        for _ in 0..<400 {
            if condition() {return}
            if !s.active {break}
            try await Task.sleep(for:.milliseconds(20))
        }
        fatalError("Workspace state: \(s.phase) \(s.note) \(s.thread.messages.last?.problem ?? "")")
    }
    static func main() async throws {
        _ = NSApplication.shared.setActivationPolicy(.prohibited)
        let fm=FileManager.default
        let root=fm.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("Yorunge-workspace-fixture-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:root,withIntermediateDirectories:false)
        defer {try? fm.removeItem(at:root)}
        let html=root.appendingPathComponent("index.html")
        let data=Data("""
            <meta charset="utf-8"><h1>Deneme başlığı</h1>
            <button onclick="this.textContent='Oldu'">Dene</button>
            """.utf8)
        try data.write(to:html)
        let history=fm.temporaryDirectory.appendingPathComponent("time-"+UUID().uuidString)
        defer {try? fm.removeItem(at:history)}
        let vault=try TimeVault(root:root,directory:history)
        try vault.configure(true)
        let s=Studio(index:SemanticIndex(embed:{_ in fatalError("No embeddings expected")}),timeDirectory:history)
        s.change(.unsloth)
        s.applyUnslothProfile(UnslothTarget(address:"http://127.0.0.1:8888/v1",model:"synthetic/Qwen-Test"))
        s.version="test"
        s.folder(root)
        s.thread.draft="Başarılı"
        s.send(confirm:true)
        try await wait(s) {s.review != nil}
        precondition(s.thread.messages.last?.plan?.activeIndex==0)
        s.decide(s.review!,allow:true)
        try await wait(s) {s.invitation != nil}
        let invitation=s.invitation!
        let key=s.thread.messages.last!.runs.first(where:{$0.name=="edit_file"})!.undoID!
        precondition(s.thread.messages.last?.plan?.completed==1 && s.testing==false)
        s.offerUndo(key)
        precondition(s.undoReview==nil)
        s.answerTest(invitation,allow:true)
        precondition(s.testing && s.trial?.step==0)
        s.testStep("invalid",number:1)
        s.testStep(invitation.id,number:4)
        precondition(s.trial?.step==0)
        let run=s.trial!
        let web=PreviewWeb(root:root,path:run.test.path,html:run.html,test:run.test,
            onStep:{s.testStep(run.id,number:$0)},
            onResult:{s.finishTest(run.id,ok:$0,reason:$1)},onState:{_ in})
        let loader=web.makeCoordinator()
        let page=web.makeView(loader:loader)
        page.frame=CGRect(x:0,y:0,width:380,height:650)
        try await wait(s) {s.trial?.passed != nil}
        PreviewWeb.dismantleNSView(page,coordinator:loader)
        precondition(s.trial?.step==4 && s.trial?.passed==true)
        s.finishTest(invitation.id,ok:false,reason:"Eski olay")
        try await wait(s) {!s.active}
        precondition(s.trial?.passed==true && s.thread.messages.last?.plan?.completed==2)
        precondition(s.thread.messages.last?.body=="Test geçti.")
        let recorded=try vault.read()
        precondition(recorded.archive.revisions.map(\.kind)==[.after,.before])
        precondition(recorded.changes(recorded.archive.revisions[1]).first?.new==data)
        s.dismissTrial(invitation.id)
        s.offerUndo(key)
        let undo=s.undoReview!
        precondition(!undo.info.created && undo.info.preview.contains("Deneme başlığı"))
        s.revert(undo)
        let restored=try Data(contentsOf:html)
        precondition(restored==data && !s.undoStore.contains(key) && s.undoReview==nil)
        let undone=try vault.read()
        precondition(undone.archive.revisions.first?.kind == .undo)
        s.revert(undo)
        for prompt in ["Reddet","Hata","Durdur"] {
            s.thread.draft=prompt
            s.send(confirm:true)
            try await wait(s) {s.invitation != nil}
            let item=s.invitation!
            s.answerTest(invitation,allow:true)
            precondition(!s.testing && s.invitation==item)
            s.answerTest(item,allow:prompt != "Reddet")
            if prompt=="Hata" {
                s.testStep(item.id,number:1)
                s.testStep(item.id,number:2)
                s.finishTest(item.id,ok:false,reason:"Eksik")
            } else if prompt=="Durdur" {s.stop()}
            try await wait(s) {!s.active}
            precondition(!s.testing && s.invitation==nil && s.thread.messages.last?.plan?.completed==1)
            if prompt != "Durdur" {precondition(s.thread.messages.last?.body=="Test geçmedi.")}
        }
        s.thread.draft="Taslak"
        s.draftWebTest(path:"index.html")
        precondition(s.thread.draft=="Taslak")
        s.thread.draft=""
        s.draftWebTest(path:"index.html")
        precondition(s.thread.draft.contains("test_preview") && !s.active)
        print("OK live plan, real worker, checkpoint, stale approvals, test feedback, cancellation and drafts")
    }
}
