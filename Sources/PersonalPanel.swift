import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct PersonalLink:View {
    @Environment(\.openWindow) private var openWindow
    var body:some View {
        Button {openWindow(id:"personal-archive")} label:{
            HStack(spacing:9) {
                Image(systemName:"lock.shield").foregroundStyle(Color.lilac).frame(width:17)
                Text("Kişisel Hafıza Merkezi").font(.system(size:13,weight:.medium)).lineLimit(1).minimumScaleFactor(0.9)
                Spacer(minLength:0)
                Text("⇧ ⌘ H").font(.system(size:11)).foregroundStyle(Color.faint)
            }.padding(.horizontal,10).frame(height:34).surface(.lilac.opacity(0.055),9,edge:.lilac.opacity(0.12))
        }.buttonStyle(Action()).help("Şifreli kişisel arşivinde ara  ⇧⌘H")
    }
}

// The entire reading session belongs to this window. No shared chat model or persisted view state.
@MainActor private final class PersonalReader:ObservableObject {
    private let archive = PersonalArchive()
    private var operation:Task<Void,Never>?
    private var searching:Task<Void,Never>?
    private var reading:Task<Void,Never>?
    private var closing:Task<Void,Never>?
    private var generation=UUID()
    private weak var picker:NSOpenPanel?
    let pageSize=30
    @Published private(set) var summary:ArchiveSummary?
    @Published private(set) var unlocked=false
    @Published private(set) var progress=""
    @Published private(set) var query=""
    @Published private(set) var archivedOnly=false
    @Published private(set) var offset=0
    @Published private(set) var hits=[ArchiveHit]()
    @Published private(set) var more=false
    @Published private(set) var selected:ArchiveHit?
    @Published private(set) var messages=[ArchiveMessage]()
    @Published private(set) var loadingHits=false
    @Published private(set) var loadingChat=false
    @Published var replacement:URL?
    @Published var failure:String?
    @Published var focus=UUID()

