import SwiftUI
import AppKit

private struct LiveAgentStatus:View {
    @EnvironmentObject var s:Studio
    var body:some View {
        TimelineView(.periodic(from:.now,by:1)) { tick in
            let elapsed=max(0,Int(tick.date.timeIntervalSince(s.startedAt)))
            let silent=s.modelPulse.map {max(0,Int(tick.date.timeIntervalSince($0)))} ?? 0
            HStack(spacing:9) {
                if s.evrenTurn>0 {
                    Text("\(s.evrenTurn). tur").foregroundStyle(Color.faint)
                }
                Text(s.phase).foregroundStyle(Color.sea)
                Label("\(elapsed) sn",systemImage:"timer").foregroundStyle(Color.faint)
                if silent>=8 {
                    Text("\(silent) sn veri yok · 60 sn sınır").foregroundStyle(Color.peach)
                }
            }.font(.system(size:12,weight:.medium)).monospacedDigit()
                .accessibilityElement(children:.combine)
        }
    }
}

struct Bubble: View {
    @EnvironmentObject var s:Studio
    @EnvironmentObject var panel:PreviewSession
    var post: Post
    private func openSnippet(_ language:String,_ source:String) {
        panel.snippet(s.previewScope,language:language,source:source)
    }
    @State var copied = false
    var body:some View {
        if post.user {
            HStack {
                Spacer(minLength:40)
                VStack(alignment:.trailing,spacing:7) {
                    if let count=post.imageCount,count>0 {
                        SentAttachments(images:s.images(for:post.id),count:count)
                    }
                    if !post.body.isEmpty {
                        Text(verbatim:post.body).textSelection(.enabled).lineSpacing(4).padding(.horizontal,16).padding(.vertical,12)
                            .surface(.sea.opacity(0.105),16,edge:.sea.opacity(0.09))
                    }
                }
            }
        } else {
            VStack(alignment:.leading,spacing:11){
                HStack(spacing:7) {
                    if let cli=post.cli {
                        Label(cli.title,systemImage:cli.modeSymbol)
                            .font(.system(size:12,weight:.semibold)).foregroundStyle(cli.modeTint)
                            .fixedSize()
                    } else {
                        Image(systemName:"sparkle").font(.system(size:16)).foregroundStyle(Color.sea)
                    }
                    Text(post.model).font(.system(size:12,weight:.semibold)).foregroundStyle(Color.sea)
                    if !post.ready {ProgressView().controlSize(.mini)}
                    Spacer()
                    if !post.body.isEmpty {
                        Button {clip(post.body);copied = true
                            DispatchQueue.main.asyncAfter(deadline:.now()+1.3){copied=false}
                        } label:{Image(systemName:copied ? "checkmark" : "doc.on.doc").font(.system(size:12)).padding(5)}
                            .buttonStyle(Action()).help("Yanıtı kopyala")
                    }
                }
                if post.ready,let plan=post.plan,plan.valid {
                    PlanCard(plan:plan,live:false)
                }
                if !post.runs.isEmpty {
                    VStack(spacing:5){
                        ForEach(post.runs) {item in
                            if !item.helper {
                                ActivityLine(item:item)
                                RunActions(item:item)
                            }
                        }
                    }
                }
                if post.team != nil || post.runs.contains(where:\.helper) {
                    let team=post.team ?? TeamRoute(mode:.auto,roles:[],reason:"Ana ajanın çağırdığı salt okunur yardımcılar.")
                    SpecialistRunCard(team:team,helpers:post.runs.filter(\.helper),finished:post.ready,
                                      peerReview:post.peerReview,writes:post.runs.compactMap(AtlasWrite.init))
                }
                if let report=post.playReport {
                    VisualCheckCard(report:report,evidence:s.playEvidence?.post==post.id ? s.playEvidence:nil)
                }
                if !post.body.isEmpty {
                    MessageText(body:post.body,streaming:!post.ready,requested:post.visualRequested == true).equatable()
                        .environment(\.previewSnippet,post.ready && post.problem.isEmpty && !s.testing ? openSnippet:nil)
                }
                if !post.ready && s.active && s.nativeAgentMode {LiveAgentStatus()}
                if !post.problem.isEmpty {
                    Text(post.problem).foregroundStyle(Color.peach).textSelection(.enabled)
                    if !s.active && post.ready && s.thread.messages.last?.id == post.id && s.thread.draft.isEmpty && !s.importingImages && s.draftImages.isEmpty {
                        Button {s.recoverRequest(post.id)} label:{
                            Label("İsteği taslağa al",systemImage:"arrow.uturn.backward")
                                .font(.system(size:12,weight:.medium)).foregroundStyle(Color.sea)
                                .padding(.horizontal,11).padding(.vertical,7).surface(.sea.opacity(0.07),9,edge:.rule)
                        }.buttonStyle(Action()).help("Önceki isteği düzenlemek için geri getir. Otomatik gönderilmez.")
                    }
                }
                if post.ready,!s.active,s.thread.taskCheckpoint?.postID==post.id,let note=s.taskNote,note.unfinished {
                    ResumeTaskCard(note:note)
                }
                if post.ready && post.elapsed > 0 {
                    HStack(spacing:13){
                        Label(String(format:"%.1f sn",post.elapsed),systemImage:"timer")
                        if let first=post.first {Text(String(format:"İlk yanıt %.1f sn",first))}
                        if post.tokens > 0 {
                            Text("\(post.tokens) token")
                            Text(String(format:"%.1f token/sn",Double(post.tokens) / post.elapsed))
                                .foregroundStyle(Color.sea.opacity(0.86)).help("Toplam çıktı tokenı / bekleme ve araçlar dahil geçen süre")
                        }
                    }.font(.system(size:11)).foregroundStyle(Color.faint)
                }
                if post.ready,!s.active,post.id==s.thread.messages.last?.id {
                    TeachSkillButton(book:s.skills,postID:post.id)
                }
                if post.ready,!post.body.isEmpty,post.problem.isEmpty,s.thread.root != nil {
                    EvidenceBadge(brain:s.brain,post:post)
                }
            }
        }
    }
}
private struct ScrollEnd: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value:inout CGFloat, nextValue:()->CGFloat) {value=nextValue()}
}

