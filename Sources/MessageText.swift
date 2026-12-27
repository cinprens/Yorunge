import SwiftUI
import AppKit

// Parse structural Markdown separately so code (including incomplete streamed
// fences) never goes through the inline parser or loses its indentation.
enum ReplyBlock: Equatable {
    case paragraph(String)
    case heading(Int, String)
    case quote(String)
    case item(Int, String, String)
    case code(String, String)
    case table([[String]])
    case graphic(VisualSpec,String?)
    case preparing
    case invalid(String)
    case divider

    static func parse(_ source:String, streaming:Bool=false, requested:Bool=false)->[ReplyBlock] {
        if requested && !streaming && source.trimmingCharacters(in:.whitespacesAndNewlines).first=="{",
           let spec=VisualSpec.parse(source) {return [.graphic(spec,nil)]}
        var visualCount=0
        var blocks = [ReplyBlock]()
        let lines = source.split(omittingEmptySubsequences:false, whereSeparator: \.isNewline)
        var paragraph = [Substring]()
        func flush() {
            if !paragraph.isEmpty {
                blocks.append(.paragraph(paragraph.joined(separator:"\n")))
                paragraph.removeAll(keepingCapacity:true)
            }
        }

        var index = 0
        while index < lines.count {
            // Avoid a view for every line of very long or repetitive output.
            if blocks.count >= 180 {
                flush()
                blocks.append(.paragraph(lines[index...].joined(separator:"\n")))
                break
            }
            let raw = lines[index]
            index += 1
            let line = raw.drop(while: \.isWhitespace)
            guard !line.isEmpty else {flush(); continue}

            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                flush()
                let marker = line.prefix(while: { $0 == line.first })
                let info = line.dropFirst(marker.count).drop(while: \.isWhitespace).prefix(while: { !$0.isWhitespace })
                let language = String(info.prefix(24).filter { $0.isLetter || $0.isNumber || "+#.-_".contains($0) })
                let start = index
                while index < lines.count {
                    let candidate = lines[index].drop(while: \.isWhitespace)
                    if candidate.hasPrefix(marker), candidate.drop(while: { $0 == marker.first }).allSatisfy(\.isWhitespace) {break}
                    index += 1
                }
                let code=lines[start..<index].joined(separator:"\n")
                let lang=language.lowercased()
                let visual=["yorunge","yörünge"].contains(lang)
                let closed=index<lines.count
                if !closed && streaming && (visual || (requested && lang == "json")) {
                    blocks.append(.preparing)
                } else if closed && visualCount<6 && (visual || (requested && ["","json"].contains(lang))),
                          let spec=VisualSpec.parse(code) {
                    blocks.append(.graphic(spec,nil));visualCount+=1
                } else if closed && visualCount<6 && lang=="mermaid" && code.utf8.count<=12_288,
                          let spec=VisualConversions.mermaid(code) {
                    blocks.append(.graphic(spec,code));visualCount+=1
                } else if visual && visualCount<6 {
                    blocks.append(.invalid(code))
                } else {
                    blocks.append(.code(language,code))
                }
                if index < lines.count {index += 1}
            } else if line.first == "#", (1...6).contains(line.prefix(while: { $0 == "#" }).count),
                      let space = line.firstIndex(where: \.isWhitespace), line[..<space].allSatisfy({ $0 == "#" }) {
                flush()
                blocks.append(.heading(line[..<space].count, String(line[space...].drop(while: \.isWhitespace))))
            } else if line.first == ">" {
                flush()
                var group = [line.dropFirst().drop(while: \.isWhitespace)]
                while index < lines.count {
                    let next = lines[index].drop(while: \.isWhitespace)
                    guard next.first == ">" else {break}
                    group.append(next.dropFirst().drop(while: \.isWhitespace))
                    index += 1
                }
                blocks.append(.quote(group.joined(separator:"\n")))
            } else if ["---","***","___"].contains(line) {
                flush()
                blocks.append(.divider)
            } else if let (marker, text) = listItem(line) {
                flush()
                let indent = min(raw.distance(from:raw.startIndex, to:line.startIndex), 8)
                blocks.append(.item(indent, marker, text))
            } else if index < lines.count, line.contains("|"), lines[index].contains("|"),
                      let header = cells(line), let dividers = cells(lines[index]), dividers.count == header.count,
                      dividers.allSatisfy({ cell in
                          let rule = cell.trimmingCharacters(in:CharacterSet(charactersIn:":"))
                          return rule.count >= 3 && rule.allSatisfy({ $0 == "-" })
                      }) {
                flush()
                index += 1
                var rows = [header]
                while index < lines.count, rows.count < 50, let row = cells(lines[index]), row.count == header.count {
                    rows.append(row)
                    index += 1
                }
                if requested && visualCount<6 && rows.count<50 && (!streaming || index<lines.count),
                   let spec=VisualConversions.table(rows) {
                    blocks.append(.graphic(spec,nil));visualCount+=1
                } else {blocks.append(.table(rows))}
            } else {
                paragraph.append(raw)
            }
        }
        flush()
        return blocks
    }

    private static func cells(_ line: Substring) -> [String]? {
        guard line.contains("|"), !line.contains("\\|") else {return nil}
        var fields = line.split(separator:"|", omittingEmptySubsequences:false).map { $0.trimmingCharacters(in:.whitespaces) }
        if fields.first == "" {fields.removeFirst()}
        if fields.last == "" {fields.removeLast()}
        return (2...10).contains(fields.count) ? fields : nil
    }

    private static func listItem(_ line: Substring) -> (String,String)? {
        let marker = line.prefix(10).prefix(while: { !$0.isWhitespace })
        guard line.dropFirst(marker.count).first?.isWhitespace == true else {return nil}
        var rest = line.dropFirst(marker.count).drop(while: \.isWhitespace)
        if ["-","*","+"].contains(marker) {
            if rest.hasPrefix("[ ] ") || rest.hasPrefix("[x] ") || rest.hasPrefix("[X] ") {
                let task = String(rest.prefix(3)).lowercased()
                rest = rest.dropFirst(4)
                return (task,String(rest))
            }
            return ("•",String(rest))
        }
        guard marker.count > 1, marker.last == "." || marker.last == ")",
              marker.dropLast().allSatisfy(\.isNumber) else {return nil}
        return (String(marker), String(rest))
    }

    static func inline(_ source: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(allowsExtendedAttributes:false,
            interpretedSyntax:.inlineOnlyPreservingWhitespace, failurePolicy:.returnPartiallyParsedIfPossible)
        guard source.utf8.count <= 32_768,
              var rich = try? AttributedString(markdown:source, options:options) else {return AttributedString(source)}
        // Keep labels and alt text inert. Model output must not load images or open URLs.
        rich.link = nil
        rich.imageURL = nil
        for (intent,range) in rich.runs[\.inlinePresentationIntent] where intent?.contains(.code) == true {
            rich[range].font = Font.system(size:13.5, weight:.medium, design:.monospaced)
            rich[range].foregroundColor = Color.sea
        }
        return rich
    }
}

