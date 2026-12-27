import Foundation

// The telemetry schema is deliberately closed. No user-supplied text, free-form
// tool/model names, chat identifiers, file paths, or endpoint identifiers.
enum PerformanceRoute:String, Codable, CaseIterable, Sendable {
    case evrenAgent, codexCLI, claudeCode, directAgent, localAgent, evrenPlan, evrenLocal, evrenCloud, localChat
    var title:String {
        switch self {
        case .evrenAgent:return "EVREN · Ajan"
        case .codexCLI:return "Codex CLI"
        case .claudeCode:return "Claude Code"
        case .directAgent:return "Yörünge · Ajan"
        case .localAgent:return "LM Studio · Ajan"
        case .evrenPlan:return "EVREN · Plan"
        case .evrenLocal:return "EVREN · Yerel"
        case .evrenCloud:return "EVREN · Bulut"
        case .localChat:return "LM Studio · Sohbet"
        }
    }
}

enum PerformanceOutcome:String, Codable, CaseIterable, Sendable {
    case completed, failed, stopped
    var title:String {
        switch self {
        case .completed:return "Tamamlandı"
        case .failed:return "Hata"
        case .stopped:return "Durduruldu"
        }
    }
}

enum PerformanceTool:String, Codable, CaseIterable, Sendable {
    case read_file, list_files, search_text, edit_file, create_file, run_command, test_preview, blocked
}

struct PerformanceCounts:Codable, Equatable, Sendable {
    var done=0, failed=0, denied=0, stopped=0
    var timed=0
    var seconds:Double=0
    var total:Int {done+failed+denied+stopped}
    var valid:Bool {
        [done,failed,denied,stopped,timed].allSatisfy{(0...100_000).contains($0)} &&
        timed<=total && (0...315_576_000).contains(seconds) && (timed>0 || seconds==0)
    }
}

struct PerformanceHelper:Codable, Equatable, Sendable {
    var role:Specialist?
    var reviewOf:Specialist?
    var outcome:PerformanceOutcome
    var seconds:Double?
    var reads=0
    var valid:Bool {
        (0...100_000).contains(reads) && (seconds.map{(0...31_557_600).contains($0)} ?? true)
        && (reviewOf==nil || (role != nil && reviewOf != role))
    }
}

struct PerformanceSample:Identifiable,Codable,Equatable,Sendable {
    // A fresh identity per measurement. Never reuse an ID from the conversation.
    var id=UUID()
    var date=Date()
    var route:PerformanceRoute
    var outcome:PerformanceOutcome
    var elapsed:Double
    var first:Double?
    var tokens:Int?
    var thinking:ThinkingMode?
    var approvalWait:Double=0
    var manual=0, automatic=0, rejected=0
    var requests=0, retries=0, compactions=0
    var tools:[PerformanceTool:PerformanceCounts]=[:]
    var helpers:[PerformanceHelper]=[]
    var valid:Bool {
        date.timeIntervalSince1970.isFinite && (0...31_557_600).contains(elapsed) &&
        (first.map{(0...elapsed).contains($0)} ?? true) && (0...elapsed).contains(approvalWait) &&
        (tokens.map{(1...2_147_483_647).contains($0)} ?? true) &&
        [manual,automatic,rejected,requests,retries,compactions].allSatisfy{(0...100_000).contains($0)} &&
        helpers.count<=64 && helpers.allSatisfy{$0.valid} && tools.values.allSatisfy{$0.valid}
    }
}

enum PerformancePeriod:Int, CaseIterable {
    case day=1, week=7, month=30
    var title:String {self == .day ? "24 saat":"\(rawValue) gün"}
    func select(_ all:[PerformanceSample], route:PerformanceRoute?, now:Date)->[PerformanceSample] {
        let from=now.addingTimeInterval(-Double(rawValue)*86400)
        return all.filter{$0.date>=from && $0.date<=now && (route==nil || $0.route==route)}
    }
}

