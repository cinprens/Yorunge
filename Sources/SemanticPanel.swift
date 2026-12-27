import SwiftUI

@MainActor private final class SemanticSession: ObservableObject {
    @Published var busy = false
    @Published var status = ""
    @Published var error = ""
    @Published var sample = false
    @Published var response: MemoryResults?
    @Published var progress: Double?
    private var token=UUID()
    private var job: Task<Void,Never>?

    func reset() {
        token=UUID()
        job?.cancel()
        job=nil
        progress=nil
        busy=false
        status=""
        error=""
        response=nil
    }

    private func advance(_ key:UUID,_ done:Int,_ total:Int) {
        guard token == key else {return}
        status = done < total ? "Metinler hazırlanıyor · \(done) / \(total)" : "Benzer parçalar sıralanıyor…"
        progress = done < total ? Double(done)/Double(total):nil
    }

    func start(_ index: SemanticIndex, _ query:String, _ corpus:SearchCorpus) {
        guard !busy else {return}
        reset()
        busy=true
        sample=corpus.sample
        status="BGE-M3 hazırlanıyor…"
        let key=token
        job=Task { [weak self] in
            do {
                let result=try await index.search(query,in:corpus) { [weak self] done,total in
                    await self?.advance(key,done,total)
                }
                guard self?.token == key else {return}
                self?.response=result
            } catch {
                guard self?.token == key else {return}
                self?.error=error.localizedDescription
            }
            self?.busy=false
            self?.job=nil
        }
    }
}

private struct MatchCard:View {
    let item:MemoryPassage
    let sample:Bool
    let projectName:String?
    let reveal:()->Void
    let insert:()->Void
    @State private var expanded=false
    var body:some View {
        VStack(alignment:.leading,spacing:11) {
            HStack(spacing:7) {
                Image(systemName:sample ? "flask":item.postID == nil ? "person.crop.circle":"bubble.left")
                    .foregroundStyle(sample ? Color.peach:Color.sea)
                Text(verbatim:item.title).lineLimit(1).font(.system(size:13,weight:.semibold))
                Spacer()
                if let projectName {
                    Label(projectName,systemImage:"folder").lineLimit(1)
                        .font(.system(size:11,weight:.medium)).foregroundStyle(Color.lilac)
                        .frame(maxWidth:150,alignment:.trailing).help(projectName)
                }
                Text(item.label).font(.system(size:11,weight:.medium)).foregroundStyle(Color.dim)
            }
            Text(verbatim:item.text).font(.system(size:14)).lineSpacing(3)
                .lineLimit(expanded ? nil:4).fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
            if !sample {
                HStack(spacing:8) {
                    if item.text.count > 185 || item.text.filter({$0.isNewline}).count > 3 {
                        Button(expanded ? "Daralt":"Tüm parçayı göster"){expanded.toggle()}.buttonStyle(.plain).foregroundStyle(Color.lilac)
                    }
                    Spacer()
                    if item.postID != nil {
                        Button(action:reveal) {Label("Mesaja git",systemImage:"arrow.up.right").padding(7)}
                            .buttonStyle(Action()).foregroundStyle(Color.dim)
                    }
                    Button(action:insert) {
                        Label("Taslağa ekle",systemImage:"plus").padding(.horizontal,9).frame(height:28)
                            .surface(.sea.opacity(0.085),8).foregroundStyle(Color.sea)
                    }.buttonStyle(Action()).help("Bu parçayı düzenleyebileceğin bir alıntı olarak ekle. Mesaj gönderilmez.")
                }.font(.system(size:12,weight:.medium))
            }
        }.padding(15).frame(maxWidth:.infinity,alignment:.leading).surface(.surface,13,edge:.rule)
    }
}