struct MessageText: View, Equatable {
    private let message: String
    private let streaming: Bool

    private let requested:Bool
    init(body: String, streaming: Bool, requested:Bool=false) {
        self.requested=requested
        message = body
        self.streaming = streaming
    }

    var body: some View {
        let blocks = ReplyBlock.parse(message,streaming:streaming,requested:requested)
        VStack(alignment:.leading, spacing:9) {
            ForEach(blocks.indices, id:\.self) { index in
                ReplyPiece(block:blocks[index], live:streaming && index == blocks.count-1)
                    .equatable()
            }
        }
        .font(.system(size:15))
        .foregroundStyle(Color.bright)
        .lineSpacing(4)
        .textSelection(.enabled)
        .frame(maxWidth:.infinity, alignment:.leading)
    }
}

private struct ReplyPiece: View, Equatable {
    let block: ReplyBlock
    let live: Bool

    // Avoid expensive, unstable partial inline parsing as each new token arrives.
    private func prose(_ source: String) -> some View {
        Text(live ? AttributedString(source) : ReplyBlock.inline(source))
            .fixedSize(horizontal:false, vertical:true)
    }

    @ViewBuilder var body: some View {
        switch block {
        case .paragraph(let text):
            prose(text)
        case .heading(let level, let text):
            prose(text).font(.system(size:level == 1 ? 21 : level == 2 ? 18 : 16, weight:.semibold))
                .padding(.top,4)
        case .quote(let text):
            prose(text).foregroundStyle(Color.dim)
                .padding(.vertical,3).padding(.leading,14)
                .overlay(alignment:.leading) { Capsule().fill(Color.peach.opacity(0.7)).frame(width:3) }
        case .item(let indent, let marker, let text):
            HStack(alignment:.firstTextBaseline, spacing:8) {
                Group {
                    if marker == "[ ]" || marker == "[x]" {
                        Image(systemName:marker == "[x]" ? "checkmark.circle.fill" : "circle")
                            .accessibilityLabel(marker == "[x]" ? "Tamamlandı" : "Bekliyor")
                    } else {
                        Text(verbatim:marker).monospacedDigit()
                    }
                }.font(.system(size:14, weight:.semibold)).foregroundStyle(Color.sea).frame(minWidth:15)
                prose(text)
            }.padding(.leading,CGFloat(indent)*8)
        case .code(let language, let code):
            ReplyCode(language:language, source:code)
        case .graphic(let spec,let code):
            VisualCard(spec:spec).id(spec.title + String(describing:spec.kind))
            if let code {
                DisclosureGroup("Mermaid kodunu göster") {ReplyCode(language:"mermaid",source:code)}
                    .font(.system(size:12)).foregroundStyle(Color.dim)
            }
        case .preparing:
            HStack(spacing:10) {
                ProgressView().controlSize(.small)
                Text("Görsel hazırlanıyor…").font(.system(size:13)).foregroundStyle(Color.sea)
            }.padding(.vertical,12)
        case .invalid(let code):
            Label("Görsel verisi eksik veya biçimi geçersiz. Orijinal yanıtı aşağıda inceleyebilirsin.",systemImage:"exclamationmark.triangle")
                .foregroundStyle(Color.peach).font(.system(size:13))
            ReplyCode(language:"yorunge",source:code)
        case .table(let rows):
            if !live,let converted=VisualConversions.table(rows) {TablePreview(spec:converted)}
            HorizontalOverflow {
                Grid(alignment:.topLeading, horizontalSpacing:0, verticalSpacing:0) {
                    ForEach(rows.indices, id:\.self) { row in
                        GridRow {
                            ForEach(rows[row].indices, id:\.self) { column in
                                prose(rows[row][column]).font(.system(size:14, weight:row == 0 ? .semibold : .regular))
                                    .frame(maxWidth:260,alignment:.leading).padding(.horizontal,12).padding(.vertical,8)
                            }
                        }
                        if row != rows.count-1 {
                            Rectangle().fill(Color.rule).frame(height:1).gridCellUnsizedAxes(.horizontal)
                        }
                    }
                }
            }
            .background(Color.surface, in:RoundedRectangle(cornerRadius:10))
            .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(Color.rule))
        case .divider:
            Rectangle().fill(Color.rule).frame(height:1).padding(.vertical,4)
        }
    }
}

