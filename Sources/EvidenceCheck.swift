import Foundation
import Darwin

/// A local reference check. No file contents, absolute names, model calls or commands
/// leave this scope. A match verifies a location or literal, never program behavior.
enum EvidenceCheck {
    enum Status: Sendable { case matched, warning, uncertain }
    struct Item: Identifiable, Equatable, Sendable {
        let id: Int
        let reference: String
        let status: Status
        let message: String
        // Only requested for the open panel. Omitted from summary and copy.
        var excerpt: String?
    }
    struct Report: Equatable, Sendable {
        let items: [Item]
        let limited: Bool
        var warnings: Int { items.filter { $0.status == .warning }.count }
        var summary: String {
            let matches=items.filter { $0.status == .matched }.count
            let counts=items.isEmpty ? "Denetlenebilir dosya atfı yok" :
                "\(matches) eşleşme · \(warnings) uyarı · \(items.count-matches-warnings) belirsiz"
            return limited ? counts+" · Kısmi tarama" : counts
        }
        var detail: String {
            var lines=["Bu Mac’teki dosyalarla metin ve konum karşılaştırıldı. Çalışma akışı ve test sonuçları ayrıca sınanmalı."]
            if limited {lines.append("İşlem sınırına ulaşıldı. Bazı atıflar incelenemedi.")}
            for item in items {
                let tag = item.status == .warning ? "Uyarı" : item.status == .matched ? "Eşleşti" : "Belirsiz"
                lines.append("\(tag) · \(item.reference)\n\(item.message)")
            }
            return lines.joined(separator:"\n\n")
        }
    }
    private struct Citation {
        let path:String
        let start:Int?
        let end:Int?
        var reference:String {
            guard let start,let end else {return path}
            return path+":\(start)"+(end == start ? "" : "–\(end)")
        }
    }
    private static let extensions = "swift|[cm]?[jt]sx?|py|rs|go|java|kt|rb|cs|cpp|cc|c|hpp|h|m|mm|lua|gd|php|sql|sh|html?|vue|svelte|css|scss|json|ya?ml|toml|plist|mdx?|txt|rst|xml|lock|env|key|pem"
    // Consume unsafe path prefixes too. An absolute or hidden path must never
    // turn into a valid citation by matching only its final component.
    private static let citation = try! NSRegularExpression(pattern:
        #"(?i)(?<![\p{L}\p{N}\p{M}_@~%.*?:/\\-])((?:(?:(?<=\x60)[\p{L}\p{N}\p{M}_~./\\ -]+|[\p{L}\p{N}\p{M}_~./\\-]*)\.(?:"# + extensions +
        #")))(?:(?::L?|#L)([0-9]+)(?:[-–—]L?([0-9]+))?)?(?![\p{L}\p{N}\p{M}_/\\-]|\.[a-z0-9])"#)
    private static let identifier = try! NSRegularExpression(pattern:#"[\x60“\"]([A-Za-z_][A-Za-z0-9_]{1,63})(?:\(\))?[\x60”\"]"#)
    private static let semver = try! NSRegularExpression(pattern:#"(?i)(?<![\p{L}\p{N}.])v?([0-9]{1,3}\.[0-9]{1,4}\.[0-9]{1,4})(?![0-9]|\.[0-9])"#)
    private static let absence=#"\b(?:yok(?:tur)?|olmadan|bulunmadi|bulunmuyor|mevcut degil|tanimli degil|icermiyor|not found|missing|absent|does not contain|no such)\b"#
    private static let docs=["md","mdx","rst","txt"]
    private static func version(_ text:String)->String? {
        guard let hit=semver.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)),
              let range=Range(hit.range(at:1),in:text) else {return nil}
        return String(text[range])
    }
    private static func folded(_ text:String)->String {
        text.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:Locale(identifier:"en_US_POSIX"))
            .replacingOccurrences(of:"ı",with:"i")
    }
    private static func validPath(_ raw:String)->String? {
        let path=raw.hasPrefix("./") ? String(raw.dropFirst(2)) : raw
        guard path.utf8.count<=300,let parts=try? ProjectTools.components(path),!parts.isEmpty,
              parts.joined(separator:"/")==path,
              !path.unicodeScalars.contains(where:{$0.properties.isDefaultIgnorableCodePoint}) else {return nil}
        return path
    }
    private enum ReadError: Error {case missing,blocked}
    private struct Source {
        let text:String
        let starts:[Int]
        init(_ bytes:Data) {
            text=String(decoding:bytes,as:UTF8.self)
            var indices=[Int]()
            for (i,unit) in text.utf16.enumerated() where i==0 || unit==10 {
                if i==0 {indices.append(0)}
                if unit==10 {indices.append(i+1)}
            }
            if bytes.last==10 {indices.removeLast()}
            starts=indices
        }
        func excerpt(at line:Int)->String? {
            guard line>0,line<=starts.count else {return nil}
            let raw=text as NSString
            return (max(1,line-2)...min(starts.count,line+2)).map { number in
                let start=starts[number-1]
                let end=number<starts.count ? starts[number] : raw.length
                let row=raw.substring(with:NSRange(location:start,length:min(end-start,240)))
                    .trimmingCharacters(in:.newlines)
                return (line==number ? "› ":"  ")+"\(number)  "+row+(end-start>240 ? "…":"")
            }.joined(separator:"\n")
        }
        func location(_ name:String,within span:ClosedRange<Int>?)->Int? {
            let first=span.map{starts[$0.lowerBound-1]} ?? 0
            let end=span.flatMap{$0.upperBound<starts.count ? starts[$0.upperBound]:nil} ?? text.utf16.count
            let pattern = #"(?<![\w$])"# + NSRegularExpression.escapedPattern(for:name) + #"(?![\w$])"#
            guard let expression=try? NSRegularExpression(pattern:pattern),
                  let found=expression.firstMatch(in:text,options:.withTransparentBounds,range:NSRange(location:first,length:end-first)) else {return nil}
            return starts.firstIndex(where:{$0>found.range.location}) ?? starts.count
        }
    }
    private final class Reader {
        let root:FileHandle
        let scan:ProjectTools.Scan
        var cache=[String:Source]()
        init?(_ folder:URL) {
            guard folder.standardizedFileURL.path != NSHomeDirectory(),folder.user==nil,folder.password==nil,
                  folder.port==nil,folder.query==nil,folder.fragment==nil,
                  let fd=try? ProjectTools.openRoot(folder) else {return nil}
            root=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
            var info=stat(),mount=statfs()
            guard fstatfs(fd,&mount)==0,mount.f_flags & UInt32(MNT_LOCAL) != 0,
                  fstat(fd,&info)==0,info.st_flags & UInt32(SF_DATALESS)==0 else {return nil}
            scan=ProjectTools.Scan(device:info.st_dev)
        }
        func read(_ path:String)throws->Source {
            if let hit=cache[path] {return hit}
            let parts=try ProjectTools.components(path)
            var node=root
            for (i,part) in parts.enumerated() {
                var st=stat()
                let parent=node.fileDescriptor
                guard fstatat(parent,part,&st,AT_SYMLINK_NOFOLLOW)==0 else {
                    throw errno==ENOENT ? ReadError.missing:ReadError.blocked
                }
                guard st.st_dev==scan.device,st.st_flags & UInt32(SF_DATALESS)==0 else {throw ReadError.blocked}
                let (child,folder)=try scan.openChild(parent,part)
                node=FileHandle(fileDescriptor:child,closeOnDealloc:true)
                guard folder==(i<parts.count-1), fstat(child,&st)==0,
                      st.st_flags & UInt32(SF_DATALESS)==0 else {throw ReadError.blocked}
            }
            var before=stat(),after=stat()
            let fd=node.fileDescriptor
            guard fstat(fd,&before)==0 else {throw ReadError.blocked}
            let bytes=try scan.read(fd)
            guard fstat(fd,&after)==0,after.st_size==bytes.count,after.st_nlink==1,
                  before.st_ctimespec.tv_sec==after.st_ctimespec.tv_sec,
                  before.st_ctimespec.tv_nsec==after.st_ctimespec.tv_nsec else {throw ReadError.blocked}
            let result=Source(bytes)
            cache[path]=result
            return result
        }
        func currentVersion()->String? {
            if let package=try? read("package.json").text,
               let json=try? JSONSerialization.jsonObject(with:Data(package.utf8)) as? [String:Any],
               let raw=json["version"] as? String {return version(raw)}
            if let plist=try? read("Info.plist").text,
               let dict=try? PropertyListSerialization.propertyList(from:Data(plist.utf8),format:nil) as? [String:Any],
               let raw=dict["CFBundleShortVersionString"] as? String {return version(raw)}
            return nil
        }
    }