    private func report(_ error:Error) {
        failure=(error as? PersonalArchiveError)?.localizedDescription ?? "İşlem tamamlanamadı. Lütfen yeniden dene."
    }
    private func clearSelection() {
        reading?.cancel()
        reading=nil
        selected=nil
        messages=[]
        loadingChat=false
    }
    private func reset() {
        searching?.cancel()
        searching=nil
        clearSelection()
        query=""
        archivedOnly=false
        hits=[]
        more=false
        loadingHits=false
        offset=0
        replacement=nil
        failure=nil
    }
    func lock() {
        generation=UUID()
        operation?.cancel()
        operation=nil
        picker?.cancel(nil)
        reset()
        progress=""
        summary=nil
        unlocked=false
        closing=Task { [archive] in await archive.lock() }
    }
    func unlock(chooseZIP:Bool=false) {
        guard !unlocked,progress.isEmpty else {return}
        progress="Hafıza açılıyor…"
        let token=generation
        operation=Task {
            await closing?.value
            guard !Task.isCancelled,token==generation else {return}
            do {
                let info=try await archive.unlock()
                guard !Task.isCancelled,token==generation else {return}
                summary=info
                unlocked=true
                progress=""
                if info != nil {refresh()}
                if chooseZIP {choose()}
            } catch {
                guard !Task.isCancelled,token==generation else {return}
                progress=""
                report(error)
            }
        }
    }
    func choose() {
        guard unlocked,progress.isEmpty,picker==nil else {return}
        let panel=NSOpenPanel()
        panel.allowedContentTypes=[.zip]
        panel.canChooseDirectories=false
        panel.allowsMultipleSelection=false
        panel.canCreateDirectories=false
        panel.resolvesAliases=false
        panel.prompt="Seç"
        panel.message="Bu Mac’teki sohbet dışa aktarımını seç."
        picker=panel
        let token=generation
        guard panel.runModal() == .OK,let url=panel.url,token==generation,unlocked else {return}
        if summary != nil {replacement=url}
        else {load(url)}
    }
    func load(_ url:URL) {
        guard unlocked,progress.isEmpty else {return}
        reset()
        progress="ZIP okunuyor ve arşiv şifreleniyor…"
        let token=generation
        operation=Task {
            guard token==generation,!Task.isCancelled else {return}
            do {
                let info=try await archive.replace(from:url)
                guard !Task.isCancelled,token==generation else {return}
                summary=info
                progress=""
                refresh()
            } catch {
                guard !Task.isCancelled,token==generation else {return}
                progress=""
                report(error)
                if summary != nil {refresh()}
            }
        }
    }
    func update(_ value:String) {
        guard unlocked,summary != nil,progress.isEmpty,value != query else {return}
        query=value
        refresh(debounce:true)
    }
    func filter(_ value:Bool) {
        guard value != archivedOnly else {return}
        archivedOnly=value
        refresh()
    }
    func refresh(start:Int=0,debounce:Bool=false) {
        guard summary != nil,progress.isEmpty else {return}
        searching?.cancel()
        clearSelection()
        hits=[]
        more=false
        loadingHits=true
        offset=start
        let token=generation,term=query.trimmingCharacters(in:.whitespacesAndNewlines),filter=archivedOnly
        searching=Task {
            do {
                if debounce {try await Task.sleep(for:.milliseconds(170))}
                try Task.checkCancellation()
                let result=try await archive.search(term,archivedOnly:filter,limit:pageSize+1,offset:start)
                guard !Task.isCancelled,token==generation else {return}
                more=result.count>pageSize
                hits=Array(result.prefix(pageSize))
                loadingHits=false
                if let first=hits.first {open(first)}
            } catch {
                guard !Task.isCancelled,token==generation else {return}
                loadingHits=false
                report(error)
            }
        }
    }
    func open(_ hit:ArchiveHit) {
        guard unlocked,progress.isEmpty,hits.contains(where:{$0.id==hit.id}) else {return}
        clearSelection()
        selected=hit
        loadingChat=true
        let token=generation
        reading=Task {
            do {
                try Task.checkCancellation()
                let result=try await archive.messages(chat:hit.id)
                guard !Task.isCancelled,token==generation,selected?.id==hit.id else {return}
                messages=result
                loadingChat=false
            } catch {
                guard !Task.isCancelled,token==generation else {return}
                clearSelection()
                report(error)
            }
        }
    }
}

// Use a window-specific editor. A search field with a shared recents list would retain queries.
private struct PersonalSearch:NSViewRepresentable {
    var value:String
    var focus:UUID
    var change:(String)->Void
    final class Coordinator:NSObject,NSTextFieldDelegate {
        var focus:UUID?
        var change:(String)->Void
        init(_ change:@escaping (String)->Void) {self.change=change}
        func controlTextDidChange(_ note:Notification) {
            if let field=note.object as? NSTextField {change(field.stringValue)}
        }
        func controlTextDidBeginEditing(_ note:Notification) {
            guard let field=note.object as? NSTextField,let editor=field.currentEditor() as? NSTextView else {return}
            editor.allowsUndo=false
            editor.isAutomaticTextCompletionEnabled=false
            editor.isAutomaticTextReplacementEnabled=false
            editor.isAutomaticSpellingCorrectionEnabled=false
            editor.isAutomaticQuoteSubstitutionEnabled=false
            editor.isAutomaticDashSubstitutionEnabled=false
            editor.isContinuousSpellCheckingEnabled=false
            editor.isGrammarCheckingEnabled=false
            editor.isAutomaticLinkDetectionEnabled=false
            editor.isAutomaticDataDetectionEnabled=false
            if #available(macOS 15,*) {editor.writingToolsBehavior = .none}
        }
    }
    func makeCoordinator()->Coordinator {Coordinator(change)}
    func makeNSView(context:Context)->NSTextField {
        let field=NSTextField()
        field.isBordered=false
        field.drawsBackground=false
        field.cell?.usesSingleLineMode=true
        field.cell?.isScrollable=true
        field.cell?.allowsUndo=false
        field.focusRingType = .none
        field.font = .systemFont(ofSize:13)
        field.placeholderString="Başlık veya mesaj ara"
        field.setAccessibilityLabel("Kişisel hafızada ara")
        field.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        field.isAutomaticTextCompletionEnabled=false
        if #available(macOS 15.2,*) {field.allowsWritingTools=false}
        field.delegate=context.coordinator
        return field
    }
    func updateNSView(_ field:NSTextField,context:Context) {
        if field.stringValue != value {field.stringValue=value}
        if focus != context.coordinator.focus {
            context.coordinator.focus=focus
            DispatchQueue.main.async { [weak field] in
                if let field,let window=field.window,window.isKeyWindow {window.makeFirstResponder(field)}
            }
        }
    }
    static func dismantleNSView(_ field:NSTextField,coordinator:Coordinator) {
        field.delegate=nil
        field.currentEditor()?.string=""
        field.abortEditing()
        field.stringValue=""
    }
}