struct SemanticPanel:View {
    @EnvironmentObject var s:Studio
    @Environment(\.dismiss) private var dismiss
    @StateObject private var state=SemanticSession()
    @State private var includeNotes=false
    @State private var clear=false
    @State private var notice=""
    @FocusState private var focused:Bool
    private var query:String {s.semanticQuery.trimmingCharacters(in:.whitespacesAndNewlines)}
    private var notesAvailable:Bool {!s.profile.instructions.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}
    private var corpus:SearchCorpus {
        .manual([s.thread]+s.saved,scope:s.semanticScope,notes:includeNotes && notesAvailable ? s.profile.instructions:"",
                persistent:s.profile.rememberChats && !s.libraryBlocked)
    }
    private var searchable:Bool {let source=corpus;return !source.threads.isEmpty || !source.notes.isEmpty}
    private func projectName(_ item:MemoryPassage)->String? {
        guard s.semanticScope == .all,!s.projects.isEmpty,let id=item.threadID else {return nil}
        let projectID=id == s.thread.id ? s.thread.projectID:s.saved.first(where:{$0.id==id})?.projectID
        return s.projects.first(where:{$0.id==projectID})?.name ?? "Projesiz"
    }
    private func selectScope(_ value:ProjectScope) {
        guard s.semanticScope != value else {return}
        state.reset()
        notice=""
        includeNotes=false
        s.semanticScope=value
        focused=true
    }
    private func run(sample:Bool=false) {
        guard !state.busy else {return}
        notice=""
        state.start(s.semanticIndex,sample ? SearchCorpus.demoQuery : query,sample ? .demo : corpus)
    }
    private var header:some View {
        HStack(spacing:13) {
            Image(systemName:"brain.head.profile").font(.system(size:21)).frame(width:43,height:43)
                .foregroundStyle(Color.lilac).surface(.lilac.opacity(0.11),12,edge:.lilac.opacity(0.2))
            VStack(alignment:.leading,spacing:4) {
                HStack(spacing:8) {
                    Text("Anlam araması").font(.system(size:21,weight:.semibold,design:.rounded))
                    Text("v0.1").font(.system(size:11,weight:.medium,design:.monospaced)).foregroundStyle(Color.lilac)
                }
                Text("BGE-M3  ·  Bu Mac  ·  127.0.0.1:1234").font(.system(size:12)).foregroundStyle(Color.dim)
            }
            Spacer()
            Button {state.reset();dismiss()} label:{Image(systemName:"xmark").frame(width:30,height:30)}
                .buttonStyle(Action()).keyboardShortcut(.cancelAction).help("Kapat")
        }
    }
    private var controls:some View {
        VStack(alignment:.leading,spacing:12){
            HStack(spacing:10){
                Image(systemName:"magnifyingglass").foregroundStyle(Color.lilac)
                TextField("Hatırladığın bir konuyu kendi sözlerinle yaz…",text:$s.semanticQuery)
                    .font(.system(size:15)).textFieldStyle(.plain).focused($focused).disabled(state.busy)
                    .onSubmit {if !query.isEmpty && searchable {run()}}
                    .onChange(of:s.semanticQuery){_,_ in state.reset();notice=""}
                if state.busy {
                    Button {state.reset()} label:{Text("Durdur").padding(8).foregroundStyle(Color.peach)}.buttonStyle(Action())
                } else {
                    Button {run()} label:{
                        Text("Ara").fontWeight(.semibold).foregroundStyle(Color.ink).padding(.horizontal,21).frame(height:32)
                    }.buttonStyle(Action(filled:true)).disabled(query.isEmpty || !searchable)
                        .opacity(query.isEmpty || !searchable ? 0.5:1)
                }
            }.padding(.leading,14).padding(.trailing,8).frame(height:50)
                .surface(.ink,13,edge:focused ? .lilac.opacity(0.48):.rule)
            HStack(spacing:10){
                Picker("Arama kapsamı",selection:Binding(get:{s.semanticScope},set:selectScope)) {
                    Label("Tüm sohbetler",systemImage:"tray.2").tag(ProjectScope.all)
                    Label("Projesiz",systemImage:"bubble.left").tag(ProjectScope.ungrouped)
                    if !s.projects.isEmpty {
                        Divider()
                        ForEach(s.orderedProjects) { project in
                            Label(project.name,systemImage:"folder").tag(ProjectScope.project(project.id))
                        }
                    }
                }.labelsHidden().pickerStyle(.menu).frame(width:204).accessibilityLabel("Arama kapsamı")
                Text("\(corpus.threads.count) sohbet").foregroundStyle(Color.dim)
                Spacer()
                if s.semanticScope == .all {
                    Toggle("Kişisel notları da ara",isOn:$includeNotes).toggleStyle(.checkbox)
                        .disabled(state.busy || !notesAvailable).onChange(of:includeNotes){_,_ in state.reset()}
                        .help(notesAvailable ? "Yalnızca bu pencere açıkken geçerli. Notların vektörleri kaydedilmez.":"Önce Profil ve hafıza bölümüne bir not ekle.")
                }
            }.font(.system(size:12)).padding(.horizontal,3)
        }
    }
    private var intro:some View {
        VStack(spacing:14) {
            Image(systemName:"text.magnifyingglass").font(.system(size:30,weight:.light)).foregroundStyle(Color.lilac)
            Text(searchable ? "Aynı kelimeleri hatırlaman gerekmiyor" : "Bu kapsamda henüz aranacak mesaj yok")
                .font(.system(size:17,weight:.semibold,design:.rounded))
            Text("Ara’ya bastığında mesajlar ve sorgun bu Mac’teki LM Studio’da işlenir. Bu paneldeki arama sonuçlarını sohbete kendin ekleyebilirsin.")
                .multilineTextAlignment(.center).font(.system(size:13)).lineSpacing(3).foregroundStyle(Color.dim).frame(maxWidth:403)
            Button {run(sample:true)} label:{
                Label("Örneklerle dene",systemImage:"flask").fontWeight(.medium)
                    .padding(.horizontal,14).frame(height:34).foregroundStyle(Color.lilac).surface(.lilac.opacity(0.08),10,edge:.lilac.opacity(0.18))
            }.buttonStyle(Action()).help("Kişisel içerik kullanmadan altı örnekle yerel modeli sına.")
            if !notice.isEmpty {Text(notice).font(.caption).foregroundStyle(Color.sea)}
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    @ViewBuilder private var content:some View {
        if state.busy {
            VStack(spacing:15) {
                ProgressView().controlSize(.small)
                Text(state.status).fontWeight(.medium)
                if let progress=state.progress {ProgressView(value:progress).tint(.sea).frame(maxWidth:290)}
                Text("İlk aramada modelin yüklenmesi biraz sürebilir.").foregroundStyle(Color.dim)
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        } else if !state.error.isEmpty {
            VStack(spacing:14) {
                Image(systemName:"exclamationmark.triangle").font(.title).foregroundStyle(Color.peach)
                Text(state.error).multilineTextAlignment(.center).frame(maxWidth:405)
                Button {run(sample:state.sample)} label:{Label("Tekrar dene",systemImage:"arrow.clockwise").padding(9)}
                    .buttonStyle(Action()).foregroundStyle(Color.sea)
                Text("Kelime araması için ⌘F kullanabilirsin.").foregroundStyle(Color.dim)
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        } else if let result=state.response {
            VStack(alignment:.leading,spacing:10) {
                if state.sample {
                    Text("Örnek sorgu · “" + SearchCorpus.demoQuery + "”").fontWeight(.medium).foregroundStyle(Color.peach)
                }
                HStack {
                    Text("\(result.matches.count) sonuç  ·  \(result.scanned) parça")
                    Spacer()
                    if result.reused > 0 {Text("\(result.reused) önbellekten  ·")}
                    Text("\(result.elapsedMS) ms").monospacedDigit()
                }.font(.system(size:12)).foregroundStyle(Color.dim)
                if result.cacheIssue {Text("Dizin kaydedilemedi. Sonuçlar bu arama için geçerli.").foregroundStyle(Color.peach)}
                if result.limited {Text("En güncel 5.000 parça tarandı.").foregroundStyle(Color.peach)}
                if result.matches.isEmpty {
                    Text("Yakın bir eşleşme bulunamadı. Başka bir ifadeyle dene.").foregroundStyle(Color.dim)
                        .frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing:10) {
                            ForEach(result.matches) { item in
                                MatchCard(item:item,sample:state.sample,projectName:projectName(item),
                                          reveal:{s.openMemory(item);dismiss()},
                                          insert:{s.quoteMemory(item);dismiss()})
                            }
                        }.padding(.trailing,5)
                    }
                }
            }.frame(maxHeight:.infinity,alignment:.topLeading)
        } else {intro}
    }
    var body:some View {
        VStack(alignment:.leading,spacing:18) {
            header
            controls
            content
            Divider()
            HStack {
                Image(systemName:"internaldrive").foregroundStyle(Color.sea)
                Text(s.profile.rememberChats ? "Sohbet vektörleri bu Mac’te saklanır.":"Geçmiş kapalı. Vektörler kaydedilmez.").foregroundStyle(Color.dim)
                Spacer()
                Button {clear=true} label:{Label("Dizini temizle",systemImage:"trash").padding(6)}
                    .buttonStyle(Action()).disabled(state.busy)
            }.font(.system(size:12))
        }.padding(23).frame(width:612,height:555).background(Color.rail).foregroundStyle(Color.bright)
            .onAppear {focused=true}
            .onDisappear {state.reset()}
            .alert("Arama dizini temizlensin mi?",isPresented:$clear) {
                Button("Vazgeç",role:.cancel){}
                Button("Temizle",role:.destructive) {
                    state.reset()
                    s.clearIndex()
                    if s.indexWarning.isEmpty {notice="Arama dizini temizlendi."}
                    else {state.error=s.indexWarning}
                }
            } message:{Text("Tüm projelerin yerel arama dizini temizlenir. Sohbetler korunur. Vektörler sonraki aramada yeniden hesaplanır.")}
    }
}