    static func inspect(_ report:String,root:URL,projectVersion:String?=nil,testPaths:[String]=[],
                        projectPaths:[String]=[],includeExcerpts:Bool=false) -> Report {
        guard let reader=Reader(root) else {
            return Report(items:[Item(id:0,reference:"Proje",status:.uncertain,message:"Yerel proje klasörü açılamadı.")],limited:false)
        }
        var items=[Item](),seen=Set<String>()
        let input=String(decoding:report.utf8.prefix(65536),as:UTF8.self)
        var limited=report.utf8.count>65536
        var attempts=0
        func add(_ reference:String,_ status:Status,_ message:String,at line:Int?=nil) {
            if items.count>=32 {limited=true;return}
            if seen.insert(reference+"\n"+message).inserted {
                var item=Item(id:items.count,reference:reference,status:status,message:message)
                if includeExcerpts {
                    let parts=reference.split(separator:":",maxSplits:1)
                    if let path=parts.first,let source=reader.cache[String(path)] {
                        let first=parts.count>1 ? Int(parts[1].prefix(while: \.isNumber)):nil
                        item.excerpt=source.excerpt(at:line ?? first ?? 1)
                    }
                }
                items.append(item)
            }
        }
        lazy var current=projectVersion.flatMap(version) ?? reader.currentVersion()
        lazy var byName=Dictionary(grouping:projectPaths.prefix(4096)) { ($0 as NSString).lastPathComponent }
        // Prefer a specific test for the named component over a short word
        // elsewhere on the line or a duplicate inside a packaged release.
        lazy var tests=testPaths.prefix(2048).compactMap(validPath).map {path -> (path:String,key:String,copy:Bool) in
            let stem=folded((path as NSString).lastPathComponent).split(separator:".").first.map(String.init) ?? ""
            let key=stem.replacingOccurrences(of:#"^test[_-]|tests?$"#,with:"",options:.regularExpression)
            let copy=path.lowercased().split(separator:"/").contains {["release","releases","dist","build","vendor"].contains($0)}
            return (path,key.filter{$0.isLetter || $0.isNumber},copy)
        }.filter{$0.key.count>=4}.sorted {a,b in
            if a.copy != b.copy {return !a.copy}
            if a.key.count != b.key.count {return a.key.count>b.key.count}
            return a.path.count<b.path.count
        }
        // Pair an identifier with at most one unambiguous code file per line.
        lineLoop: for raw in input.split(whereSeparator: \.isNewline) {
            if reader.scan.expired || reader.scan.stopped || items.count>=32 {limited=true;break}
            if raw.utf8.count>4096 {limited=true;continue}
            if !raw.contains(".") && !raw.localizedCaseInsensitiveContains("test") {continue}
            let line=String(raw).replacingOccurrences(of:#"(?i)\b(?:https?|file|ftp)://[^\s)\x60]+"#,with:"",options:.regularExpression)
            let full=NSRange(line.startIndex...,in:line)
            let refs=citation.matches(in:line,range:full)
            let words=folded(line)
            if refs.isEmpty && !words.contains("test") {continue}
            let absenceRange=words.range(of:absence,options:.regularExpression)
            let negative=absenceRange != nil
            let testResult=words.contains("test") && words.range(of:#"\b(?:gecti|basarili|basarisiz|passed|failed|green)\b"#,options:.regularExpression) != nil
            let behavior=testResult || words.range(of:#"\b(?:aktif|devre disi|calisma yolu|calisiyor|cagriliyor|ulasilamaz|uretimde|runtime|executed|unreachable|active path|dead code|olu)\b"#,options:.regularExpression) != nil
            let code=Set(refs.compactMap{Range($0.range(at:1),in:line).map{String(line[$0])}}
                .filter{!docs.contains(($0 as NSString).pathExtension.lowercased())})
            let names=identifier.matches(in:line,range:full)
            let selected=names.count==1 ? names.first : negative ? names.last(where:{hit in
                guard let range=Range(hit.range,in:line) else {return false}
                let after=String(line[range.upperBound...].prefix(65))
                return folded(after).range(of:#"^[^\x60“”\"]{0,48}"#+absence,options:.regularExpression) != nil
            }):nil
            let name=selected.flatMap{Range($0.range(at:1),in:line).map{String(line[$0])}}
            for ref in refs {
                attempts+=1
                if attempts>48 || items.count>=32 || reader.scan.expired || reader.scan.stopped {limited=true;break lineLoop}
                guard let pathRange=Range(ref.range(at:1),in:line),let original=validPath(String(line[pathRange])) else {
                    add("Kısıtlı yol",.uncertain,"Bu atıf proje okuma kurallarının dışında.");continue
                }
                func number(_ index:Int)->Int? {
                    guard let range=Range(ref.range(at:index),in:line) else {return nil}
                    return Int(line[range]) ?? 0
                }
                let start=number(2),end=number(3) ?? start
                var path=original
                let source:Source
                do {
                    do {source=try reader.read(path)}
                    catch ReadError.missing {
                        // A shorthand must have one unique candidate in the map. Reopen
                        // it against the current root instead of trusting index metadata.
                        if projectPaths.count>4096 {
                            limited=true
                            add(path,.uncertain,"Kısa yol doğrulanamadı. Projeye göre tam yol gerekli.")
                            continue
                        }
                        let sameName=byName[(original as NSString).lastPathComponent] ?? []
                        let candidates=sameName.filter{$0.hasSuffix("/"+original)}
                        guard candidates.count<=1 else {
                            add(path,.uncertain,"Birden çok eşleşme var. Projeye göre tam yol gerekli.");continue
                        }
                        guard let candidate=candidates.first,let resolved=validPath(candidate) else {
                            add(Citation(path:path,start:start,end:end).reference,
                                negative && start==nil ? .uncertain:.warning,"Bu göreli yolda dosya bulunamadı.")
                            continue
                        }
                        path=resolved
                        source=try reader.read(resolved)
                    }
                } catch {add(Citation(path:path,start:start,end:end).reference,.uncertain,"Dosya değişmiş veya güvenli okuma sınırları dışında olabilir.");continue}
                let cite=Citation(path:path,start:start,end:end)
                var span:ClosedRange<Int>?
                if let start,let end {
                    guard start>0,start<=end,end<=source.starts.count else {
                        add(cite.reference,.warning,"Satır aralığı geçersiz. Dosyada \(source.starts.count) satır var.")
                        continue
                    }
                    span=start...end
                }
                if docs.contains((path as NSString).pathExtension.lowercased()),
                   let current,let doc=version(String(source.text.prefix(300).prefix(while:{!$0.isNewline}))) ?? version((path as NSString).lastPathComponent),
                   current != doc {
                    add(cite.reference,.warning,"Belge sürümü \(doc), proje sürümü \(current). Güncelliğini ayrıca incele.",at:1)
                    continue
                }
                if refs.count==1 || (code.count==1 && code.contains(original)),let name {
                    if let actual=source.location(name,within:span) {
                        add(cite.reference,negative ? .warning : behavior ? .uncertain:.matched,
                            negative ? "Yokluk ifadesini kontrol et. \(name) metni \(actual). satırda geçiyor." :
                                "\(name) metni \(actual). satırda geçiyor." + (behavior ? " Çalışma akışı sınanmadı.":""),at:actual)
                    } else if let actual=source.location(name,within:nil) {
                        add(cite.reference,.warning,"\(name) belirtilen aralıkta bulunamadı. Dosyada \(actual). satırda geçiyor.",at:actual)
                    } else {
                        add(cite.reference,.uncertain,"\(name) bu dosyada birebir bulunamadı. Proje geneli için sonuç çıkarılamaz.")
                    }
                } else if behavior {
                    add(cite.reference,.uncertain,"Atıf bulundu. Bu yolun çalışıp çalışmadığı ayrıca sınanmalı.")
                } else if span != nil && !negative && names.isEmpty {
                    add(cite.reference,.matched,"Satır aralığı mevcut. İddianın anlamı ayrıca incelenmeli.")
                } else if span != nil {
                    add(cite.reference,.uncertain,"Satır aralığı mevcut. Alıntı ile atıf tekil olarak eşleştirilemedi.")
                } else {
                    add(cite.reference,.uncertain,"Dosya okundu. İddiayı sınamak için satır numarası ve tek bir alıntı ekle.")
                }
            }
            if words.contains("test") {
                if let absenceRange {
                    // A single sentence may list several tested modules before
                    // naming the one that is alleged to have no coverage.
                    let before=words[..<absenceRange.lowerBound].suffix(110).filter{$0.isLetter || $0.isNumber}
                    let after=words[absenceRange.upperBound...].prefix(80).filter{$0.isLetter || $0.isNumber}
                    var closest:(path:String,distance:Int,copy:Bool)?
                    for test in tests {
                        if test.copy && closest?.copy==false {break}
                        var distance=Int.max
                        if let match=before.range(of:test.key,options:.backwards) {
                            distance=before.distance(from:match.upperBound,to:before.endIndex)
                        }
                        if let match=after.range(of:test.key) {
                            distance=min(distance,after.distance(from:after.startIndex,to:match.lowerBound))
                        }
                        if distance<(closest?.distance ?? Int.max) {closest=(test.path,distance,test.copy)}
                    }
                    if let candidate=closest?.path,
                       (try? reader.read(candidate)) != nil {
                        add(candidate,.uncertain,"İlgili olabilecek bir test dosyası var. Kapsamı ve sonucu incelenmeli.")
                    } else {
                        add("Test kapsamı",.uncertain,"Bir testin bulunmadığı dosya adlarından kesinleştirilemez.")
                    }
                } else if testResult {
                    add("Test sonucu",.uncertain,"Bu denetim test çalıştırmadı. Sonucu güncel test çıktısıyla karşılaştır.")
                }
            }
        }
        return Report(items:items,limited:limited || reader.scan.stopped)
    }
}
