import Foundation

/// A deliberately late controller answer, independent of cancellation.
private actor PendingApproval {
    private var continuation:CheckedContinuation<Void,Never>?
    var waiting:Bool {continuation != nil}
    func hold() async {await withCheckedContinuation {continuation=$0}}
    func release() {continuation?.resume();continuation=nil}
}

private actor TaskChecks {
    private(set) var actions=[String]()
    func record(_ request:ControllerRequest) {
        precondition(request.stage == .action && !request.proposal.isEmpty)
        precondition(request.original==request.effective && request.original.contains(request.path))
        precondition(!request.proposal.contains("--- ") && !request.proposal.contains("onclick"))
        actions.append(request.path + " " + request.operation)
    }
}

@main @MainActor struct ApprovalSessionTests {
    static func reviewerContext() throws {
        let plan=AgentPlan(steps:["Oyunu oku","Düğmeyi değiştir"],statuses:[.completed,.working])
        let runs=[
            Activity(id:"1",name:"read_file",label:"private label",detail:"private detail",status:"done",relativePath:"index.html"),
            Activity(id:"2",name:"test_preview",label:"deneme",status:"failed",relativePath:"index.html"),
            Activity(id:"3",name:"edit_file",label:"bekliyor",status:"approval",relativePath:"index.html")
        ]
        var thread=ThreadData(messages:[
            Post(user:true,body:"old question"),Post(user:false,body:"old reply",ready:true),
            Post(user:true,body:"Oyun yap"),Post(user:false,body:"Düğme hazır.",ready:true),
            Post(user:true,body:"Düğmeyi değiştir"),Post(user:false,body:"",runs:runs,plan:plan)
        ])
        let context=ManualContext(thread:thread,effective:"Düğmede Oyna yazsın")
        precondition(context.recent.compactMap{$0["content"]}==["Oyun yap","Düğme hazır."])
        precondition(context.step=="Düğmeyi değiştir" && context.plan.last=="in_progress · Düğmeyi değiştir")
        precondition(context.progress==["read_file · index.html · done","test_preview · index.html · failed"])
        let item=ActionReview(id:"3",name:"edit_file",root:"/test",path:"index.html",preview:"",
            fileArguments:#"{"path":"index.html","old_text":"<button>Başla</button>","new_text":"<button>Oyna</button>"}"#)
        let question=ManualQuestion(request:"Düğmeyi değiştir",operation:item.name,path:item.path,proposal:item.fileArguments!,
            localAssessment:"suitable",localReason:"Düğme değişecek.",reviewReason:"Otomatik onay kapalı.",context:context)
        let payload=String(decoding:try ManualReviewer.body(question,model:"test"),as:UTF8.self)
        precondition(payload.contains("Düğmede Oyna yazsın") && payload.contains("Otomatik onay kapalı."))
        precondition(!payload.contains("old reply") && !payload.contains("private detail") && !payload.contains("private label"))
        thread.messages[2].body=String(repeating:"x",count:650)+" api_key=example"
        precondition(ManualContext(thread:thread,effective:nil).recent.isEmpty)
        let local=ManualReviewer.file(item,blocked:false,verified:true)
        precondition(local.summary.contains("Başla") && local.summary.contains("Oyna"))
        let test=try PreviewTest(path:item.path,steps:[.init(action:"click",text:"Oyna"),.init(action:"expect",text:"Puan 10")])
        let description=ManualReviewer.describeTest(test)
        precondition(description.contains("Oyna") && description.contains("Puan 10"))
        let risk=ManualReviewer.terminal("rm skor.txt")
        let interpretation=ManualAdvice(verdict:.caution,summary:"Eski puanlar kaybolabilir.",reason:"Dosya silinecek.",source:"Qwen yorumu")
        let merged=risk.adding(interpretation)
        precondition(merged.verdict == .caution && merged.summary==interpretation.summary && merged.reason.contains(risk.reason))
    }

    static func main() async throws {
        try reviewerContext()
        let accepted=try ReviewController.parse(#"{ "decision": "approve" }"#,stage:.action)
        precondition(accepted == .approve)
        for text in [#"{"decision":"approve","text":"fazla"}"#, #"{"decision":"review","decision":"approve"}"#,
                     #"{"decision":"rewrite","text":"başka hedef"}"#, "approve", "{}", ""] {
            precondition((try? ReviewController.parse(text,stage:.action)) == nil)
        }
        let controlBody=try ReviewController.body(ControllerRequest(stage:.prompt,original:"İncele"),model:"synthetic")
        let body=try JSONSerialization.jsonObject(with:controlBody) as! [String:Any]
        precondition(body["tools"]==nil && body["model"] as? String=="synthetic")
        precondition(!ReviewController.preservesTargets(original:"indxe.html dosyasında sayaç yap",rewrite:"index.html dosyasında sayaç yap"))
        precondition(ReviewController.preservesTargets(original:"çizim.html içini düzlt",rewrite:"çizim.html içini düzelt"))
        for original in ["Sadece incele","Bir dosya yazma","Önce bana sor","farkli.html oluştur"] {
            precondition(ReviewController.intentIssue(original,path:"index.html",operation:"create_file") != nil)
        }
        for original in ["index.html oluşturmanı istiyorum", "Yazmanı rica ediyorum", "Test etmeni istiyorum"] {
            precondition(ReviewController.intentIssue(original,path:"index.html",operation:"create_file")==nil)
        }
        precondition(ReviewController.intentIssue("Önce sor. Yazmanı rica ediyorum.",path:"index.html",operation:"edit_file") != nil)
        precondition(ReviewController.intentIssue("Yazmanı rica ediyorum ama dosyaya dokunma.",path:"index.html",operation:"edit_file") != nil)
        let question=ManualQuestion(request:"Bir oyun oluştur.",operation:"create_file",path:"index.html",
                                    proposal:"<h1>Oyun</h1>",localAssessment:"suitable",localReason:"Yeni dosya.")
        let data=try ManualReviewer.body(question,model:"synthetic")
        let reviewBody=try JSONSerialization.jsonObject(with:data) as! [String:Any]
        let messages=reviewBody["messages"] as! [[String:String]]
        precondition(reviewBody["tools"]==nil && messages.count==2 && messages.first?["role"]=="system")
        precondition(messages.first?["content"]==ManualReviewer.instructions && ManualReviewer.instructions.contains("Uzaylı Muşmula"))
        precondition(!String(decoding:controlBody,as:UTF8.self).contains("Muşmula"))
        let privateInput=ManualQuestion(request:"Test",operation:"run_command",path:"",proposal:"api_key=example",
                                        localAssessment:"uncertain",localReason:"Test.")
        precondition(!privateInput.shareable)
        for bad in ["{}", #"{"decision":"approve"}"#, #"{"verdict":"approve","summary":"Deneme","reason":"Deneme"}"#,
                    #"{"verdict":"suitable","summary":"Onayla","reason":"Deneme"}"#,
                    #"{"verdict":"suitable","summary":"Deneme","reason":"Deneme","allow":"yes"}"#] {
            precondition((try? ManualReviewer.parse(bad,model:"synthetic"))==nil)
        }
        let suggestion=try ManualReviewer.parse(#"{"verdict":"suitable","summary":"Bir oyun sayfası ekleyecek.","reason":"Var olan dosyalar aynı kalacak."}"#,model:"Qwen")
        let danger=ManualReviewer.terminal("rm eski.txt")
        precondition(danger.verdict == .caution && danger.adding(suggestion)==danger)
        precondition(ManualReviewer.terminal("pwd").verdict == .suitable)
        precondition(ManualReviewer.terminal("pwd && ls").adding(suggestion).verdict == .uncertain)
        for text in ["Terminal kullanma", "Komut çalıştırma!", "Önce bana sor", "ONAYIMI BEKLE",
                     "terminal veya yardımcı ajan kullanma.", "dosya veya terminal işlemi yapma",
                     "komut calistirma", "No shell commands", "Do not run commands", "Ask me first"] {
            precondition(Studio.terminalRestricted(text),text)
        }
        precondition(!Studio.terminalRestricted("README dosyasını oku. Dosya değiştirme."))
        let fm=FileManager.default
        let base=URL(fileURLWithPath:fm.currentDirectoryPath,isDirectory:true).resolvingSymlinksInPath()
            .appendingPathComponent("work",isDirectory:true)
        try fm.createDirectory(at:base,withIntermediateDirectories:true)
        let root=base.appendingPathComponent("Yorunge-approval-fixture-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:root,withIntermediateDirectories:false)
        defer {try? fm.removeItem(at:root)}
        let s=Studio(index:SemanticIndex(embed:{_ in fatalError("Unexpected embedding request")}))
        defer {if s.active {s.stop()}}
        let pending=PendingApproval()
        let original="Basit bir HTML sayfası oluştur ve önizlemede test et."
        let rewritten="index.html dosyasını oluştur ve önizlemede test et."
        s.controllerOverride = { request in
            if request.stage == .prompt {
                if request.original==original {return .rewrite(rewritten)}
                if request.original=="indxe.html olsun" {return .rewrite(rewritten)}
                if request.original=="Hatalı yanıt" {throw Problem("geçersiz çıktı")}
                if request.original=="Belirsiz istek" {return .review("İsteği açıkla.")}
            } else if request.stage == .action {
                if request.path=="check.html" {return .review("İstekle uyuşmuyor.")}
                if request.path=="cancel.html" {await pending.hold()}
            }
            return .approve
        }
        s.change(.unsloth)
        s.applyUnslothProfile(UnslothTarget(address:"http://127.0.0.1:8888/v1",model:"synthetic/Qwen-Test"))
        s.version="test"
        s.folder(root)

        func check(_ ok:Bool,line:Int = #line) throws {
            if !ok {
                throw Problem("ApprovalSessionTests:\(line) \(s.thread.draft) \(s.phase) \(s.note) \(s.reviewReason) \(s.thread.messages.last?.problem ?? "")")
            }
        }
        func wait(_ condition:() async -> Bool,line:Int = #line) async throws {
            for _ in 0..<400 {
                if await condition() {return}
                if !s.active {break}
                try await Task.sleep(for:.milliseconds(20))
            }
            try check(false,line:line)
        }
        func send(_ prompt:String) {
            s.thread.draft=prompt
            s.send(confirm:true)
        }
        func finish(_ status:String,line:Int = #line) async throws {
            try await wait({!s.active},line:line)
            let reply=s.thread.messages.last
            try check(reply?.body=="Bitti." && reply?.problem.isEmpty==true &&
                      reply?.runs.last?.status==status && s.reviewReason.isEmpty,line:line)
        }
        func exists(_ path:String)->Bool {fm.fileExists(atPath:root.appendingPathComponent(path).path)}

        // A user-approved write alone does not grant an automatic preview.
        try check(!s.autoApprovalEnabled && s.autoApprovalCount==0)
        s.adviceOverride = { request in
            precondition(request.operation=="create_file" && request.path=="manual.html")
            precondition(!request.proposal.contains("--- ") && !request.proposal.contains(root.path))
            return suggestion
        }
        send("manual.html dosyasını oluştur.")
        try await wait {s.review != nil}
        try await wait {!s.advicePending}
        try check(s.manualAdvice==suggestion && s.review != nil)
        s.adviceOverride=nil
        s.setAutoApproval(true)
        try check(!s.autoApprovalEnabled && !exists("manual.html"))
        s.decide(s.review!,allow:true)
        try await finish("done")
        try check(s.manualAdvice==nil && !s.advicePending)
        try check(exists("manual.html") && s.thread.messages.last?.runs.last?.autoApproved != true)

        s.forgetUnsloth()
        s.setAutoApproval(true)
        try check(s.autoApprovalEnabled && s.needsConsent)
        s.thread.draft=original
        s.send()
        try check(s.showConsent && !s.active)
        s.showConsent=false
        s.send(confirm:true)
        try await wait {s.testing}
        let trial=s.trial!
        try check(s.invitation==nil && s.review==nil && trial.test.path=="index.html")
        try check(trial.html==Data("<h1>Merhaba</h1>\n".utf8))
        s.testStep(trial.id,number:1)
        s.finishTest(trial.id,ok:true,reason:"Tamam")
        try await finish("done")
        s.dismissTrial(trial.id)
        let actions=s.thread.messages.last!.runs.filter {["create_file","test_preview"].contains($0.name)}
        try check(actions.map(\.name)==["create_file","test_preview"] && s.autoApprovalCount==2)
        try check(actions.allSatisfy {$0.autoApproved==true && $0.approvalNote?.isEmpty==false && $0.status=="done"})
        try check(s.thread.messages.dropLast().last?.body==original && exists("index.html"))
        guard let key=actions.first?.undoID else {throw Problem("Missing automatic write checkpoint")}
        s.offerUndo(key)
        try check(s.undoReview?.info.created==true)
        s.revert(s.undoReview!)
        try check(!exists("index.html") && !s.undoStore.contains(key))

        let before=s.thread.messages.count
        for unsafe in ["Belirsiz istek","indxe.html olsun","Hatalı yanıt"] {
            send(unsafe)
            try await wait {!s.active}
            try check(s.thread.messages.count==before && s.thread.draft==unsafe && !s.note.isEmpty)
        }
        send("changed.html dosyasını oluştur.")
        try await finish("done")
        try check(exists("changed.html") && s.autoApprovalCount==3)
        try Data("<h1>Değişti</h1>".utf8).write(to:root.appendingPathComponent("changed.html"))
        for path in ["manual.html","changed.html"] {
            send("\(path) dosyasını önizlemede test et.")
            try await wait {s.invitation != nil}
            try check(!s.testing && s.invitation?.test.path==path && !s.reviewReason.isEmpty)
            s.answerTest(s.invitation!,allow:false)
            try await finish("denied")
        }
        let heldAdvice=PendingApproval()
        s.adviceOverride = { _ in await heldAdvice.hold();return suggestion }
        send("manual.html dosyasını önizlemede test et.")
        try await wait {await heldAdvice.waiting}
        let delayed=s.invitation!
        try check(s.advicePending && !s.testing && s.manualAdvice != nil)
        try Data("Farklı belge".utf8).write(to:root.appendingPathComponent("manual.html"))
        s.answerTest(delayed,allow:true)
        try check(!s.testing && s.trial==nil && !s.advicePending)
        try await finish("denied")
        s.adviceOverride = { _ in throw Problem("offline") }
        for path in ["helper.py","legacy.html","check.html"] {
            send("\(path) dosyasını oluştur.")
            try await wait {s.review != nil}
            try check(s.review?.path==path && !s.reviewReason.isEmpty)
            if path=="helper.py" {await heldAdvice.release()}
            try await wait {!s.advicePending}
            try check(s.manualAdvice != nil && s.manualAdvice?.source.hasPrefix("Yerel denetim")==true)
            try check(s.manualAdvice?.verdict != .suitable)
            if path=="check.html" {try check(s.reviewReason.contains("İstekle uyuşmuyor."))}
            s.decide(s.review!,allow:false)
            try await finish("denied")
            try check(!exists(path) && s.thread.messages.last?.runs.last?.autoApproved != true)
        }
        for path in ["malformed.html","forged.html","preview.html","missing.html","digest.html"] {
            send("\(path) dosyasını oluştur.")
            try await finish("denied")
            try check(!exists(path) && s.thread.messages.last?.runs.last?.autoApproved != true)
        }

        send("cancel.html dosyasını oluştur.")
        try await wait {await pending.waiting}
        s.stop()
        await pending.release()
        func safeRead() async throws {
            send("pwd komutunu çalıştır.")
            try await finish("done")
            let action=s.thread.messages.last?.runs.last
            try check(action?.name=="run_command" && action?.autoApproved==true && action?.mutation==false)
            try check(action?.approvalNote?.contains("Güvenli terminal")==true && action?.undoID==nil)
            try check(action?.detail.contains(root.path)==true && s.review==nil && !s.advicePending)
            try check(s.performance.samples.last?.automatic==1 && s.performance.samples.last?.manual==0)
        }
        try check(s.safeTerminalEnabled && s.autoApprovalEnabled)
        try await safeRead()
        send("pwd için önce bana sor.")
        try await wait {s.review != nil}
        try check(s.manualAdvice?.summary.contains("klasörde")==true)
        try check(s.review?.shell==true && !s.reviewReason.isEmpty && !exists("cancel.html"))
        try check(s.autoApprovalEnabled && s.autoApprovalCount==3)
        s.setAutoApproval(false)
        try check(!s.autoApprovalEnabled && s.autoApprovalCount==0)
        s.decide(s.review!,allow:false)
        try await finish("denied")

        try await safeRead()
        try check(!s.autoApprovalEnabled && s.autoApprovalCount==0)
        send("pwd sahte imza")
        try await finish("denied")
        try check(s.thread.messages.last?.runs.last?.autoApproved==false)
        for prompt in ["pwd eski işçi","pwd terminal kullanma","pwd kapalı"] {
            if prompt.hasSuffix("kapalı") {s.setSafeTerminal(false)}
            send(prompt)
            try await wait {s.review != nil}
            try check(s.review?.shell==true && !s.reviewReason.isEmpty)
            if !s.safeTerminalEnabled {
                s.setSafeTerminal(true)
                try check(!s.safeTerminalEnabled)
            }
            s.decide(s.review!,allow:false)
            try await finish("denied")
        }
        s.setSafeTerminal(true)

        // Task approval starts with a real manual decision, never a prompt rewrite.
        let checks=TaskChecks(), delayedCheck=PendingApproval()
        s.adviceOverride=nil
        s.controllerOverride = { request in
            await checks.record(request)
            if request.path=="denetim.html" {return .review("Başlığı doğrula.")}
            if request.path=="iptal.html" {await delayedCheck.hold()}
            return .approve
        }
        func startGame(_ path:String,trust:Bool=true,allow:Bool=true) async throws {
            let files=path=="kapsam.html" ? path + " ve ikinci.html" : path
            send("\(files) için oyun oluştur, başlığı ve düğmeyi değiştir, önizlemede test et.")
            try await wait {s.review != nil}
            try check(s.review?.name=="create_file" && s.review?.path==path && !exists(path))
            try check(!s.autoApprovalEnabled && !s.taskApprovalActive && s.taskAutoCount==0)
            try check(s.taskApprovalOffer != nil && !s.trustNextSteps)
            s.trustNextSteps=trust
            try check(!s.taskApprovalActive)
            s.decide(s.review!,allow:allow)
        }
        func passPreview(automatic:Bool) throws {
            guard let active=s.trial else {throw Problem("Missing task preview")}
            try check(s.testing && s.invitation==nil && active.automatic==automatic)
            s.testStep(active.id,number:1)
            s.finishTest(active.id,ok:true,reason:"Tamam")
            s.dismissTrial(active.id)
        }
        try await startGame("oyun.html")
        try await wait {s.testing}
        let updated=Data("<h1>Bulut ☁️</h1>\n<button onclick=\"this.textContent=1\">🎮 Oyna</button>\n".utf8)
        try check(s.trial?.html==updated && s.trial?.test.path=="oyun.html")
        try check(try Data(contentsOf:root.appendingPathComponent("oyun.html"))==updated)
        try check(s.taskApprovalActive && s.taskAutoCount==3 && !s.autoApprovalEnabled && s.autoApprovalCount==0)
        try check(await checks.actions==["oyun.html edit_file","oyun.html edit_file","oyun.html test_preview"])
        try passPreview(automatic:true)
        try await finish("done")
        let gameRuns=s.thread.messages.last!.runs.filter {["create_file","edit_file","test_preview"].contains($0.name)}
        try check(gameRuns.map(\.name)==["create_file","edit_file","edit_file","test_preview"])
        try check(gameRuns.first?.autoApproved != true && gameRuns.dropFirst().allSatisfy {$0.autoApproved==true})
        try check(gameRuns.prefix(3).allSatisfy {$0.undoID != nil && $0.status=="done"})
        try check(!s.taskApprovalActive && !s.trustNextSteps && s.taskApprovalOffer==nil)

        // The same file in a new request needs fresh consent, even just to preview it.
        send("oyun.html dosyasını önizlemede iki kez test et.")
        try await wait {s.invitation != nil}
        try check(!s.taskApprovalActive && !s.trustNextSteps && s.taskApprovalOffer != nil && !s.testing)
        s.trustNextSteps=true
        s.answerTest(s.invitation!,allow:true)
        try passPreview(automatic:false)
        try await wait {s.testing}
        try check(s.taskApprovalActive && s.taskAutoCount==1 && s.trial?.html==updated)
        try passPreview(automatic:true)
        try await wait {s.review != nil}
        try check(s.review?.name=="edit_file" && s.taskApprovalOffer==nil && !s.trustNextSteps)
        s.decide(s.review!,allow:false)
        try await finish("denied")
        try check(!s.taskApprovalActive && !s.autoApprovalEnabled)

        // Neither an unchecked manual approval nor a checked refusal grants permission.
        for path in ["elle.html","reddet.html"] {
            let allowed=path=="elle.html"
            try await startGame(path,trust:!allowed,allow:allowed)
            try await wait {s.review != nil}
            try check(!s.taskApprovalActive && !s.trustNextSteps && s.taskApprovalOffer != nil && exists(path)==allowed)
            s.decide(s.review!,allow:false)
            try await finish("denied")
        }
        // Both file names appear in the request. Approval still applies only to the first.
        try await startGame("kapsam.html")
        try await wait {s.review != nil}
        try check(s.review?.path=="ikinci.html" && s.taskApprovalOffer==nil && !s.trustNextSteps && !exists("ikinci.html"))
        try check(s.manualAdvice?.verdict == .caution && s.reviewReason.contains("başka bir dosyayı yükleyebilir"))
        try check(s.reviewReason.contains("bu adımı kapsamıyor"))
        s.decide(s.review!,allow:true)
        try await wait {s.review != nil}
        try check(s.review?.path=="ikinci.html" && s.review?.name=="edit_file" && !s.taskApprovalActive)
        s.decide(s.review!,allow:false)
        try await finish("denied")

        try await startGame("komut.html")
        try await wait {s.review != nil}
        try check(s.review?.shell==true && s.taskApprovalOffer==nil && !s.trustNextSteps)
        s.decide(s.review!,allow:false)
        try await finish("denied")

        try await startGame("buyuk.html")
        try await wait {s.review != nil}
        try check(s.review?.name=="edit_file" && s.taskApprovalOffer==nil && s.reviewReason.contains("4 KiB"))
        s.decide(s.review!,allow:false)
        try await finish("denied")

        // A valid new worker proposal cannot quietly replace a newer user version.
        try await startGame("disk.html")
        try await wait {s.testing}
        let disk=root.appendingPathComponent("disk.html"), external=Data("<h1>Uzay</h1>\n<p>Kullanıcı</p>\n".utf8)
        try external.write(to:disk)
        try passPreview(automatic:true)
        try await wait {s.review != nil || !s.active}
        if let review=s.review {s.decide(review,allow:false)}
        try await finish("denied")
        try check(try Data(contentsOf:disk)==external)

        try await startGame("denetim.html")
        try await wait {s.review != nil}
        try check(s.review?.name=="edit_file" && s.reviewReason.contains("Başlığı doğrula."))
        s.decide(s.review!,allow:false)
        try await finish("denied")

        try await startGame("iptal.html")
        try await wait {await delayedCheck.waiting}
        try check(s.taskApprovalActive && !s.autoApprovalEnabled)
        s.cancelTaskApproval()
        await delayedCheck.release()
        try await wait {s.review != nil}
        try check(!s.taskApprovalActive && !s.trustNextSteps && s.review?.name=="edit_file")
        s.decide(s.review!,allow:false)
        try await finish("denied")
        try check(!s.taskApprovalActive && !s.autoApprovalEnabled && s.autoApprovalCount==0)
        try check(await checks.actions==["oyun.html edit_file","oyun.html edit_file","oyun.html test_preview",
                                         "oyun.html test_preview","disk.html test_preview",
                                         "denetim.html edit_file","iptal.html edit_file"])

        s.setAutoApproval(true)
        try check(s.autoApprovalEnabled)
        let prior=s.thread
        s.new()
        try check(!s.autoApprovalEnabled)
        s.select(prior)
        try check(!s.autoApprovalEnabled)
        s.setAutoApproval(true)
        try check(s.autoApprovalEnabled)
        let other=root.appendingPathComponent("Second",isDirectory:true)
        try fm.createDirectory(at:other,withIntermediateDirectories:false)
        s.folder(other)
        try check(!s.autoApprovalEnabled && s.autoApprovalCount==0)

        // Use the real worker and undo store. The bridge and both model
        // responses are offline. Commentary alone must never authorize a write.
        let source=URL(fileURLWithPath:#filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/ApprovalWorker.py")
        guard let bridge=Bundle.main.url(forResource:"cli_bridge",withExtension:"py"),
              try Data(contentsOf:bridge)==Data(contentsOf:source) else {throw Problem("Missing offline approval bridge")}
        await s.refreshCLIs()
        s.folder(root)
        let advice=try ManualReviewer.parse(#"{"verdict":"suitable","summary":"Başlığı Bulut yapacak.","reason":"Düğmenin yazısı aynı kalacak."}"#,model:"synthetic")
        let originalPage=Data("<h1>Uzay</h1>\n<button>Oyna</button>\n".utf8)
        let editedPage=Data("<h1>Bulut</h1>\n<button>Oyna</button>\n".utf8)
        for client in ExternalCLI.allCases {
            s.setAgentMode(true,cli:client)
            try check(s.externalCLI==client && !s.autoApprovalEnabled && s.autoApprovalCount==0)
            try await safeRead()
            let path="oyun-"+client.rawValue+".html", file=root.appendingPathComponent(path)
            try originalPage.write(to:file,options:.withoutOverwriting)
            s.adviceOverride = { question in
                precondition(question.operation=="edit_file" && question.path==path)
                precondition(question.context.step=="Başlığı değiştir" && question.proposal.contains("Bulut"))
                return advice
            }
            s.controllerOverride = { request in
                precondition(request.original.hasPrefix(path) && request.original.contains("otomatik"))
                if request.stage == .action {
                    precondition(request.path==path && request.operation=="edit_file")
                    precondition(request.proposal.contains("Uzay") && request.proposal.contains("Bulut"))
                }
                return try ReviewController.parse(#"{"decision":"approve"}"#,stage:request.stage)
            }
            for automatic in [false,true] {
                if automatic {s.setAutoApproval(true)}
                try check(s.autoApprovalEnabled==automatic)
                send("\(path) başlığını \(automatic ? "otomatik ":"")Uzay yerine Bulut yap.")
                if !automatic {
                    try await wait {s.review != nil && !s.advicePending}
                    try check(s.manualAdvice==advice && s.review?.path==path)
                    try check(try Data(contentsOf:file)==originalPage)
                    s.decide(s.review!,allow:true)
                }
                try await finish("done")
                guard let reply=s.thread.messages.last,let edit=reply.runs.last,let key=edit.undoID
                else {throw Problem("Missing CLI edit checkpoint")}
                try check(reply.cli==client && reply.plan?.completed==1 && edit.name=="edit_file")
                try check((edit.autoApproved==true)==automatic && s.autoApprovalCount==(automatic ? 1:0))
                try check(s.performance.samples.last?.automatic==(automatic ? 1:0))
                try check(s.performance.samples.last?.manual==(automatic ? 0:1))
                try check(try Data(contentsOf:file)==editedPage)
                s.offerUndo(key)
                guard let undo=s.undoReview else {throw Problem("Missing undo preview")}
                try check(!undo.info.created && undo.info.path==path && undo.info.preview.contains("Uzay"))
                s.revert(undo)
                try check(try Data(contentsOf:file)==originalPage)
                try check(!s.undoStore.contains(key) && s.thread.messages.last?.runs.last?.status=="undone")
            }
            print("OK \(client.title) manual Muşmula advice, controller autoapproval, real worker edits and exact undo")
        }
        print("OK manual commentary, stale advice, changed preview, task and session approvals, controller rewrite/review/cancellation, worker digests, preview identity and undo")
    }
}
