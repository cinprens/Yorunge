import Foundation
import CoreFoundation

/// Per-helper, transient display data. Never retain tool bodies, errors, or
/// arguments other than the explicit, filtered navigation fields below.
struct AtlasTrail: Sendable {
    struct Entry:Identifiable, Equatable, Sendable {
        let id:String
        let order:UInt64
        let name:String
        let path:String?
        let query:String?
        let line:Int?
        var status:String
        var count:Int
    }
    private struct Call:Hashable, Sendable {
        let helper:String
        let tool:String
        init?(_ event:[String:Any]) {
            guard let helper=event["id"] as? String,let tool=event["toolID"] as? String,
                  (1...256).contains(helper.utf8.count),(1...256).contains(tool.utf8.count),
                  !helper.allSatisfy(\.isWhitespace),!tool.allSatisfy(\.isWhitespace) else {return nil}
            self.helper=helper
            self.tool=tool
        }
    }
    private struct Pending:Sendable {
        let row:String
        let name:String
        let path:String?
    }

    private(set) var entries=[Entry]()
    private(set) var readPaths=Set<String>()
    private(set) var limited=false
    private var pending=[Call:Pending]()
    private var finished=false

    mutating func receive(_ event:[String:Any],ended:Bool) {
        guard !finished,let name=event["name"] as? String,
              ["read_file","list_files","search_text","blocked"].contains(name) else {return}
        if ended {
            guard let key=Call(event),let start=pending[key],start.name==name else {return}
            pending.removeValue(forKey:key)
            let result=event["status"] as? String
            let status=result=="done" ? "done" : result==nil ? "unknown":"error"
            // An older attempt can finish after the latest attempt. Preserve its
            // evidence without overwriting the newer start's line or status.
            if status=="done",name=="read_file",let path=start.path {
                if readPaths.count<1500 {readPaths.insert(path)}
                else if !readPaths.contains(path) {limited=true}
            }
            if let i=entries.firstIndex(where:{$0.id==start.row}) {entries[i].status=status}
            return
        }

        let blocked=name=="blocked"
        let path=blocked ? nil:Self.relative(event["path"],file:name=="read_file")
        let query=name=="search_text" ? Self.literal(event["query"]):nil
        let line=name=="read_file" && path != nil ? Self.number(event["line"]):nil
        var count=1
        if let i=entries.firstIndex(where:{$0.name==name && $0.path==path && $0.query==query}) {
            let previous=entries.remove(at:i)
            count=previous.count<Int.max ? previous.count+1:previous.count
        }
        let id=UUID().uuidString
        var status=blocked ? "error":"unknown"
        if !blocked,let key=Call(event) {
            if let ambiguous=pending.removeValue(forKey:key) {
                if let i=entries.firstIndex(where:{$0.id==ambiguous.row}) {entries[i].status="unknown"}
            } else if pending.count<1500 {
                pending[key]=Pending(row:id,name:name,path:path)
                status="running"
            } else {limited=true}
        }
        entries.insert(Entry(id:id,order:DispatchTime.now().uptimeNanoseconds,name:name,path:path,
                             query:query,line:line,status:status,count:count),at:0)
        if entries.count>128 {entries.removeLast();limited=true}
    }

    mutating func finish() {
        finished=true
        pending.removeAll()
        for i in entries.indices where entries[i].status=="running" {entries[i].status="unknown"}
    }

    private static func number(_ raw:Any?) -> Int? {
        guard let value=raw as? NSNumber,CFGetTypeID(value) != CFBooleanGetTypeID(),
              let line=raw as? Int,(1...262145).contains(line) else {return nil}
        return line
    }
    private static let sensitive=try! NSRegularExpression(pattern:
        #"credential|secret|passw|passwd|passphrase|private[ _-]?key|api[ _-]?(?:key|anahtar)|token|cookie|bearer|authorization|sifre|parola|github_pat|evren_llm|yorunge_wait|(?:^|[^a-z0-9])(?:sk-|gh[pousr]_|glpat-|xox[baprs]-|eyj[\w-]+\.)|[a-z0-9]{32}|\d{10}|(?:\d{1,3}\.){3}\d{1,3}|[@%=:]"#)
    private static func readable(_ value:String)->Bool {
        guard !value.isEmpty,value.unicodeScalars.allSatisfy({
            !$0.properties.isDefaultIgnorableCodePoint && !CharacterSet.controlCharacters.contains($0) &&
            !CharacterSet.newlines.contains($0)
        }),MemoryPrivacy.eligible(value),(try? ProjectTools.validateText(Data(value.utf8))) != nil else {return false}
        let folded=value.folding(options:[.widthInsensitive,.diacriticInsensitive,.caseInsensitive],
                                 locale:Locale(identifier:"en_US_POSIX")).replacingOccurrences(of:"ı",with:"i")
        return sensitive.firstMatch(in:folded,range:NSRange(folded.startIndex...,in:folded))==nil
    }
    static func relative(_ raw:Any?,file:Bool)->String? {
        guard let path=raw as? String,let parts=try? ProjectTools.components(path),
              readable(path),parts.allSatisfy({$0==$0.trimmingCharacters(in:.whitespaces)}) else {return nil}
        if parts.isEmpty {return !file && path=="." ? ".":nil}
        return parts.joined(separator:"/")
    }
    private static func literal(_ raw:Any?)->String? {
        guard let query=raw as? String,query.utf8.count<=160,readable(query),
              query.unicodeScalars.allSatisfy({CharacterSet.alphanumerics.contains($0) ||
                  " ._+-*?^$|()[]{}/".unicodeScalars.contains($0)}),
              query.range(of:#"(?i)(?:\.\.|\.env\b|(?:^|[^a-z0-9_])\/|\$\()"#,options:.regularExpression)==nil else {return nil}
        return query
    }
}