private struct PersonalWindow:NSViewRepresentable {
    let lock:()->Void
    final class Host:NSView {
        var lock:(()->Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard let window else {return}
            window.isRestorable=false
            window.tabbingMode = .disallowed
            NotificationCenter.default.addObserver(self,selector:#selector(closing),name:NSWindow.willCloseNotification,object:window)
        }
        @objc private func closing(_ notification:Notification) {lock?()}
    }
    func makeNSView(context:Context)->Host {
        let host=Host()
        host.lock=lock
        return host
    }
    func updateNSView(_ view:Host,context:Context) {}
}

private func personalDate(_ seconds:Double,full:Bool=false)->String {
    guard seconds.isFinite,seconds>0 else {return ""}
    let date=Date(timeIntervalSince1970:seconds)
    let day=date.formatted(.dateTime.day().month(.abbreviated).year().locale(Locale(identifier:"tr_TR")))
    if full {return day+" · "+date.formatted(.dateTime.hour().minute().locale(Locale(identifier:"tr_TR")))}
    return day
}

// Preserve the original graphemes and render every fragment as literal text.
private func personalMatch(_ value:String,_ query:String)->Range<String.Index>? {
    guard !query.isEmpty else {return nil}
    let source=value.replacingOccurrences(of:"ı",with:"i",options:.literal) as NSString
    var match:NSRange?
    for token in query.split(whereSeparator:\.isWhitespace).prefix(12) {
        let word=String(token).replacingOccurrences(of:"ı",with:"i",options:.literal)
        let range=source.range(of:word,options:[.caseInsensitive,.diacriticInsensitive,.widthInsensitive])
        if range.location != NSNotFound,range.location < (match?.location ?? Int.max) {match=range}
    }
    return match.flatMap{Range($0,in:value)}
}

private func personalHighlight(_ value:String,_ query:String)->Text {
    guard let match=personalMatch(value,query) else {return Text(verbatim:value)}
    return Text(verbatim:String(value[..<match.lowerBound])) +
        Text(verbatim:String(value[match])).foregroundColor(.sea).bold() +
        Text(verbatim:String(value[match.upperBound...]))
}

private struct PersonalRow:View {
    let hit:ArchiveHit
    let query:String
    let selected:Bool
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            HStack(spacing:6) {
                if hit.archived {Image(systemName:"archivebox").foregroundStyle(Color.lilac)}
                personalHighlight(hit.title,query).font(.system(size:13,weight:.semibold)).lineLimit(1)
                Spacer(minLength:0)
                if selected {Image(systemName:"chevron.right").foregroundStyle(Color.sea)}
            }
            if !hit.snippet.isEmpty {
                personalHighlight(hit.snippet,query).font(.system(size:12)).lineSpacing(2)
                    .foregroundStyle(Color.faint).lineLimit(2).multilineTextAlignment(.leading)
            }
            HStack(spacing:7) {
                Text(verbatim:personalDate(hit.timestamp))
                Spacer()
                if hit.messageID != nil,!query.isEmpty {Image(systemName:"text.magnifyingglass").foregroundStyle(Color.sea)}
                Text("\(hit.count) mesaj")
            }.font(.system(size:11)).foregroundStyle(Color.faint)
        }.padding(12).frame(maxWidth:.infinity,alignment:.leading)
            .surface(selected ? .sea.opacity(0.08):.clear,11,edge:selected ? .sea.opacity(0.22):.clear)
    }
}

