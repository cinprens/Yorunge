import Foundation

@main struct PerformanceTests {
    static func main() throws {
        let now=Date()
        let metrics=PerformanceCounts(done:1,failed:1,denied:1,stopped:1,timed:2,seconds:8)
        let a=PerformanceSample(date:now.addingTimeInterval(-86400),route:.evrenAgent,outcome:.completed,
            elapsed:10,first:3,tokens:90,approvalWait:4,manual:1,automatic:1,rejected:1,requests:4,retries:2,
            compactions:1,tools:[.edit_file:metrics],
            helpers:[PerformanceHelper(role:.qa,outcome:.completed,seconds:7,reads:2),
                     PerformanceHelper(role:.qa,reviewOf:.design,outcome:.failed,reads:1)])
        let b=PerformanceSample(date:now,route:.directAgent,outcome:.stopped,elapsed:8,first:1)
        let c=PerformanceSample(date:now.addingTimeInterval(-86401),route:.evrenAgent,outcome:.failed,elapsed:2,tokens:30)
        precondition([a,b,c].allSatisfy{$0.valid})
        precondition(PerformancePeriod.day.select([a,b,c],route:nil,now:now)==[a,b])
        precondition(PerformancePeriod.week.select([a,b,c],route:.evrenAgent,now:now)==[a,c])
        let empty=PerformanceSummary([])
        precondition(empty.first==nil && empty.rate==nil && empty.average==nil)
        let summary=PerformanceSummary([a,b,c])
        precondition(summary.first==2 && summary.rate==10 && summary.total==20 && summary.wait==4)
        precondition(summary.completed==1 && summary.stopped==1 && summary.failed==1 && summary.compactions==1)
        precondition(summary.manual==1 && summary.automatic==1 && summary.rejected==1 && summary.retries==2)
        precondition(summary.tools[.edit_file]==metrics && summary.calls.average==4)
        let role=summary.agents[.qa]!
        precondition(role.counts.done==1 && role.reviews==1 && role.reviewed==0 && role.reads==3 && role.counts.average==7)
        let csv=String(decoding:summary.csv(),as:UTF8.self)
        precondition(csv.split(separator:"\n").count==4 && !csv.contains(a.id.uuidString))
        precondition(csv.split(separator:"\n").allSatisfy{$0.split(separator:",",omittingEmptySubsequences:false).count==21})
        var invalid=a
        invalid.approvalWait=11
        precondition(!invalid.valid)
        invalid=a;invalid.first=Double.nan
        precondition(!invalid.valid)
        invalid=a;invalid.helpers[1].reviewOf = .qa
        precondition(!invalid.valid)
        print("OK local performance windows, outcomes, weighted rate, parallel roles, validation and filtered CSV")
    }
}