struct Dialogue:View {
    @EnvironmentObject var s:Studio
    @State private var following=true
    @State private var highlighted: UUID?
    var body:some View {
        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:25) {
                        ForEach(s.thread.messages) { m in
                            Bubble(post:m).id(m.id)
                                .background(RoundedRectangle(cornerRadius:10).fill(Color.lilac.opacity(highlighted == m.id ? 0.11:0)).padding(-7))
                        }
                        Color.clear.frame(height:1).id("tail")
                    }.font(.system(size:15)).frame(maxWidth:760).padding(.horizontal,32).padding(.vertical,23)
                        .frame(maxWidth:.infinity)
                        .background(GeometryReader { content in
                            Color.clear.preference(key:ScrollEnd.self,value:content.frame(in:.named("dialogue")).maxY)
                        })
                }.coordinateSpace(name:"dialogue")
                .onPreferenceChange(ScrollEnd.self){ bottom in
                    if bottom <= geo.size.height + 50 {following=true}
                    else if !s.active || bottom > geo.size.height + 150 {following=false}
                }
                .onChange(of:s.thread.messages.count,initial:true){_,_ in
                    guard s.destinationPost == nil else {return}
                    following=true
                    DispatchQueue.main.async{proxy.scrollTo("tail",anchor:.bottom)}
                }
                .onChange(of:s.destinationPost,initial:true){_,id in
                    guard let id, s.thread.messages.contains(where:{$0.id==id}) else {return}
                    following=false
                    DispatchQueue.main.async {
                        proxy.scrollTo(id,anchor:.top)
                        highlighted=id
                        s.destinationPost=nil
                        DispatchQueue.main.asyncAfter(deadline:.now()+2) {
                            if highlighted==id {withAnimation {highlighted=nil}}
                        }
                    }
                }
                .onChange(of:s.thread.messages.last?.body.utf8.count){_,_ in
                    if following {proxy.scrollTo("tail",anchor:.bottom)}
                }
                .onChange(of:s.thread.messages.last?.runs.count){_,_ in
                    if following {proxy.scrollTo("tail",anchor:.bottom)}
                }
                .onChange(of:s.thread.messages.last?.peerReview){_,_ in
                    if following {proxy.scrollTo("tail",anchor:.bottom)}
                }
                .onChange(of:s.thread.messages.last?.ready){_,_ in
                    if following {proxy.scrollTo("tail",anchor:.bottom)}
                }
                .overlay(alignment:.bottom){
                    if !following {
                        Button {following=true; proxy.scrollTo("tail",anchor:.bottom)} label:{
                            Image(systemName:"arrow.down").frame(width:34,height:34)
                                .background(Color.field,in:Circle()).overlay(Circle().strokeBorder(Color.rule))
                        }.buttonStyle(.plain).shadow(radius:6).help("Son mesaja dön").padding(.bottom,8)
                    }
                }
            }
        }
    }
}