private struct PersonalPassage:View {
    let message:ArchiveMessage
    let query:String
    let target:Bool
    @State private var page:Int?
    var body:some View {
        let text=message.text
        let length=3800
        let pages=max(1,(text.count+length-1)/length)
        let match=target && pages>1 ? personalMatch(text,query):nil
        let initial=match.map{text.distance(from:text.startIndex,to:$0.lowerBound)/length} ?? 0
        let index=min(page ?? initial,pages-1)
        let part=pages==1 ? text:String(text.dropFirst(index*length).prefix(length))
        let tint:Color=message.user ? .lilac:.sea
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:7) {
                Image(systemName:message.user ? "person.fill":"sparkle")
                Text(message.user ? "Sen":"Asistan").fontWeight(.semibold)
                if message.speech {Image(systemName:"waveform").help("Ses dökümü")}
                Spacer()
                Text(verbatim:personalDate(message.timestamp,full:true)).foregroundStyle(Color.faint).monospacedDigit()
            }.font(.system(size:12)).foregroundStyle(tint)
            personalHighlight(part,query).lineSpacing(5).font(.system(size:14.5))
                .fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading)
            if pages>1 {
                HStack(spacing:9) {
                    Button {page=index-1} label:{Image(systemName:"chevron.left").frame(width:24,height:24)}
                        .disabled(index==0).accessibilityLabel("Önceki bölüm")
                    Text("Bölüm \(index+1) / \(pages)").monospacedDigit()
                    Button {page=index+1} label:{Image(systemName:"chevron.right").frame(width:24,height:24)}
                        .disabled(index+1==pages).accessibilityLabel("Sonraki bölüm")
                    if match != nil,index != initial {
                        Button("Eşleşmeye dön"){page=initial}.foregroundStyle(Color.sea)
                    }
                }.buttonStyle(.plain).font(.system(size:12)).foregroundStyle(Color.faint)
            }
        }.padding(16).surface(target ? .sea.opacity(0.055):.white.opacity(0.025),13,
                               edge:target ? .sea.opacity(0.32):.rule)
    }
}

private struct PersonalThread:View {
    let hit:ArchiveHit
    let query:String
    let messages:[ArchiveMessage]
    private var target:Int64? {
        guard !query.isEmpty,let id=hit.messageID,messages.contains(where:{$0.id==id}) else {return nil}
        return id
    }
    var body:some View {
        let match=target
        ScrollViewReader { proxy in
            VStack(alignment:.leading,spacing:0) {
                HStack(spacing:12) {
                    VStack(alignment:.leading,spacing:4) {
                        personalHighlight(hit.title,query).font(.system(size:17,weight:.semibold)).lineLimit(2)
                        HStack(spacing:8) {
                            Text("\(messages.count) mesaj")
                            Text(verbatim:personalDate(hit.timestamp))
                            if hit.archived {Label("Arşivlenmiş",systemImage:"archivebox")}
                        }.font(.system(size:11.5)).foregroundStyle(Color.faint)
                    }
                    Spacer(minLength:0)
                    if let match {
                        Button {proxy.scrollTo(match,anchor:.top)} label:{
                            Label("Eşleşmeye git",systemImage:"arrow.turn.down.right")
                                .font(.system(size:12,weight:.medium)).foregroundStyle(Color.sea)
                                .padding(.horizontal,10).frame(height:29).surface(.sea.opacity(0.07),9,edge:.sea.opacity(0.15))
                        }.buttonStyle(Action())
                    }
                }.padding(.horizontal,22).padding(.vertical,17)
                Divider()
                if messages.isEmpty {
                    PersonalNote(icon:"bubble.left",title:"Bu sohbet boş",detail:"Dışa aktarımda okunabilir bir mesaj yok.")
                } else {
                    ScrollView {
                        LazyVStack(alignment:.leading,spacing:12) {
                            ForEach(messages) {item in
                                PersonalPassage(message:item,query:query,target:item.id==match).id(item.id)
                            }
                        }.padding(19)
                    }.task(id:match) {
                        guard let match else {return}
                        await Task.yield()
                        if !Task.isCancelled {proxy.scrollTo(match,anchor:.top)}
                    }
                }
            }
        }
    }
}

