import Foundation

// The choice belongs to a single conversation. Expertise does not confer
// extra tools, an external model, an approval or an autonomous write grant.
struct TeamSettings:Codable,Equatable {
    let mode:TeamMode
    let selected:[Specialist]
    var peerReview=true
    static let automatic=TeamSettings(mode:.auto,selected:[])

    var valid:Bool {
        switch mode {
        case .manual:return (1...2).contains(selected.count) && Set(selected).count==selected.count
        case .solo,.auto:return selected.isEmpty
        }
    }
}

extension TeamSettings {
    init(from decoder:Decoder) throws {
        let box=try decoder.container(keyedBy:CodingKeys.self)
        mode=try box.decode(TeamMode.self,forKey:.mode)
        selected=try box.decode([Specialist].self,forKey:.selected)
        peerReview=try box.decodeIfPresent(Bool.self,forKey:.peerReview) ?? true
    }
}

extension TeamRoute {
    // Auto suggestions do not constrain the number of actual EVREN calls.
    var allowsPeerReview:Bool {mode == .auto || (mode == .manual && roles.count==2)}
}

enum PeerReviewStage:String,Codable {
    case assessing, partial, edited, readback, denied, skipped
}

extension Studio {
    var teamSettings:TeamSettings {
        guard nativeAgentMode,let settings=thread.teamSettings,settings.valid else {return .automatic}
        return settings
    }
    func chooseTeam(_ mode:TeamMode,selected:[Specialist]=[],peerReview:Bool?=nil) {
        guard nativeAgentMode,!active,!showConsent,!settingUpUnsloth else {return}
        let choice=TeamSettings(mode:mode,selected:mode == .manual ? selected:[],peerReview:peerReview ?? teamSettings.peerReview)
        guard choice.valid else {return}
        thread.teamSettings=choice
    }
    func routeTeam(_ prompt:String)->TeamRoute {
        let team=teamSettings
        return SpecialistRouter.route(prompt,mode:team.mode,selected:team.selected,hasProject:thread.root != nil)
    }
}

extension Post {
    // Only real CLI events create running specialists. Predicted roles are
    // kept separately for explaining dispatch, never counted as results.
    mutating func startHelper(key:String,title:String,roleID:String?,reviewOf:String?=nil) {
        guard !key.isEmpty,key.utf8.count<=256,!runs.contains(where:{$0.id==key}) else {return}
        let number=runs.filter(\.helper).count+1
        let role=team == nil ? nil:roleID.flatMap(Specialist.init(rawValue:))
        let target=reviewOf.flatMap(Specialist.init(rawValue:))
        if reviewOf != nil {
            guard let team,team.allowsPeerReview,let role,let target,role != target,
                  team.mode == .auto || Set(team.roles)==[role,target],
                  !runs.contains(where:{$0.helper && $0.specialist==role && $0.reviewOf != nil}) else {return}
        }
        let label=role.map { $0.title+" uzmanı" } ?? "Yardımcı \(number)"
        runs.append(Activity(id:key,name:"delegate_task",label:label,detail:String(title.prefix(300)),specialist:role,reviewOf:target,trail:AtlasTrail()))
    }

    mutating func updateHelper(key:String,event:[String:Any],ended:Bool) {
        guard let j=runs.firstIndex(where:{$0.helper && $0.id==key && $0.status=="running"}) else {return}
        var run=runs[j]
        if ended {
            run.trail?.finish()
            let report=String((event["summary"] as? String ?? "").prefix(4000))
                .trimmingCharacters(in:.whitespacesAndNewlines)
            let ok=event["ok"] as? Bool == true
            run.status = ok ? (report.isEmpty && team != nil ? "empty":"done"):"failed"
            if let ms=event["ms"] as? Int,ms>=0 {run.elapsed=ms}
            run.detail += "\n\n" + (report.isEmpty ? "Rapor alınamadı.":report)
        } else {
            let completion=event["type"] as? String == "agent_tool_end"
            if !completion {run.count += 1}
            run.trail?.receive(event,ended:completion)
        }
        runs[j]=run
    }
}