struct ModelButton:View {
    @EnvironmentObject var s:Studio
    private var modelName:String {
        let model = s.thread.model
        if model.isEmpty {return s.connectionLabel}
        let label = model.hasPrefix("unsloth/") ? String(model.dropFirst(8)):model
        return label.count > 32 ? String(label.prefix(19))+"…"+String(label.suffix(10)) : label
    }
    var body: some View {
        Button {s.settingsPage = .connections} label:{
            HStack(spacing:8) {
                Image(systemName:"cpu").font(.system(size:15)).foregroundStyle(Color.sea)
                Text(verbatim:modelName).lineLimit(1).truncationMode(.middle)
                    .font(.system(size:14,weight:.semibold))
                Image(systemName:"chevron.down").font(.system(size:10,weight:.semibold)).foregroundStyle(Color.faint)
            }.padding(.horizontal,9).frame(height:31)
        }.buttonStyle(Action()).disabled(s.active)
            .help("Bağlantı ve model seç  ⌘,  ·  " + s.connectionLabel + " · " + s.thread.model)
    }
}

struct ConnectionBar:View {
    @EnvironmentObject var s:Studio
    @Environment(\.openWindow) private var openWindow
    @Binding var side:Bool
    var body:some View {
        HStack(spacing:10){
            Button {side.toggle()} label:{Image(systemName:"sidebar.left").font(.system(size:15)).frame(width:30,height:30).foregroundStyle(Color.faint)}
                .buttonStyle(Action()).keyboardShortcut("s",modifiers:[.control,.command]).help("Kenar çubuğunu göster veya gizle")
            if !side {
                Button {s.openSemantic(s.currentScope)} label:{
                    Image(systemName:"brain.head.profile").frame(width:26,height:30).foregroundStyle(Color.lilac)
                }.buttonStyle(Action()).keyboardShortcut("f",modifiers:[.command,.shift]).disabled(s.active).help("Anlam araması")
                Button {s.new()} label:{Image(systemName:"square.and.pencil").frame(width:30,height:30)}
                    .buttonStyle(Action()).disabled(s.active).keyboardShortcut("n").help("Yeni sohbet")
            }
            ModelButton()
            if let project=s.currentProject {
                Rectangle().fill(Color.rule).frame(width:1,height:17)
                Button {s.openHistory(.project(project.id))} label:{
                    HStack(spacing:6) {
                        Image(systemName:"folder").font(.system(size:12))
                        Text(verbatim:project.name).font(.system(size:12.5,weight:.medium)).lineLimit(1).truncationMode(.middle)
                        Image(systemName:"magnifyingglass").font(.system(size:10))
                    }.padding(.horizontal,9).frame(height:28).foregroundStyle(Color.sea)
                        .surface(.sea.opacity(0.055),9)
                }.buttonStyle(Action()).disabled(s.active).help(project.name+" içinde ara  ⌘F")
            }
            Spacer(minLength:4)
            HStack(spacing:8){
                let color:Color = s.ready ? (s.isUnsloth ? .lilac:.sea):.peach
                Circle().fill(color).frame(width:6,height:6).shadow(color:color.opacity(0.48),radius:4)
                Text(s.status).font(.system(size:12,weight:.medium)).lineLimit(1).foregroundStyle(Color.faint)
            }.help(s.helper)
            PreviewToggle()
            if !side {
                Button {s.openBrain()} label:{Image(systemName:"point.3.connected.trianglepath.dotted").frame(width:28,height:29)}
                    .buttonStyle(Action()).disabled(s.active).help("Proje Beyni  ⇧⌘B")
                Button {s.showTimeMachine=true} label:{Image(systemName:"clock.arrow.circlepath").frame(width:28,height:29)}
                    .buttonStyle(Action()).disabled(s.active || s.skillBusy).help("Zaman Makinesi  ⇧⌘T")
                Button {openWindow(id:"skills")} label:{Image(systemName:"books.vertical").frame(width:28,height:29)}
                    .buttonStyle(Action()).help("Beceri kütüphanesi  ⇧⌘K").accessibilityLabel("Beceri kütüphanesi")
                Button {openWindow(id:"performance")} label:{Image(systemName:"waveform.path.ecg").frame(width:28,height:29)}
                    .buttonStyle(Action()).help("Ajan performansı  ⇧⌘L").accessibilityLabel("Ajan performansı")
            }
            Button {Task{await s.activate()}} label:{Image(systemName:"arrow.clockwise").frame(width:29,height:29)}
                .buttonStyle(Action()).disabled(s.active || s.checking).help("Bağlantıları yenile").keyboardShortcut("r")
            if !side {
                Button {s.settingsPage = .connections} label:{Image(systemName:"gearshape").frame(width:29,height:29)}
                    .buttonStyle(Action()).disabled(s.active).help("Ayarlar  ⌘,")
            }
        }.padding(.leading,side ? 19:86).padding(.trailing,17).frame(height:61)
    }
}