// Let the chat handle normal scrolling. Add a nested scroll view only when
// a wide table or line of code actually needs it.
private struct HorizontalOverflow<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ViewThatFits(in:.horizontal) {
            content.fixedSize()
            ScrollView(.horizontal) { content.fixedSize() }
        }
    }
}

private struct PreviewSnippetKey:EnvironmentKey {
    static let defaultValue:((String,String)->Void)? = nil
}
extension EnvironmentValues {
    var previewSnippet:((String,String)->Void)? {
        get {self[PreviewSnippetKey.self]}
        set {self[PreviewSnippetKey.self]=newValue}
    }
}
private struct ReplyCode: View {
    @Environment(\.previewSnippet) private var previewSnippet
    let language: String
    let source: String
    @State private var copied = false

    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:7) {
                Image(systemName:"chevron.left.forwardslash.chevron.right").foregroundStyle(Color.sea)
                Text(verbatim:language.isEmpty ? "Kod" : language).lineLimit(1)
                Spacer(minLength:8)
                if let previewSnippet,["html","htm","python","python3","py"].contains(language.lowercased()),
                   !source.isEmpty && source.utf8.count<=262144 {
                    Button {previewSnippet(language,source)} label:{
                        Label("Önizle",systemImage:"play.fill").foregroundStyle(Color.sea)
                    }.buttonStyle(.plain).help("Bu kodu sağda aç")
                }
                Button {
                    NSPasteboard.general.clearContents()
                    copied = NSPasteboard.general.setString(source, forType:.string)
                } label: {
                    Label(copied ? "Kopyalandı" : "Kopyala",systemImage:copied ? "checkmark" : "doc.on.doc")
                        .foregroundStyle(copied ? Color.sea : Color.dim)
                }
                .buttonStyle(.plain).help("Kodu kopyala").disabled(source.isEmpty)
                .task(id:copied) {
                    guard copied else {return}
                    do {try await Task.sleep(for:.seconds(1.5)); copied = false} catch {}
                }
            }
            .textSelection(.disabled)
            .font(.system(size:12,weight:.medium))
            .foregroundStyle(Color.dim)
            .padding(.horizontal,14).frame(height:36).background(Color.surface)
            Rectangle().fill(Color.rule).frame(height:1)
            HorizontalOverflow {
                Text(verbatim:source)
                    .font(.system(size:13.5,design:.monospaced)).lineSpacing(3)
                    .padding(14)
            }.frame(maxWidth:.infinity, alignment:.leading).background(Color.ink)
        }
        .clipShape(RoundedRectangle(cornerRadius:12))
        .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(Color.rule))
    }
}
