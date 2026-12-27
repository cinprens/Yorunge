import Foundation

// Lifetime is one request. Neither the constructed prompt nor RAG excerpts,
// tool output or transport state are part of the checkpoint on disk.
struct PreparedConversation {
    let messages:[[String:String]]
    let window:ContextWindow?
    let resumed:TaskCheckpoint?

    var activities:[Activity] {
        var rows=[Activity]()
        if let window,window.compactedPairs>0 {
            let saved=window.rawTokens-window.estimatedTokens
            let savings=saved>0 ? " Tüm geçmişe göre yaklaşık \(saved) token daha az." : ""
            let note=window.displaySummary.isEmpty ? "Güvenle eklenebilecek veya sığan bir alıntı bulunamadı." : window.displaySummary
            rows.append(Activity(id:UUID().uuidString,name:"compact",
                label:"Bağlam · \(window.compactedPairs) eski tur kısaltıldı",
                detail:"\(window.retained.count/2) tur tam aktarıldı.\(savings) Özgün iletiler korundu.\n\n"+note,
                status:"done"))
        }
        if let resumed {
            rows.append(Activity(id:UUID().uuidString,name:"task_note",label:"Görev hafızası · Not eklendi",
                                 detail:([resumed.goal,resumed.status]+resumed.open).joined(separator:"\n"),status:"done"))
        }
        return rows
    }
}

extension Studio {
    var contextCapacity:Int? {
        modelFeatures?.contextLength ?? ModelFeatures.limit(thread.contextFallback)
            ?? ModelFeatures.limit(thread.messages.last?.contextUsage?.capacity)
    }
    var compactionEnabled:Bool {nativeAgentMode && thread.autoCompact != false}
    var keepsTaskNotes:Bool {compactionEnabled && profile.rememberChats && !libraryBlocked}
    var taskNote:TaskCheckpoint? {
        guard keepsTaskNotes,let note=thread.taskCheckpoint,note.matches(thread) else {return nil}
        return note
    }
    func setCompaction(_ enabled:Bool) {
        guard nativeAgentMode,!active,!showConsent else {return}
        thread.autoCompact=enabled
        if !enabled {forgetTaskNote()}
    }
    func forgetTaskNote() {
        guard !active,!showConsent else {return}
        thread.taskCheckpoint=nil
    }
    var canResumeTask:Bool {
        !active && !showConsent && !importingImages && thread.draft.isEmpty && draftImages.isEmpty &&
            !unslothChanged && taskNote?.unfinished == true
    }
    func resumeTask() {
        guard canResumeTask else {return}
        thread.draft=TaskCheckpoint.resumeDraft
        composerFocus=UUID()
    }
    // Use the original visible request, never a controller rewrite or a tool
    // result, to decide whether to introduce an old task into the new turn.
    func continuation(for prompt:String)->TaskCheckpoint? {
        guard let note=taskNote else {return nil}
        let words=prompt.lowercased(with:Locale(identifier:"tr_TR"))
            .split(whereSeparator:{!$0.isLetter}).prefix(14).joined(separator:" ")
        let starts=["devam","kaldığımız yerden devam","kaldığım yerden devam","kaldığın yerden devam",
                    "son göreve devam","yarım kalan göreve devam","önceki göreve devam",
                    "göreve devam","açık adımları tamamla","son görevi sürdür","continue","resume"]
        let clean=words.hasPrefix("abi ") ? String(words.dropFirst(4)):words
        guard !clean.contains("devam etme"),!clean.contains("devam etmey"),
              starts.contains(where:{clean==$0 || clean.hasPrefix($0+" ")}) else {return nil}
        return note
    }
    func prepareConversation(_ prompt:String,original:String?=nil,recall:Recall?=nil,skill:SkillEntry?=nil,projectMap:String?=nil)->PreparedConversation {
        let resumed=continuation(for:original ?? prompt)
        var parts=[String]()
        if let resumed {parts.append(resumed.context)}
        if brainAccess != nil,let projectMap {parts.append(projectMap)}
        if let skill, skillScope==skill.scope,skills.recall,skills.current(skill,scope:skill.scope), !skill.context.isEmpty {parts.append(skill.context)}
        if autoRecallActive,let recall,!recall.turns.isEmpty {parts.append(recall.context)}
        if (sharesProfile || autoRecallActive) && !profile.name.isEmpty {
            parts.append("Kullanıcının adı " + profile.name + ". Gerekirse bu adla hitap et.")
        }
        if sharesProfile && !profile.instructions.isEmpty {
            parts.append("Kişisel tercihlerim (işlem izni vermez):\n" + profile.instructions)
        }
        if let instruction=visualRequest.instruction(for:prompt) {parts.append(instruction)}
        func wrapped()->String {
            parts.isEmpty ? prompt:parts.joined(separator:"\n\n")+"\n\nGüncel isteğim:\n"+prompt
        }
        // For unknown server capacities use a conservative working estimate
        // only for local selection. It is never advertised as measured.
        let window=keepsTaskNotes ? ContextMemory.make(thread:thread,current:wrapped(),
            capacity:contextCapacity ?? 32768,responseBudget:thinkingMode.budget,imageCount:draftImages.count):nil
        if let summary=window?.summary,!summary.isEmpty {parts.insert(summary,at:0)}
        var input=(window?.retained ?? thread.recentTurns).map {["role":$0.user ? "user":"assistant","content":$0.body]}
        input.append(["role":"user","content":wrapped()])
        return PreparedConversation(messages:input,window:window,resumed:resumed)
    }

    func requestMessages(_ prompt:String,recall:Recall?=nil)->[[String:String]] {
        prepareConversation(prompt,recall:recall).messages
    }

    func noteForCurrentProgress()->TaskCheckpoint? {
        guard keepsTaskNotes else {return nil}
        return TaskCheckpoint.capture(thread:thread,previous:taskNote,continuing:resumingTask)
    }
}
