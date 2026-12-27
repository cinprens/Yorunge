import Foundation

struct VisualSeries:Equatable, Decodable {
    let name:String
    let values:[Double]
}
struct VisualEvent:Equatable, Decodable {
    let date:String
    let label:String
    let detail:String?
}

// Model content is data only. Bound the work before laying out any views.
struct VisualSpec:Equatable {
    let kind:VisualKind
    let title:String
    var unit=""
    var labels=[String]()
    var series=[VisualSeries]()
    var nodes=[String]()
    var edges=[[Int]]()
    var edgeLabels=[String]()
    var events=[VisualEvent]()
    var columns=[String]()
    var rows=[[String]]()

    private struct Payload:Decodable {
        let type:String
        let title:String
        let unit:String?
        let labels:[String]?
        let series:[VisualSeries]?
        let nodes:[String]?
        let edges:[[Int]]?
        let edgeLabels:[String]?
        let events:[VisualEvent]?
        let columns:[String]?
        let rows:[[Cell]]?
    }
    private struct Cell:Decodable {
        let text:String
        init(from decoder:Decoder) throws {
            let box=try decoder.singleValueContainer()
            if let value=try? box.decode(String.self) {text=value}
            else {
                let number=try box.decode(Double.self)
                guard VisualSpec.allowed(number) else {throw CocoaError(.coderInvalidValue)}
                text=VisualSpec.number(number)
            }
        }
    }
    private static func allowed(_ value:Double)->Bool {
        value.isFinite && (value==0 || (1e-6...1e12).contains(abs(value)))
    }
    private static func short(_ string:String,_ max:Int,empty:Bool=false)->Bool {
        (empty || !string.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty) &&
        string.count<=max && string.utf8.count<=max*6 &&
        string.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) && !$0.properties.isBidiControl }
    }
    private static func names(_ strings:[String])->Bool {
        strings.allSatisfy{short($0,48)} && Set(strings.map{$0.trimmingCharacters(in:.whitespaces)}).count==strings.count
    }
    static func parse(_ json:String)->VisualSpec? {
        guard json.utf8.count<=24576,
              let value=try? JSONDecoder().decode(Payload.self,from:Data(json.utf8)),
              let type=VisualKind(rawValue:value.type),short(value.title,96) else {return nil}
        var spec=VisualSpec(kind:type,title:value.title)
        switch type {
        case .bar,.line,.donut:
            guard let labels=value.labels, (1...36).contains(labels.count), names(labels),
                  let series=value.series, (1...4).contains(series.count), names(series.map(\.name)),
                  series.allSatisfy({$0.values.count == labels.count && $0.values.allSatisfy(allowed)}),
                  short(value.unit ?? "",18,empty:true) else {return nil}
            spec.unit=value.unit ?? ""
            spec.series=series
            spec.labels=labels
            if type == .donut && !spec.canDonut {return nil}
            if type == .line && labels.count<2 {return nil}
        case .flow:
            guard let nodes=value.nodes, (2...12).contains(nodes.count), names(nodes),
                  let edges=value.edges, (1...18).contains(edges.count),
                  edges.allSatisfy({$0.count == 2 && $0[0] != $0[1] && $0.allSatisfy(nodes.indices.contains)}),
                  Set(edges).count == edges.count else {return nil}
            let captions=value.edgeLabels ?? Array(repeating:"",count:edges.count)
            guard captions.count==edges.count, captions.allSatisfy({short($0,18,empty:true)}) else {return nil}
            spec.nodes=nodes
            spec.edges=edges
            spec.edgeLabels=captions
        case .timeline:
            guard let events=value.events, (1...12).contains(events.count),events.allSatisfy({
                short($0.date,36) && short($0.label,72) && short($0.detail ?? "",180,empty:true)
            }) else {return nil}
            spec.events=events
        case .table:
            guard let columns=value.columns, (2...6).contains(columns.count), names(columns),
                  let rows=value.rows,(1...36).contains(rows.count),rows.allSatisfy({
                $0.count==columns.count && $0.allSatisfy{short($0.text,120,empty:true)}
            }) else {return nil}
            spec.columns=columns
            spec.rows=rows.map{$0.map(\.text)}
        }
        return spec
    }
    var canDonut:Bool {
        series.count==1 && (2...8).contains(labels.count) && series[0].values.allSatisfy{$0>=0} && series[0].values.contains{$0>0}
    }
    static func number(_ value:Double)->String {
        value.formatted(.number.locale(Locale(identifier:"tr_TR")).precision(.fractionLength(0...6)))
    }
    var dataRows:[[String]] {
        switch kind {
        case .flow:
            return [["Başlangıç","Hedef","Koşul"]] + edges.enumerated().map{[nodes[$1[0]],nodes[$1[1]],edgeLabels[$0]]}
        case .timeline:
            return [["Zaman","Aşama","Açıklama"]] + events.map{[$0.date,$0.label,$0.detail ?? ""]}
        case .table: return [columns] + rows
        default:
            let headings=["Etiket"] + series.map {unit.isEmpty ? $0.name : $0.name+" ("+unit+")"}
            return [headings]+labels.indices.map { i in [labels[i]]+series.map{Self.number($0.values[i])} }
        }
    }
    var tableText:String {
        dataRows.map { row in
            row.map { cell in
                // Prevent formula interpretation when pasting untrusted labels into a sheet.
                guard let first=cell.first(where:{!$0.isWhitespace}),"=+@-".contains(first) else {return cell}
                if first == "-" && cell.dropFirst().allSatisfy({$0.isNumber || $0 == "," || $0 == "."}) {return cell}
                return "'" + cell
            }.joined(separator:"\t")
        }.joined(separator:"\n")
    }
}
