import Foundation

// Only the live controller can provide a completed WebKit trial. CLI status
// events and statements in the final answer are insufficient on their own.
struct SkillRun {
    struct Check {
        let row:String
        let path:String
        let digest:String
        let proof:SkillProof
        let actions:[String]
    }
    let scope:String
    let threadID:UUID
    let target:UnslothTarget
    let route:PerformanceRoute
    let mode:SkillMode
    let used:SkillEntry?
    let library:UUID
    let volume:UUID
    var check:Check?
    var invalid=false
}

struct SkillSample {
    let run:SkillRun
    let postID:UUID
    let evidence:SkillEvidence
    var token:String {SemanticText.key(postID.uuidString)}
}

extension Studio {
    var skillScope:String? {
        guard nativeAgentMode,profile.rememberChats,!libraryBlocked,
              let target=thread.unsloth,target==unslothProfile,target.model==thread.model,
              thread.root != nil || thread.projectID != nil,thread.root.map(ChatProject.safePath) != false,
              let data=try? JSONEncoder().encode([thread.projectID?.uuidString ?? "",
                  thread.root?.standardizedFileURL.path ?? "",target.address,target.model]) else {return nil}
        return SemanticText.key(String(decoding:data,as:UTF8.self))
    }
    var skillAccess:String? {
        guard let scope=skillScope,skills.available else {return nil}
        return ["skills-v1",thread.root == nil ? scope:"folder",skills.mode.rawValue,skills.recall ? "recall":"off"].joined(separator:"|")
    }
    var skillConsent:String {
        guard skillAccess != nil else {return ""}
        let retrieval=skills.recall ? " Bu projedeki ilgili etkin beceri de gönderilebilir.":""
        let previous=skills.recall ? " ve varsa yöntem":""
        let when=skills.mode == .manual ? "“İşe yaradı” dediğinde" : "Başarılı önizleme testinden sonra veya “İşe yaradı” dediğinde"
        return retrieval+" "+when+" kısa istek ve yanıt alıntıları, araç ve test eylemlerinin adları, test durumu\(previous), beceri çıkarma ve Muşmula denetimi için aynı modele iletilebilir. Beceri eşleştirmesi bu Mac’te BGE-M3 kullanabilir."
    }
    func setSkillMode(_ mode:SkillMode) {
        guard !active,!skillBusy,!showConsent,skills.available,mode != skills.mode else {return}
        resetSkillSession()
        skills.configure(mode:mode)
    }
    func setSkillRecall(_ enabled:Bool) {
        guard !active,!skillBusy,!showConsent,skills.available,enabled != skills.recall else {return}
        resetSkillSession()
        skills.configure(recall:enabled)
    }
    func skillChoices()->[SkillEntry] {
        guard skills.recall,let scope=skillScope,!needsConsent else {return []}
        return skills.candidates(scope:scope)
    }
    func validatedSuggestion()->SkillEntry? {
        guard let method=skillSuggestion,skills.recall,method.status == .active,
              let scope=skillScope,!needsConsent,skills.current(method,scope:scope) else {return nil}
        return method
    }
    func makeSkillRun(using method:SkillEntry?)->SkillRun? {
        guard let scope=skillScope,let target=thread.unsloth,skills.available,!needsConsent else {return nil}
        return SkillRun(scope:scope,threadID:thread.id,target:target,route:PerformanceRoute(self),
                        mode:skills.mode,used:method,library:skills.generation,volume:skills.storage.generation)
    }
    func recordSkillCheck(_ item:TestInvitation,status:String,count:Int,review:VisualReview?) {
        guard skillRun != nil else {return}
        guard let trial,trial.id==item.id,trial.invitation==item,trial.passed==true,
              status=="done",count==item.test.steps.count,
              item.test.visual ? review?.verdict == .verified : item.test.steps.contains(where:{$0.action=="expect"}),
              let row=thread.messages.last?.runs.last(where:{$0.name=="test_preview" && $0.status=="running"}),
              let root=thread.root,root.path==item.root,
              let bytes=try? PreviewFiles.read(root:root,path:item.test.path),bytes==trial.html else {
            skillRun?.invalid=true
            return
        }
        skillRun?.check = .init(row:row.id,path:item.test.path,digest:FileAction.contentDigest(bytes),
                               proof:item.test.visual ? .visual:.preview,actions:item.test.steps.map(\.action))
    }
    private func matchesRun(_ run:SkillRun)->Bool {
        !run.invalid && skills.available && skills.generation==run.library && skills.storage.generation==run.volume &&
            thread.id==run.threadID && skillScope==run.scope && PerformanceRoute(self)==run.route &&
            skills.mode==run.mode && !needsConsent
    }
    private func unchangedPage(_ run:SkillRun)->Bool {
        guard let check=run.check else {return true}
        guard let root=thread.root,let data=try? PreviewFiles.read(root:root,path:check.path) else {return false}
        return FileAction.contentDigest(data)==check.digest
    }
    func collectSkillSample() {
        defer {skillRun=nil}
        guard let run=skillRun,matchesRun(run),thread.messages.count>=2,
              let post=thread.messages.last,!post.user,post.ready,post.problem.isEmpty,
              post.model==run.target.model,post.cli==externalCLI,
              post.playReport.map({$0.status == .verified}) != false,
              post.plan.map({$0.valid && $0.completed==$0.steps.count}) != false,
              post.runs.contains(where:{$0.name=="cli"}),
              post.runs.allSatisfy({($0.status=="done" || ($0.status=="skipped" && $0.name=="memory")) && $0.name != "run_command" && $0.name != "blocked"}) else {return}
        let request=thread.messages[thread.messages.count-2]
        guard request.user,request.ready,request.problem.isEmpty,
              SkillReviewer.safe(request.body),SkillReviewer.safe(post.body),
              SkillReviewer.safe(request.body+"\n"+post.body) else {return}
        if let last=post.runs.lastIndex(where:{$0.name=="test_preview"}) {
            guard let check=run.check,check.row==post.runs[last].id,unchangedPage(run),
                  check.proof != .visual || post.playReport?.status == .verified else {return}
            for (i,row) in post.runs.enumerated() where row.mutation {
                guard i<last,row.relativePath==check.path else {return}
            }
        } else if run.check != nil || post.playReport != nil {return}
        let tools=Set(post.runs.map(\.name)).intersection(SkillEntry.knownTools).sorted()
        let source=SkillEvidence(request:request.body,answer:post.body,tools:tools,proof:run.check?.proof ?? .user,actions:run.check?.actions ?? [])
        let sample=SkillSample(run:run,postID:post.id,evidence:source)
        guard !skills.seen(sample.token) else {return}
        lastSkillSample=sample
        if run.mode != .manual,run.check != nil {beginLearning(sample)}
    }
    private func matchesSample(_ sample:SkillSample)->Bool {
        guard !active,!showConsent,let reply=thread.messages.last,reply.id==sample.postID,
              lastSkillSample?.postID==reply.id,reply.body==sample.evidence.answer,
              thread.messages.dropLast().last?.body==sample.evidence.request,
              !skills.seen(sample.token) else {return false}
        return matchesRun(sample.run)
    }
    var canTeachSkill:Bool {
        guard !skillBusy,let sample=lastSkillSample else {return false}
        return matchesSample(sample)
    }
    func teachLastSkill() {
        guard canTeachSkill,let sample=lastSkillSample else {return}
        beginLearning(sample)
    }
    func cancelLearning() {
        skillJob=nil
        skillTask?.cancel()
        skillTask=nil
        if skillBusy {skillNotice="Beceri incelemesi durduruldu."}
        skillBusy=false
    }
    func resetSkillSession() {
        cancelLearning()
        skillNotice=""
        skillSuggestion=nil
        skillRun=nil
        lastSkillSample=nil
    }
    func retractSkillEvidence(post:UUID) {
        let token=SemanticText.key(post.uuidString)
        let linked=skills.seen(token)
        if linked || lastSkillSample?.postID==post {resetSkillSession()}
        if linked {
            skills.retract(token)
            skillNotice="Geri alınan değişikliğe bağlı beceri kaydı güncellendi."
        }
    }
    private func beginLearning(_ sample:SkillSample) {
        guard !skillBusy,matchesSample(sample) else {return}
        guard unchangedPage(sample.run) else {
            lastSkillSample=nil
            skillNotice="Testten sonra sayfa değişti. Beceriyi kaydetmek için yeniden test et."
            return
        }
        let job=UUID()
        skillJob=job
        skillBusy=true
        skillNotice="Beceri önerisi hazırlanıyor…"
        skillTask=Task { [weak self] in
            guard let self,self.skillJob==job else {return}
            defer {
                if self.skillJob==job {
                    self.skillJob=nil
                    self.skillTask=nil
                    self.skillBusy=false
                }
            }
            do {try await self.learn(sample,job:job)}
            catch {
                guard self.skillJob==job else {return}
                self.skillNotice=(error as? Problem)?.localizedDescription ?? "İnceleme tamamlanamadı. Kütüphane değişmedi."
            }
        }
    }
    private func learn(_ sample:SkillSample,job:UUID) async throws {
        let run=sample.run, evidence=sample.evidence
        func check() throws {
            guard !Task.isCancelled,skillJob==job,matchesSample(sample),unchangedPage(run) else {
                throw Problem("Görev veya kütüphane değişti. Beceri kaydedilmedi.")
            }
        }
        try check()
        var previous=evidence.proof == .user ? nil:run.used
        let candidates=skills.candidates(scope:run.scope,includePending:true)
        if skills.recall,previous==nil,evidence.proof != .user,!candidates.isEmpty {
            previous=await SkillMatch.best(evidence.request,in:candidates,embed:skillEmbedding)
            try check()
        }
        let recipe:SkillRecipe
        if let previous {recipe=previous.recipe}
        else {
            recipe=try await extractSkill(evidence,target:run.target)
            try check()
            previous=candidates.first(where:{$0.recipe==recipe})
        }
        guard recipe.valid else {throw Problem("Beceri önerisi doğrulanamadı.")}
        skillNotice="Muşmula yöntemi ve dayanağını inceliyor…"
        let audit=try await inspectSkill(recipe,evidence:evidence,target:run.target)
        try check()
        guard audit.verified else {
            skillNotice=SkillReviewer.safeFeedback(audit.feedback) ? "Muşmula · "+audit.feedback:"Muşmula bu yöntemi doğrulayamadı."
            return
        }
        let saved=try skills.accept(recipe,audit:audit,source:run.route,scope:run.scope,token:sample.token,
                                    proof:evidence.proof,tools:evidence.tools,existing:previous?.id,used:run.used?.id)
        lastSkillSample=nil
        if saved.status == .pending {
            skillNotice="Muşmula uygun buldu · \(saved.recipe.title) · Önerilerde"
        } else if previous?.status == .pending {
            skillNotice="İki görevde doğrulandı ve etkinleşti · "+saved.recipe.title
        } else {skillNotice="Muşmula kullanımı doğruladı · "+saved.recipe.title}
    }
    private func extractSkill(_ evidence:SkillEvidence,target:UnslothTarget) async throws -> SkillRecipe {
        #if SKILL_TESTS
        if let extractOverride {return try await extractOverride(evidence)}
        #endif
        return try await SkillReviewer.extract(evidence,target:target)
    }
    private func inspectSkill(_ recipe:SkillRecipe,evidence:SkillEvidence,target:UnslothTarget) async throws -> SkillAudit {
        #if SKILL_TESTS
        if let auditOverride {return try await auditOverride(recipe,evidence)}
        #endif
        return try await SkillReviewer.audit(recipe,evidence:evidence,target:target)
    }
}