extension PerformanceCounts {
    var average:Double? {timed>0 ? seconds/Double(timed):nil}
    mutating func add(_ other:PerformanceCounts) {
        done+=other.done;failed+=other.failed;denied+=other.denied;stopped+=other.stopped
        timed+=other.timed;seconds+=other.seconds
    }
}
struct PerformanceRoleSummary {
    var counts=PerformanceCounts()
    var reviews=0, reviewed=0, reads=0
    mutating func add(_ helper:PerformanceHelper) {
        switch helper.outcome {
        case .completed:counts.done+=1
        case .failed:counts.failed+=1
        case .stopped:counts.stopped+=1
        }
        if let duration=helper.seconds {counts.seconds+=duration;counts.timed+=1}
        if helper.reviewOf != nil {
            reviews+=1
            if helper.outcome == .completed {reviewed+=1}
        }
        reads+=helper.reads
    }
}

/// Times are per launched request. Parallel helper times never inflate
/// total wall time. Unknown usage is excluded from both rate terms.
struct PerformanceSummary {
    let rows:[PerformanceSample]
    var completed=0, failed=0, stopped=0
    var total=0.0, wait=0.0
    var manual=0, automatic=0, rejected=0
    var requests=0, retries=0, compactions=0
    var tokens=0, measured=0, tokenTime=0.0
    var firstTimes:[Double]=[]
    var tools:[PerformanceTool:PerformanceCounts]=[:]
    var calls=PerformanceCounts()
    var agents:[Specialist?:PerformanceRoleSummary]=[:]
    var helpers=PerformanceRoleSummary()
    var average:Double? {rows.isEmpty ? nil:total/Double(rows.count)}
    var first:Double? {
        guard !firstTimes.isEmpty else {return nil}
        let mid=firstTimes.count/2
        return (firstTimes[(firstTimes.count-1)/2]+firstTimes[mid])/2
    }
    var rate:Double? {tokenTime>0 ? Double(tokens)/tokenTime:nil}
    init(_ samples:[PerformanceSample]) {
        rows=samples
        for sample in rows {
            switch sample.outcome {
            case .completed:completed+=1
            case .failed:failed+=1
            case .stopped:stopped+=1
            }
            total+=sample.elapsed;wait+=sample.approvalWait
            manual+=sample.manual;automatic+=sample.automatic;rejected+=sample.rejected
            requests+=sample.requests;retries+=sample.retries;compactions+=sample.compactions
            if let first=sample.first { firstTimes.append(first) }
            if let amount=sample.tokens, sample.elapsed>0 {
                tokens+=amount;measured+=1;tokenTime+=sample.elapsed
            }
            for (tool,counts) in sample.tools {
                calls.add(counts);tools[tool,default:PerformanceCounts()].add(counts)
            }
            for helper in sample.helpers {
                helpers.add(helper)
                agents[helper.role,default:PerformanceRoleSummary()].add(helper)
            }
        }
        firstTimes.sort()
    }
    // Export only fixed vocabulary and numbers. Even the internal random
    // measurement IDs stay in the store. One line per filtered request.
    func csv()->Data {
        var text="ended_minute_utc,route,outcome,thinking,elapsed_s,first_text_s,output_tokens,approval_wait_s,manual,automatic,denied,requests,retries,compactions,helpers,helper_reports,peer_reviews,tools_done,tools_failed,tools_denied,tools_stopped\n"
        let timestamp=ISO8601DateFormatter()
        for row in rows {
            var counts=PerformanceCounts()
            for c in row.tools.values {counts.add(c)}
            let columns=[timestamp.string(from:row.date),row.route.rawValue,row.outcome.rawValue,
                         row.thinking?.rawValue ?? "",String(row.elapsed),row.first.map{String($0)} ?? "",
                         row.tokens.map{String($0)} ?? "",String(row.approvalWait)]
            let values=[row.manual,row.automatic,row.rejected,row.requests,row.retries,row.compactions,
                        row.helpers.count,row.helpers.filter{$0.outcome == .completed}.count,
                        row.helpers.filter{$0.reviewOf != nil}.count,counts.done,counts.failed,counts.denied,counts.stopped]
            text += (columns+values.map{String($0)}).joined(separator:",")+"\n"
        }
        return Data(text.utf8)
    }
}