private struct PersonalNote:View {
    let icon:String
    let title:String
    let detail:String
    var body:some View {
        VStack(spacing:10) {
            Image(systemName:icon).font(.system(size:24)).foregroundStyle(Color.lilac)
                .frame(width:50,height:50).surface(.lilac.opacity(0.07),15)
            Text(verbatim:title).font(.system(size:15,weight:.semibold))
            Text(verbatim:detail).foregroundStyle(Color.faint).lineSpacing(3)
        }.multilineTextAlignment(.center).padding(20).frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}

struct PersonalPanel:View {
    @StateObject private var reader=PersonalReader()
    private var header:some View {
        HStack(spacing:12) {
            Image(systemName:"lock.shield").font(.system(size:22,weight:.medium)).foregroundStyle(Color.lilac)
                .frame(width:41,height:41).surface(.lilac.opacity(0.08),12,edge:.lilac.opacity(0.15))
            VStack(alignment:.leading,spacing:4) {
                Text("Kişisel Hafıza Merkezi").font(.system(size:20,weight:.semibold,design:.rounded))
                Group {
                    if let info=reader.summary,reader.progress.isEmpty {
                        Text("\(info.chats) sohbet · \(info.messages) mesaj · \(info.transcripts) ses dökümü")
                    } else {
                        Text("Bu Mac’te · Şifreli arşiv")
                    }
                }.font(.system(size:12)).foregroundStyle(Color.faint)
            }
            Spacer()
            if reader.summary != nil,reader.progress.isEmpty {
                Button {reader.choose()} label:{
                    Label("Yeni ZIP seç",systemImage:"square.and.arrow.down").padding(.horizontal,11)
                        .frame(height:33).surface(.field,10,edge:.rule)
                }.buttonStyle(Action())
            }
            if reader.unlocked || !reader.progress.isEmpty {
                Button {reader.lock()} label:{
                    Label("Kilitle",systemImage:"lock.fill").foregroundStyle(Color.sea).padding(.horizontal,12)
                        .frame(height:33).surface(.sea.opacity(0.07),10,edge:.sea.opacity(0.19))
                }.buttonStyle(Action()).keyboardShortcut("l",modifiers:.command)
                    .help("Aramayı ve açık mesajları bellekten kaldır  ⌘L")
            }
        }.font(.system(size:12.5,weight:.medium)).padding(.horizontal,23).padding(.vertical,17)
    }