struct StatusLine:View {
    @EnvironmentObject var s:Studio
    private var network: String {
        if s.isUnsloth {
            let provider=s.connectionLabel.contains("Unsloth") ? s.connectionLabel : s.connectionLabel+" · Unsloth"
            return provider+" · "+(s.thread.unsloth?.address ?? "Bağlantı ayarlanmadı")
        }
        if s.usesLMStudio {return s.onMac ? "Bu Mac · LM Studio":"Yerel ağ · " + s.thread.host}
        return "EVREN API · Bulut"
    }
    var body:some View {
        HStack(spacing:6){
            Image(systemName:s.external ? "network":"lock.shield")
                .foregroundStyle(s.external ? Color.peach:Color.sea)
            Text(network).lineLimit(1).truncationMode(.middle).help(s.helper)
            Spacer()
            Button {s.settingsPage = .profile} label:{
                HStack(spacing:6) {
                    Image(systemName:s.storageIssue.isEmpty ? (s.profile.rememberChats ? "internaldrive":"clock.badge.xmark"):"exclamationmark.triangle")
                    Text(s.storageIssue.isEmpty ? (s.profile.rememberChats ? "Yerel hafıza açık":"Geçmiş kapalı"):"Hafıza hatası")
                }.padding(5).foregroundStyle(s.storageIssue.isEmpty ? Color.dim:.peach)
            }.buttonStyle(Action()).disabled(s.active).help(s.storageIssue.isEmpty ? "Profil ve hafıza":s.storageIssue)
        }.font(.system(size:11.5)).foregroundStyle(Color.faint).padding(.horizontal,22).padding(.bottom,9).padding(.top,5)
    }
}

