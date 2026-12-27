import Foundation

/// Convert only fully understood inputs. Unrecognized tables and diagrams
/// stay in their original Markdown/code view.
enum VisualConversions {
    private static func spec(_ fields:[String:Any]) -> VisualSpec? {
        guard let data = try? JSONSerialization.data(withJSONObject:fields) else {return nil}
        return VisualSpec.parse(String(decoding:data,as:UTF8.self))
    }

    private static func trim(_ text:String) -> String {
        text.trimmingCharacters(in:.whitespaces)
    }

    private static let units:Set<String> = [
        "%","₺","€","$","£","TL","TRY","USD","EUR","GBP","adet","kişi","puan",
        "sn","s","ms","µs","ns","dk","sa","saat","gün","hafta","ay","yıl",
        "B","KB","MB","GB","TB","KiB","MiB","GiB","MB/s","GB/s","Mbps",
        "token","token/sn","token/s","tok/s","t/s","FPS","fps","Hz","MHz","GHz",
        "kg","g","mg","km","m","cm","mm","m²","m³","km/sa","km/h","L","ml","°C","°F","W","kWh"
    ]

    private static func header(_ value:String) -> (String,String)? {
        let raw = trim(value)
        let marks = CharacterSet(charactersIn:"()%₺€$£[]")
        if let start = raw.lastIndex(of:"(") {
            guard raw.hasSuffix(")") else {return nil}
            let unit = trim(String(raw[raw.index(after:start)...].dropLast()))
            let name = trim(String(raw[..<start]))
            guard !name.isEmpty, name.rangeOfCharacter(from:marks)==nil, units.contains(unit) else {return nil}
            return (name,unit)
        }
        if let last = raw.split(whereSeparator: \.isWhitespace).last, units.contains(String(last)),
           last.count < raw.count || last.count > 1 || last.first?.isLetter == false {
            let name = trim(String(raw.dropLast(last.count)))
            guard name.rangeOfCharacter(from:marks)==nil else {return nil}
            return (name.isEmpty ? raw:name, String(last))
        }
        guard !raw.isEmpty, raw.rangeOfCharacter(from:marks)==nil else {return nil}
        return (raw,"")
    }

    /// A lone separator followed by three digits can mean either grouping
    /// or a decimal fraction. Never guess from the Mac's locale.
    private static func number(_ input:String, headerUnit:String, decimal:inout Character?) -> (Double,String)? {
        var text = trim(input).replacingOccurrences(of:"\u{00a0}",with:" ").replacingOccurrences(of:"\u{202f}",with:" ")
        var unit = ""
        if let first = text.first, "%₺€$£".contains(first) {
            unit = String(first)
            text = trim(String(text.dropFirst()))
        }
        let sign = text.first == "-" ? -1.0 : 1.0
        if text.first == "-" || text.first == "+" {text.removeFirst()}
        let raw = trim(String(text.prefix { "0123456789., ".contains($0) }))
        let suffix = trim(String(text.dropFirst(raw.count)))
        if !suffix.isEmpty {
            guard unit.isEmpty, units.contains(suffix) else {return nil}
            unit = suffix
        }
        if unit.isEmpty {unit = headerUnit}
        guard !raw.isEmpty, headerUnit.isEmpty || headerUnit == unit else {return nil}

        let punctuation = raw.filter { $0 == "." || $0 == "," }
        var whole = raw, fraction = ""
        let mixed = punctuation.contains(",") && punctuation.contains(".")
        if let last = punctuation.last, punctuation.count == 1 || mixed {
            let parts = raw.components(separatedBy:String(last))
            guard parts.count == 2, !parts[1].isEmpty, parts[1].allSatisfy(\.isNumber) else {return nil}
            whole = parts[0]
            fraction = parts[1]
            guard fraction.count != 3 || whole == "0" || whole.count > 3,
                  decimal == nil || decimal == last else {return nil}
            decimal = last
        }
        let groups = whole.filter { !$0.isNumber }
        if let sep = groups.first {
            let parts = whole.components(separatedBy:String(sep))
            guard groups.allSatisfy({$0 == sep}), (1...3).contains(parts[0].count),
                  !parts[0].hasPrefix("0"), parts.dropFirst().allSatisfy({$0.count == 3}) else {return nil}
            if sep != " " {
                let style:Character = sep == "," ? "." : ","
                guard decimal == nil || decimal == style else {return nil}
                decimal = style
            }
            whole = parts.joined()
        }
        guard !whole.isEmpty, whole.count + fraction.count <= 15,
              let value = Double(whole + (fraction.isEmpty ? "" : "." + fraction)), value.isFinite else {return nil}
        return (sign * value,unit)
    }

