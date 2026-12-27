import Foundation

extension PerformanceRoute {
    @MainActor init(_ session:Studio) {
        switch session.thread.mode {
        case .local:self=session.agentMode ? .localAgent:.localChat
        case .evrenLocal:self = .evrenLocal
        case .evren:self = .evrenCloud
        case .unsloth:
            if let cli=session.externalCLI {self=cli == .codex ? .codexCLI:.claudeCode;return}
            self=session.evrenAgentMode ? .evrenAgent : (session.unslothAgentMode ? .directAgent:.evrenPlan)
        }
    }
}

// Lives only between a worker's successful launch and its single terminal
// callback. Measure wall time monotonically, even across sleep and clock edits.
struct PerformanceCapture {
    let generation:UUID
    private let start:ContinuousClock.Instant
    private var waitingSince:ContinuousClock.Instant?
    private var wait:Duration = .zero
    private var sample:PerformanceSample
    // Run positions are stable within this post. Keep no helper IDs or text.
    private var reads:[Int:Int]=[:]

    init(route:PerformanceRoute, generation:UUID, start:ContinuousClock.Instant = .now) {
        self.generation=generation
        self.start=start
        sample=PerformanceSample(route:route,outcome:.failed,elapsed:0)
    }

    private func seconds(_ value:Duration)->Double {
        let parts=value.components
        return max(0,Double(parts.seconds)+Double(parts.attoseconds)/1e18)
    }

    mutating func visible(_ text:String, now:ContinuousClock.Instant = .now) {
        guard sample.first==nil,text.contains(where:{!$0.isWhitespace}) else {return}
        sample.first=seconds(start.duration(to:now))
    }
    mutating func waiting(_ shown:Bool, now:ContinuousClock.Instant = .now) {
        if shown {
            if waitingSince==nil {waitingSince=now}
        } else if let since=waitingSince {
            wait += since.duration(to:now)
            waitingSince=nil
        }
    }
    mutating func decision(allowed:Bool, automatic:Bool=false) {
        if !allowed {sample.rejected+=1}
        else if automatic {sample.automatic+=1}
        else {sample.manual+=1}
    }
    mutating func request() {sample.requests+=1}
    mutating func retry() {sample.retries+=1}
    mutating func compact() {sample.compactions+=1}

    // Helper tool events are starts only. Do not invent successful results
    // or durations, or count a blocked attempt as an observed read.
    mutating func helperTool(_ name:String, run:Int) {
        switch name {
        case "list_files","read_file","search_text":reads[run,default:0]+=1
        case "blocked":sample.tools[.blocked,default:PerformanceCounts()].denied+=1
        default:break
        }
    }
    private func tool(_ name:String)->PerformanceTool? {
        switch name {
        case "list_dir":return .list_files
        case "grep","glob":return .search_text
        case "denied":return .blocked
        default:return PerformanceTool(rawValue:name)
        }
    }
    private func duration(_ run:Activity)->Double? {
        guard let ms=run.elapsed,(0...31_557_600_000).contains(ms) else {return nil}
        return Double(ms)/1000
    }
    func finish(_ post:Post, stopped:Bool, now:ContinuousClock.Instant = .now, date:Date=Date())->PerformanceSample {
        var result=sample
        result.date=Date(timeIntervalSince1970:floor(date.timeIntervalSince1970/60)*60)
        result.elapsed=seconds(start.duration(to:now))
        result.approvalWait=min(result.elapsed,seconds(wait + (waitingSince?.duration(to:now) ?? .zero)))
        result.outcome=stopped ? .stopped:(post.problem.isEmpty ? .completed:.failed)
        result.tokens=(1...2_147_483_647).contains(post.tokens) ? post.tokens:nil
        result.thinking=post.thinking
        for (index,run) in post.runs.enumerated() {
            if run.helper {
                let outcome:PerformanceOutcome
                switch run.status {
                case "done":outcome = .completed
                case "stopped","running":outcome = .stopped
                default:outcome = .failed
                }
                result.helpers.append(PerformanceHelper(role:run.specialist,reviewOf:run.reviewOf,
                    outcome:outcome,seconds:duration(run),reads:reads[index,default:0]))
            } else if let key=tool(run.name) {
                var counts=result.tools[key,default:PerformanceCounts()]
                switch run.status {
                case "done":counts.done+=1
                case "denied":counts.denied+=1
                case "stopped","running","approval":counts.stopped+=1
                default:counts.failed+=1
                }
                if let time=duration(run) {counts.seconds+=time;counts.timed+=1}
                result.tools[key]=counts
            }
        }
        return result
    }
}