struct MainPanel:View {
    @EnvironmentObject var s:Studio
    @Environment(\.openWindow) private var openWindow
    @AppStorage("sidebarOpen") private var side=true
    @StateObject private var preview=PreviewSession()
    @State private var name=""
    @State private var rename=false
    @State private var remove=false
    @State private var greeted=false
    private var conversation:some View {
        VStack(spacing:0) {
            if s.thread.archived==true {
                HStack(spacing:12) {
                    Label("Bu sohbet arşivde",systemImage:"archivebox").foregroundStyle(Color.faint)
                    Button {s.setArchived(s.thread.id,false)} label:{
                        Text("Arşivden çıkar").foregroundStyle(Color.sea).padding(.horizontal,9).frame(height:27)
                            .surface(.sea.opacity(0.07),8)
                    }.buttonStyle(Action()).disabled(s.active)
                }.font(.system(size:12,weight:.medium)).padding(.bottom,8)
            }
            if !s.indexWarning.isEmpty {
                Text(s.indexWarning).foregroundStyle(Color.peach).font(.callout).padding(.horizontal)
            }
            if !s.storageIssue.isEmpty {
                Text(s.storageIssue).foregroundStyle(Color.peach).font(.callout).padding(.horizontal)
            }
            if s.skillBusy || !s.skillNotice.isEmpty {
                SkillNotice().padding(.horizontal,18).padding(.bottom,8)
            }
            if s.thread.messages.isEmpty {Welcome()}
            else {
                Rectangle().fill(Color.rule).frame(height:1)
                Dialogue().id(s.thread.id)
                    .overlay(alignment:.top) {
                        if greeted {
                            Text("Tekrar hoş geldin, " + s.profile.name)
                                .font(.system(size:13,weight:.medium)).lineLimit(1).foregroundStyle(Color.sea)
                                .padding(.horizontal,17).padding(.vertical,10)
                                .surface(.field,18,edge:.sea.opacity(0.18)).shadow(radius:10)
                                .padding(.top,12).allowsHitTesting(false)
                        }
                    }
                if s.active,!s.recalling,let post=s.thread.messages.last,!post.ready,let plan=post.plan,plan.valid {
                    PlanCard(plan:plan,live:true).id(post.id).frame(maxWidth:760)
                        .padding(.horizontal,preview.isOpen ? 12:32).padding(.top,6)
                }
                Composer().frame(maxWidth:760).padding(.horizontal,preview.isOpen ? 12:32).padding(.top,8)
            }
            StatusLine()
        }.background(Color.ink)
    }
    private var lastWrite: String? {
        s.thread.messages.last?.runs.last(where:{["create_file","edit_file"].contains($0.name) && $0.status == "done"})?.id
    }
    private var layout:some View {
        GeometryReader {g in
            let canFitBoth=g.size.width >= 1300
            let visible=side && (!preview.isOpen || (canFitBoth && !preview.expanded))
            HStack(spacing:0) {
                if visible {
                    Side()
                    Rectangle().fill(Color.rule).frame(width:1)
                }
                VStack(spacing:0) {
                    ConnectionBar(side:Binding(get:{visible},set:{value in
                        if value && preview.isOpen && !canFitBoth {preview.close()}
                        if value {preview.expanded=false}
                        side=value
                    }))
                    PreviewSplit {conversation}
                }.background(Color.ink)
            }.frame(width:g.size.width,height:g.size.height)
        }.environmentObject(preview)
            .onChange(of:s.toolRequest?.id){_,id in
                if id != nil {openWindow(id:"local-tools")}
            }
            .onChange(of:s.previewScope){_,next in preview.switchTo(next)}
            .onChange(of:s.trial?.id){old,next in
                if let trial=s.trial,next==trial.id {
                    preview.presentTest(s.previewScope,path:trial.test.path,data:trial.html,id:trial.id,standalone:trial.automatic)
                } else if let old,preview.document?.testID==old,preview.testingID==old {
                    preview.close()
                }
            }
            .onChange(of:s.trial?.passed){_,done in
                if done != nil {preview.testingID=nil}
            }
            .onChange(of:preview.document?.id){_,_ in
                if let trial=s.trial,trial.id != preview.document?.testID {s.dismissTrial(trial.id)}
            }
            .onChange(of:s.undoRevision){_,_ in
                guard preview.scope==s.previewScope else {return}
                if s.revertedPath.isEmpty || (preview.document?.path==s.revertedPath && preview.document?.root != nil) {
                    preview.close()
                } else if preview.document?.root != nil {preview.changed=true}
            }
            .onChange(of:lastWrite){_,id in
                if id != nil,preview.scope==s.previewScope,preview.scope?.root != nil,
                   preview.document == nil || preview.document?.root != nil {preview.changed=true}
            }
    }
    private var panels:some View {
        layout.foregroundStyle(Color.bright).accentColor(.sea)
            .frame(minWidth:894,minHeight:655).ignoresSafeArea()
            .background {
                Group {
                    Button("") {s.openHistory(s.currentScope)}.keyboardShortcut("f")
                    Button("") {s.projectEditor=ProjectEditorRequest()}.keyboardShortcut("n",modifiers:[.command,.shift])
                }.disabled(s.active).hidden()
            }
            .sheet(item:$s.historyScope){scope in HistoryPanel(scope:scope,archived:s.historyArchived).environmentObject(s)}
            .sheet(item:$s.projectEditor){request in ProjectEditor(request:request).environmentObject(s)}
            .sheet(item:$s.settingsPage){page in Config(s:s,page:page).environmentObject(s)}
            .sheet(isPresented:$s.showSemanticSearch,onDismiss:{s.semanticQuery="";s.semanticScope = .all}){SemanticPanel().environmentObject(s)}
            .sheet(isPresented:$s.showVisuals){VisualGallery().environmentObject(s)}
            .sheet(isPresented:$s.showTimeMachine){TimePanel().environmentObject(s)}
            .sheet(item:$s.brainRequest){request in
                BrainPanel(brain:s.brain,request:request).environmentObject(s)
            }
            .sheet(item:$s.undoReview){item in RevertPanel(item:item).environmentObject(s)}
            .sheet(item:Binding(get:{s.invitation},set:{_ in})){item in
                TestConsentPanel(item:item).environmentObject(s).id(item.id)
            }
            .sheet(item:$s.review){item in ActionPanel(item:item).environmentObject(s).id(item.id)}
    }
    var body:some View {
        panels.onChange(of:s.renameID){_,id in
                guard let id, let t=([s.thread]+s.saved).first(where:{$0.id == id}) else {return}
                name=t.title; rename=true
            }
            .alert("Sohbeti yeniden adlandır",isPresented:$rename){
                TextField("Başlık",text:$name)
                Button("Vazgeç",role:.cancel){s.renameID=nil}
                Button("Kaydet"){if let id=s.renameID {s.rename(id,to:name)}; s.renameID=nil}
            }
            .onChange(of:s.deleteID){_,id in remove=id != nil}
            .alert("Sohbet silinsin mi?",isPresented:$remove){
                Button("Vazgeç",role:.cancel){s.deleteID=nil}
                Button("Sil",role:.destructive){if let id=s.deleteID {s.delete(id)};s.deleteID=nil}
            } message:{Text("Bu konuşma ve taslağı silinecek. Geri alınamaz.")}
            .alert(s.consentTitle,isPresented:$s.showConsent) {
                Button("Vazgeç",role:.cancel){}
                Button(s.thread.mode == .evren ? "Bu isteği internete gönder":"Bu sohbet için izin ver"){s.send(confirm:true)}
                if s.canRememberUnsloth {
                    Button("İzin ver ve hatırla"){s.send(confirm:true,remember:true)}
                }
            } message:{Text(s.consentText)}
            .onChange(of:s.thread.mode) {_,mode in
                if mode == .unsloth {Task {await s.refreshUnsloth()}}
            }
            .task {
                if !s.thread.messages.isEmpty && !s.profile.name.isEmpty {
                    greeted=true
                    DispatchQueue.main.asyncAfter(deadline:.now()+2.2) {
                        withAnimation(.easeOut(duration:0.28)){greeted=false}
                    }
                }
                await s.activate()
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds:s.ready ? 30_000_000_000 : 6_000_000_000)
                    if Task.isCancelled {break}
                    if s.settingsPage == nil && s.usesLMStudio && !s.active && !s.checking {await s.refreshModels()}
                }
            }
    }
}