    private var gate:some View {
        let empty=reader.unlocked
        return VStack(spacing:21) {
            ZStack {
                Circle().stroke(Color.lilac.opacity(0.09),lineWidth:1).frame(width:112,height:112)
                Circle().fill(Color.lilac.opacity(0.065)).frame(width:84,height:84)
                Image(systemName:empty ? "doc.zipper":"lock.fill")
                    .font(.system(size:33,weight:.medium)).foregroundStyle(Color.lilac)
            }
            VStack(spacing:10) {
                Text(empty ? "İlk arşivini ekle":"Kişisel hafızan kilitli")
                    .font(.system(size:25,weight:.semibold,design:.rounded))
                Text(empty ? "Sohbetlerini içeren ZIP dosyasını seç. Başlıklarda ve mesajlarda bu Mac’te arama yapabilirsin." :
                        "Geçmiş konuşmalarına göz at, aradığın mesaja git. Bu arşiv Yörünge sohbetlerinden ayrı tutulur.")
                    .foregroundStyle(Color.faint).font(.system(size:14)).lineSpacing(4).frame(maxWidth:410)
            }.multilineTextAlignment(.center)
            HStack(spacing:10) {
                if !empty {
                    Button {reader.unlock()} label:{
                        Label("Hafızayı aç",systemImage:"lock.open").foregroundStyle(Color.ink)
                            .padding(.horizontal,18).frame(height:39)
                    }.buttonStyle(Action(filled:true)).keyboardShortcut(.defaultAction)
                }
                Button {if empty {reader.choose()} else {reader.unlock(chooseZIP:true)}} label:{
                    Label("ZIP seç",systemImage:"folder").foregroundStyle(empty ? Color.ink:Color.bright)
                        .padding(.horizontal,18).frame(height:39).surface(empty ? .clear:.field,11,edge:empty ? .clear:.rule)
                }.buttonStyle(Action(filled:empty))
            }.font(.system(size:13.5,weight:.semibold)).padding(.top,3)
            VStack(alignment:.leading,spacing:10) {
                Label("Şifreleme anahtarı Mac Anahtar Zinciri’nde saklanır.",systemImage:"key.horizontal")
                Label("Pencere kapanınca arama ve mesajlar bellekten kaldırılır.",systemImage:"lock")
                Label("İçerik internete veya yapay zekâya gönderilmez.",systemImage:"wifi.slash")
            }.font(.system(size:12)).foregroundStyle(Color.faint).padding(16).surface(.white.opacity(0.022),13,edge:.rule)
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
            .background(RadialGradient(colors:[Color.lilac.opacity(0.065),.clear],center:.top,startRadius:0,endRadius:480))
    }

    private func rail(_ info:ArchiveSummary)->some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:8) {
                Image(systemName:"magnifyingglass").foregroundStyle(Color.faint)
                PersonalSearch(value:reader.query,focus:reader.focus,change:reader.update).frame(height:18)
                if !reader.query.isEmpty {
                    Button {reader.update("");reader.focus=UUID()} label:{Image(systemName:"xmark.circle.fill")}
                        .buttonStyle(.plain).foregroundStyle(Color.faint).accessibilityLabel("Aramayı temizle")
                } else {
                    Button("⌘ F"){reader.focus=UUID()}.buttonStyle(.plain).keyboardShortcut("f")
                        .font(.system(size:11)).foregroundStyle(Color.faint)
                }
            }.padding(.horizontal,12).frame(height:39).surface(.field,11,edge:.rule)
                .padding(.horizontal,15).padding(.top,17)
            Picker("Kapsam",selection:Binding(get:{reader.archivedOnly},set:reader.filter)) {
                Text("Tümü").tag(false)
                Text("Arşivlenmiş (\(info.archived))").tag(true)
            }.labelsHidden().pickerStyle(.segmented).padding(.horizontal,15).padding(.top,12)
            HStack {
                Text(reader.query.isEmpty ? "SON SOHBETLER":"ARAMA SONUÇLARI").smallTitle()
                Spacer()
                if info.empty>0 {Text("\(info.empty) boş sohbet").foregroundStyle(Color.faint).font(.system(size:11))}
            }.padding(.horizontal,18).padding(.top,18).padding(.bottom,8)
            if reader.loadingHits {
                ProgressView().controlSize(.small).frame(maxWidth:.infinity,maxHeight:.infinity)
            } else if reader.hits.isEmpty {
                PersonalNote(icon:"magnifyingglass",title:"Sonuç bulunamadı",detail:"Aramayı veya kapsamı değiştir.")
            } else {
                ScrollView {
                    LazyVStack(spacing:2) {
                        ForEach(reader.hits) {hit in
                            Button {reader.open(hit)} label:{
                                PersonalRow(hit:hit,query:reader.query,selected:reader.selected?.id==hit.id)
                            }.buttonStyle(Action())
                        }
                    }.padding(.horizontal,8).padding(.bottom,8)
                }.id(reader.offset)
            }
            Divider()
            HStack {
                Button {reader.refresh(start:max(0,reader.offset-reader.pageSize))} label:{
                    Image(systemName:"chevron.left").frame(width:30,height:29)
                }.disabled(reader.offset==0 || reader.loadingHits).accessibilityLabel("Önceki sayfa")
                Spacer()
                if !reader.hits.isEmpty {
                    Text("\(reader.offset+1) – \(reader.offset+reader.hits.count)").monospacedDigit()
                }
                Spacer()
                Button {reader.refresh(start:reader.offset+reader.pageSize)} label:{
                    Image(systemName:"chevron.right").frame(width:30,height:29)
                }.disabled(!reader.more || reader.loadingHits).accessibilityLabel("Sonraki sayfa")
            }.buttonStyle(.plain).foregroundStyle(Color.faint).font(.system(size:12))
                .padding(.horizontal,12).frame(height:43)
        }.frame(width:322).background(Color.rail)
    }

    @ViewBuilder private var content:some View {
        if !reader.progress.isEmpty {
            VStack(spacing:15) {
                ProgressView().controlSize(.regular)
                Text(verbatim:reader.progress).foregroundStyle(Color.faint)
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        } else if let info=reader.summary {
            HStack(spacing:0) {
                rail(info)
                Divider()
                if reader.loadingChat {
                    ProgressView().controlSize(.small).frame(maxWidth:.infinity,maxHeight:.infinity)
                } else if let hit=reader.selected {
                    PersonalThread(hit:hit,query:reader.query,messages:reader.messages).id(hit.id)
                } else {
                    PersonalNote(icon:"text.bubble",title:"Sohbet seç",detail:"Mesajları burada okuyabilirsin.")
                }
            }
        } else {gate}
    }
    var body:some View {
        VStack(spacing:0) {
            header
            Divider()
            content
        }.frame(minWidth:852,minHeight:622).font(.system(size:13))
            .foregroundStyle(Color.bright).background(Color.ink).accentColor(.sea)
            .background(PersonalWindow(lock:reader.lock))
            .privacySensitive()
            .onDisappear {reader.lock()}
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(for:NSWorkspace.screensDidSleepNotification)) {_ in reader.lock()}
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(for:NSWorkspace.willSleepNotification)) {_ in reader.lock()}
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(for:NSWorkspace.sessionDidResignActiveNotification)) {_ in reader.lock()}
            .alert("Mevcut arşiv değiştirilsin mi?",isPresented:Binding(get:{reader.replacement != nil},set:{if !$0 {reader.replacement=nil}}),
                   presenting:reader.replacement) {url in
                Button("Vazgeç",role:.cancel){reader.replacement=nil}
                Button("Arşivi değiştir",role:.destructive){reader.load(url)}
            } message:{_ in
                Text("Yeni ZIP içe aktarıldığında bu Mac’teki kişisel arşivin yerini alacak. Eski sohbetler birleştirilmez. Kaynak ZIP dosyaları korunur.")
            }
            .alert("Kişisel Hafıza Merkezi",isPresented:Binding(get:{reader.failure != nil},set:{if !$0 {reader.failure=nil}}),
                   presenting:reader.failure) {_ in
                Button("Tamam",role:.cancel){reader.failure=nil}
            } message:{reason in Text(verbatim:reason)}
    }
}