    static func table(_ rows:[[String]]) -> VisualSpec? {
        guard (3...37).contains(rows.count), let names = rows.first, (2...5).contains(names.count),
              rows.allSatisfy({ row in row.count == names.count && row.allSatisfy {
                  $0.utf8.count <= 256 && !$0.contains(where: \.isNewline)
              }}), !trim(names[0]).isEmpty else {return nil}
        let labels = rows.dropFirst().map {trim($0[0])}
        guard Set(labels).count == labels.count, labels.allSatisfy({(1...48).contains($0.count)}) else {return nil}
        var decimal:Character?, unit:String?
        var series = [[String:Any]](), titles = [String]()
        for i in 1..<names.count {
            guard let (name,hint) = header(names[i]), !titles.contains(name) else {return nil}
            var values = [Double]()
            for row in rows.dropFirst() {
                guard let (value,measure) = number(row[i],headerUnit:hint,decimal:&decimal),
                      unit == nil || unit == measure else {return nil}
                unit = measure
                values.append(value)
            }
            titles.append(name)
            series.append(["name":name,"values":values])
        }
        return spec(["type":"bar","title":titles.count == 1 ? titles[0]:trim(names[0]),
                     "unit":unit ?? "","labels":labels,"series":series])
    }

    // This is a text-only subset, never a Mermaid interpreter. Each statement
    // must consist solely of plain nodes and arrows with optional labels.
    private static func plain(_ raw:String, limit:Int) -> String? {
        var value = trim(raw)
        if value.count >= 2, value.first == "\"", value.last == "\"" {
            value = trim(String(value.dropFirst().dropLast()))
        }
        guard (1...limit).contains(value.count), value.allSatisfy({
            $0.isLetter || $0.isNumber || " _-+?,!%".contains($0)
        }) else {return nil}
        return value
    }

    static func mermaid(_ code:String) -> VisualSpec? {
        guard code.utf8.count <= 8192 else {return nil}
        let lines = code.split { $0.isNewline || $0 == ";" }.map { trim(String($0)) }.filter { !$0.isEmpty }
        guard (2...31).contains(lines.count) else {return nil}
        let head = lines[0].split(whereSeparator: \.isWhitespace)
        guard head.count == 2, ["graph","flowchart"].contains(head[0]),
              ["LR","RL","TB","BT","TD"].contains(head[1]) else {return nil}
        var ids = [String](), titles = [String:String]()
        var edges = [[Int]](), labels = [String]()
        func node(_ text:String, standalone:Bool) -> Int? {
            let id = String(text.prefix { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") })
            let body = trim(String(text.dropFirst(id.count)))
            guard (1...48).contains(id.count), id.first?.isNumber == false,
                  !["click","style","linkstyle","class","classdef","subgraph","end","direction",
                    "flowchart","graph","callback","href"].contains(id.lowercased()) else {return nil}
            if !body.isEmpty {
                guard body.count >= 3, ["[]","()","{}"].contains(String(body.prefix(1))+String(body.suffix(1))),
                      let title = plain(String(body.dropFirst().dropLast()), limit:48),
                      titles[id] == nil || titles[id] == title else {return nil}
                titles[id] = title
            } else if standalone {return nil}
            if let index = ids.firstIndex(of:id) {return index}
            guard ids.count < 12 else {return nil}
            ids.append(id)
            return ids.count - 1
        }
        for line in lines.dropFirst() {
            let chain = line.replacingOccurrences(of:"-->",with:"->").components(separatedBy:"->")
            var previous:Int?
            var outgoing = ""
            for (step,raw) in chain.enumerated() {
                var item = trim(raw), label = outgoing
                outgoing = ""
                if step > 0, item.first == "|" {
                    guard label.isEmpty, let end = item.dropFirst().firstIndex(of:"|"),
                          let title = plain(String(item[item.index(after:item.startIndex)..<end]),limit:18) else {return nil}
                    label = title
                    item = trim(String(item[item.index(after:end)...]))
                }
                if step < chain.count - 1, let span = item.range(of:" -- ") {
                    guard let title = plain(String(item[span.upperBound...]),limit:18) else {return nil}
                    outgoing = title
                    item = trim(String(item[..<span.lowerBound]))
                }
                guard let current = node(item,standalone:chain.count == 1) else {return nil}
                if let previous {
                    let edge = [previous,current]
                    guard previous != current, edges.count < 18, !edges.contains(edge) else {return nil}
                    edges.append(edge)
                    labels.append(label)
                }
                previous = current
            }
        }
        let nodes = ids.map {titles[$0] ?? $0}
        guard !edges.isEmpty, Set(nodes).count == nodes.count else {return nil}
        return spec(["type":"flow","title":"Akış şeması","nodes":nodes,"edges":edges,"edgeLabels":labels])
    }
}