@MainActor final class Delegate: NSObject, NSApplicationDelegate {
    let studio = Studio(library:.desktop,index:SemanticIndex(cache:.desktop),consentDefaults:.standard,performance:.desktop,skills:.desktop,timeDirectory:TimeVault.desktop,brainDirectory:ProjectBrain.desktop,kitchenDirectory:ToolKitchen.desktop,toolSemantics:ToolSemantics())
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {true}
    func applicationWillTerminate(_ notification:Notification) {studio.shutdown()}
    func applicationDidFinishLaunching(_ notification:Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps:true)
        NSApp.windows.first?.makeKeyAndOrderFront(nil)
    }
}
struct SettingsCommands:Commands {
    @ObservedObject var s:Studio
    @Environment(\.openWindow) private var openWindow
    var body:some Commands {
        CommandGroup(after:.sidebar) {
            Button("Kişisel Hafıza Merkezi"){openWindow(id:"personal-archive")}
                .keyboardShortcut("h",modifiers:[.command,.shift])
            Button("Araçlar"){openWindow(id:"local-tools")}
                .keyboardShortcut("u",modifiers:[.command,.shift])
            Button("Araç Mutfağı"){openWindow(id:"tool-kitchen")}
                .keyboardShortcut("m",modifiers:[.command,.shift])
            Button("Proje Beyni"){s.openBrain()}
                .keyboardShortcut("b",modifiers:[.command,.shift])
                .disabled(s.active || s.brainRequest != nil || s.showTimeMachine || s.showConsent)
            Button("Zaman Makinesi"){s.showTimeMachine=true}
                .keyboardShortcut("t",modifiers:[.command,.shift])
                .disabled(s.active || s.brainRequest != nil || s.showTimeMachine || s.skillBusy || s.undoReview != nil || s.settingsPage != nil || s.showConsent)
            Button("Beceri kütüphanesi"){openWindow(id:"skills")}
                .keyboardShortcut("k",modifiers:[.command,.shift])
            Button("Ajan performansı"){openWindow(id:"performance")}
                .keyboardShortcut("l",modifiers:[.command,.shift])
        }
        CommandGroup(replacing:.appSettings) {
            Button("Ayarlar…"){s.settingsPage = .connections}
                .keyboardShortcut(",")
                .disabled(s.active || s.settingsPage != nil || s.showVisuals || s.showSemanticSearch || s.historyScope != nil || s.projectEditor != nil || s.showConsent || s.deleteID != nil || s.renameID != nil)
        }
    }
}
struct Yorunge:App {
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate
    var body:some Scene {
        Window("Yörünge",id:"main"){
            MainPanel().environmentObject(delegate.studio).preferredColorScheme(.dark)
        }.defaultSize(width:1140,height:784).windowStyle(.hiddenTitleBar)
        .commands {CommandGroup(replacing:.newItem){}
            SettingsCommands(s:delegate.studio)
        }
        Window("Kişisel Hafıza Merkezi",id:"personal-archive") {
            PersonalPanel().preferredColorScheme(.dark)
        }.defaultSize(width:1010,height:730).windowStyle(.hiddenTitleBar)
        Window("Araçlar",id:"local-tools") {
            ToolPanel().environmentObject(delegate.studio).preferredColorScheme(.dark)
        }.defaultSize(width:950,height:710).windowStyle(.hiddenTitleBar)
        Window("Araç Mutfağı",id:"tool-kitchen") {
            KitchenPanel(kitchen:delegate.studio.kitchen).environmentObject(delegate.studio).preferredColorScheme(.dark)
        }.defaultSize(width:985,height:726).windowStyle(.hiddenTitleBar)
        Window("Beceri kütüphanesi",id:"skills") {
            SkillPanel(book:delegate.studio.skills,storage:delegate.studio.skills.storage)
                .environmentObject(delegate.studio).preferredColorScheme(.dark)
        }.defaultSize(width:942,height:680).windowStyle(.hiddenTitleBar)
        Window("Ajan performansı",id:"performance") {
            PerformancePanel(store:delegate.studio.performance)
                .environmentObject(delegate.studio).preferredColorScheme(.dark)
        }.defaultSize(width:932,height:672).windowStyle(.hiddenTitleBar)
    }
}
