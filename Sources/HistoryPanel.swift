import SwiftUI

private enum HistoryFilter:String,CaseIterable {
    case all="Tümü", pinned="Sabitlenenler", drafts="Taslaklar", archive="Arşiv"
    func includes(_ chat:ThreadData) -> Bool {
        switch self {
        case .all:return true
        case .pinned:return chat.pinned
        case .drafts:return !chat.draft.isEmpty
        case .archive:return chat.archived == true
        }
    }
}

private struct HistoryEntry:Identifiable {
    let thread:ThreadData
    let project:String?
    let hit:HistoryHit?
    var id:UUID {thread.id}
    var snippet:String {
        if let hit {return hit.snippet}
        let message=thread.draft.isEmpty ? thread.messages.last?.body ?? "" : thread.draft
        return message.prefix(160).split(whereSeparator:\.isWhitespace).joined(separator:" ")
    }
}
private struct HistoryResultRow:View {
    let entry:HistoryEntry
    let selected:Bool
    let query:String
    let open:()->Void
    let archive:()->Void
    // Match against the original grapheme boundaries, including Turkish dotted and dotless i.
    private func highlighted(_ value:String) -> Text {
        guard !query.isEmpty else {return Text(verbatim:value)}
        let string=value.replacingOccurrences(of:"ı",with:"i",options:.literal) as NSString
        var output=AttributedString(value)
        let options:String.CompareOptions=[.caseInsensitive,.diacriticInsensitive,.widthInsensitive]
        for word in query.split(whereSeparator:\.isWhitespace).prefix(24) {
            let term=String(word).replacingOccurrences(of:"ı",with:"i",options:.literal)
            let match=string.range(of:term,options:options)
            guard match.location != NSNotFound, let range=Range(match,in:value),
                  let span=Range(range,in:output) else {continue}
            output[span].foregroundColor=Color.sea
            output[span].inlinePresentationIntent = .stronglyEmphasized
        }
        return Text(output)
    }
    @State private var hovered=false
    private var chat:ThreadData {entry.thread}
    private var date:String {
        if Calendar.current.isDateInToday(chat.modified) {return chat.modified.formatted(.dateTime.hour().minute())}
        return chat.modified.formatted(.dateTime.day().month(.abbreviated).year().locale(Locale(identifier:"tr_TR")))
    }
    private var icon:String {
        if chat.archived == true {return "archivebox"}
        if chat.pinned {return "pin.fill"}
        return chat.draft.isEmpty ? "bubble.left":"square.and.pencil"
    }
    var body:some View {
        HStack(spacing:2) {
            Button(action:open) {
                HStack(alignment:.top,spacing:12) {
                    Image(systemName:icon).font(.system(size:15)).frame(width:31,height:31)
                        .foregroundStyle(selected ? Color.sea:Color.faint).surface(.white.opacity(0.035),9)
                    VStack(alignment:.leading,spacing:5) {
                        HStack(spacing:8) {
                            highlighted(chat.title).font(.system(size:14,weight:.semibold)).lineLimit(1)
                            Spacer(minLength:4)
                            Text(date).monospacedDigit().foregroundStyle(Color.faint).fixedSize()
                        }
                        if !entry.snippet.isEmpty {
                            highlighted(entry.snippet).lineLimit(1).font(.system(size:13)).foregroundStyle(Color.faint)
                        }
                        HStack(spacing:11) {
                            Label(entry.project ?? "Projesiz",systemImage:"folder").lineLimit(1)
                                .foregroundStyle(entry.project == nil ? Color.faint:Color.lilac)
                            if !chat.draft.isEmpty {Text("Taslak").foregroundStyle(Color.peach)}
                            if chat.archived == true {Text("Arşiv").foregroundStyle(Color.faint)}
                            if entry.hit?.postID != nil {
                                Spacer()
                                Label("Mesaja git",systemImage:"arrow.turn.down.right").foregroundStyle(Color.sea)
                            }
                        }.font(.system(size:11.5,weight:.medium))
                    }
                }.padding(.leading,13).padding(.vertical,11).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected:[])
            Button(action:archive) {
                Image(systemName:chat.archived == true ? "arrow.uturn.backward":"archivebox")
                    .font(.system(size:13,weight:.medium)).frame(width:30,height:30)
                    .foregroundStyle(chat.archived == true ? Color.sea:Color.faint)
            }.buttonStyle(Action()).padding(.leading,6)
                .help(chat.archived == true ? "Arşivden çıkar":"Arşivle")
                .accessibilityLabel(chat.archived == true ? "Arşivden çıkar":"Arşivle")
        }.padding(.trailing,8)
            .surface(selected ? .sea.opacity(0.075):.white.opacity(hovered ? 0.035:0),12,edge:selected ? .sea.opacity(0.16):.clear)
            .onHover {hovered=$0}
    }
}

private struct HistoryCriteria:Equatable {
    let query:String
    let scope:ProjectScope
    let filter:HistoryFilter
}

struct HistoryPanel:View {
    @EnvironmentObject var s:Studio
    @Environment(\.dismiss) private var dismiss
    @State private var scope:ProjectScope
    @State private var filter:HistoryFilter
    @State private var query=""
    @State private var entries=[HistoryEntry]()
    @State private var selected=0
    @State private var busy=true
    @FocusState private var focused:Bool

    init(scope:ProjectScope,archived:Bool) {
        _scope=State(initialValue:scope)
        _filter=State(initialValue:archived ? .archive:.all)
    }
    private var criteria:HistoryCriteria {
        HistoryCriteria(query:query.trimmingCharacters(in:.whitespacesAndNewlines),scope:scope,filter:filter)
    }
    private func refresh() async {
        let spec=criteria
        busy=true
        selected=0
        let projects=Dictionary(uniqueKeysWithValues:s.projects.map{($0.id,$0.name)})
        let all=[s.thread]+s.saved
        if !spec.query.isEmpty {
            do {try await Task.sleep(for:.milliseconds(120))} catch {return}
        }
        let job=Task.detached(priority:.userInitiated) { () -> [HistoryEntry] in
            let chats=all.filter {$0.hasContent && spec.scope.includes($0) && spec.filter.includes($0)}
            func entry(_ chat:ThreadData, _ hit:HistoryHit?) -> HistoryEntry {
                HistoryEntry(thread:chat,project:chat.projectID.flatMap {projects[$0]},hit:hit)
            }
            if spec.query.isEmpty {
                return chats.sorted{$0.modified>$1.modified}.map{entry($0,nil)}
            }
            let lookup=Dictionary(uniqueKeysWithValues:chats.map{($0.id,$0)})
            return HistorySearch.find(spec.query,in:chats,projects:projects,limit:chats.count)
                .compactMap {hit in lookup[hit.id].map{entry($0,hit)}}
        }
        let results=await withTaskCancellationHandler(operation:{await job.value},onCancel:{job.cancel()})
        guard !Task.isCancelled, criteria==spec else {return}
        entries=results
        busy=false
    }
    private func open(_ index:Int) {
        guard !busy,!s.active, entries.indices.contains(index) else {return}
        let entry=entries[index]
        guard let chat=([s.thread]+s.saved).first(where:{$0.id==entry.id}) else {return}
        dismiss()
        s.select(chat)
        s.revealProject(chat.projectID)
        s.destinationPost=entry.hit?.postID
        if entry.hit?.postID == nil {DispatchQueue.main.async {s.composerFocus=UUID()}}
    }
    private func step(_ delta:Int) {
        guard !busy, !entries.isEmpty else {return}
        selected=max(0,min(selected+delta,entries.count-1))
    }
    private var field:some View {
        HStack(spacing:13) {
            Image(systemName:"magnifyingglass").font(.system(size:20,weight:.medium)).foregroundStyle(Color.sea)
            TextField("Başlık, mesaj veya proje ara…",text:$query).focused($focused).textFieldStyle(.plain)
                .font(.system(size:18,weight:.medium)).onSubmit {open(selected)}
                .onKeyPress(.upArrow) {step(-1);return .handled}
                .onKeyPress(.downArrow) {step(1);return .handled}
            if !query.isEmpty {
                Button {query="";focused=true} label:{Image(systemName:"xmark.circle.fill").frame(width:23,height:25)}
                    .buttonStyle(Action()).accessibilityLabel("Aramayı temizle").foregroundStyle(Color.faint)
            }
            Button {dismiss()} label:{
                Text("Esc").font(.system(size:11.5,weight:.medium)).foregroundStyle(Color.faint)
                    .padding(.horizontal,8).frame(height:23).surface(.field,6,edge:.rule)
            }.buttonStyle(Action()).keyboardShortcut(.cancelAction).accessibilityLabel("Kapat")
        }.padding(.horizontal,23).frame(height:64)
    }
    private var controls:some View {
        HStack(spacing:9) {
            Picker("Proje",selection:$scope) {
                Text("Tüm sohbetler").tag(ProjectScope.all)
                Text("Projesiz").tag(ProjectScope.ungrouped)
                if !s.projects.isEmpty {Divider()}
                ForEach(s.orderedProjects) {project in Text(verbatim:project.name).tag(ProjectScope.project(project.id))}
            }.labelsHidden().pickerStyle(.menu).frame(width:183).accessibilityLabel("Proje filtresi")
            Spacer()
            HStack(spacing:3) {
                ForEach(HistoryFilter.allCases,id:\.self) {option in
                    let on=filter==option
                    Button {filter=option;focused=true} label:{
                        Text(option.rawValue).font(.system(size:12.5,weight:.medium)).fixedSize()
                            .foregroundStyle(on ? Color.sea:Color.faint).padding(.horizontal,10).frame(height:28)
                            .surface(on ? .sea.opacity(0.1):.clear,8)
                    }.buttonStyle(Action()).accessibilityAddTraits(on ? .isSelected:[])
                }
            }.padding(3).surface(.surface,10,edge:.rule)
        }.padding(.horizontal,21).padding(.bottom,15)
    }
    private var empty:some View {
        VStack(spacing:10) {
            Image(systemName:filter == .archive ? "archivebox":"text.magnifyingglass").font(.system(size:30)).foregroundStyle(Color.faint)
            Text(criteria.query.isEmpty ? "Burada henüz sohbet yok":"Eşleşen sohbet bulunamadı").font(.system(size:16,weight:.medium))
            if scope != .all || filter != .all {
                Button {scope = .all;filter = .all;focused=true} label:{
                    Text("Tüm sohbetlerde ara").padding(.horizontal,13).frame(height:30).foregroundStyle(Color.sea).surface(.sea.opacity(0.08),9)
                }.buttonStyle(Action())
            } else {Text("Başlık, klasör veya mesajdan birkaç sözcük deneyebilirsin.").foregroundStyle(Color.faint)}
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    private var results:some View {
        ScrollViewReader {proxy in
            ScrollView {
                LazyVStack(alignment:.leading,spacing:3) {
                    ForEach(Array(entries.enumerated()),id:\.element.id) {offset,item in
                        HistoryResultRow(entry:item,selected:offset==selected,query:criteria.query,open:{open(offset)}) {
                            guard !busy, entries.indices.contains(offset), entries[offset].id==item.id else {return}
                            let archived=item.thread.archived != true
                            s.setArchived(item.id,archived)
                            if filter == .archive {
                                entries.remove(at:offset)
                                selected=max(0,min(selected,entries.count-1))
                            } else {
                                var updated=item.thread
                                updated.archived=archived
                                entries[offset]=HistoryEntry(thread:updated,project:item.project,hit:item.hit)
                            }
                            focused=true
                        }.id(offset)
                    }
                }.padding(.vertical,9).padding(.horizontal,12)
            }.onChange(of:selected) {_,n in proxy.scrollTo(n)}
                .onChange(of:busy) {_,flag in if !flag {proxy.scrollTo(0,anchor:.top)}}
        }
    }
    private var footer:some View {
        HStack(spacing:13) {
            Text(busy ? "Aranıyor…":"\(entries.count) sohbet").monospacedDigit()
            Text("↑ ↓  Seç     ↩  Aç")
            Spacer()
            Button {
                let current=scope, text=query
                dismiss()
                DispatchQueue.main.async {s.openSemantic(current,query:text)}
            } label:{
                Label("Anlam araması",systemImage:"brain.head.profile").fontWeight(.medium)
                    .foregroundStyle(Color.lilac).padding(.horizontal,9).frame(height:28)
            }.buttonStyle(Action()).help("Seçili proje kapsamında BGE-M3 ile ara. Sekme filtreleri uygulanmaz.")
        }.foregroundStyle(Color.faint).padding(.horizontal,21).frame(height:48).background(Color.rail)
    }
    var body:some View {
        VStack(spacing:0) {
            field
            controls
            Rectangle().fill(Color.rule).frame(height:1)
            if busy {ProgressView().controlSize(.small).frame(maxWidth:.infinity,maxHeight:.infinity)}
            else if entries.isEmpty {empty}
            else {results}
            Rectangle().fill(Color.rule).frame(height:1)
            footer
        }.frame(width:692,height:554).font(.system(size:12)).foregroundStyle(Color.bright).background(Color.ink)
            .onAppear{focused=true}.task(id:criteria){await refresh()}
    }
}
