import SwiftUI
import AppKit

struct EvidenceBadge:View {
    @EnvironmentObject var s:Studio
    @ObservedObject var brain:BrainModel
    let post:Post
    var body:some View {
        let report=brain.result?.post==post.id ? brain.result?.report:nil
        let busy=brain.checking==post.id
        let issue=brain.issue?.post==post.id ? brain.issue?.text:nil
        let tint:Color=(report?.warnings ?? 0)>0 || issue != nil ? .peach:.lilac
        Button {s.openBrain(report:post.body)} label:{
            HStack(spacing:7) {
                if busy {ProgressView().controlSize(.mini)}
                else {Image(systemName:"doc.text.magnifyingglass")}
                Text(busy ? "Kanıtlar denetleniyor…":report==nil && issue==nil ? "Kanıtları denetle":"Kanıt Denetçisi")
                if let info=issue ?? report?.summary {Text("· "+info).lineLimit(2)}
                Image(systemName:"chevron.right").font(.caption2)
            }.font(.system(size:12,weight:.medium)).foregroundStyle(tint)
                .padding(.horizontal,11).padding(.vertical,7).surface(tint.opacity(0.065),9,edge:tint.opacity(0.13))
        }.buttonStyle(Action()).disabled(s.active || busy).help("Güncel dosyalarla bu Mac’te yeniden karşılaştır")
    }
}

private struct ProjectMapView:View {
    let map:ProjectBrain.Snapshot
    @Binding var selection:String?
    let takeNote:(ProjectBrain.File)->Void
    @State private var query=""
    @State private var filter:ProjectBrain.Kind?
    @State private var showDelta=false
    @State private var previous=[String]()
    private func follow(_ path:String) {
        if let selection {previous=Array((previous+[selection]).suffix(20))}
        query="";filter=nil;selection=path
    }
    private func links(_ title:String,_ icon:String,_ paths:[String])->some View {
        VStack(alignment:.leading,spacing:7) {
            Label("\(title) · \(paths.count)",systemImage:icon).foregroundStyle(Color.lilac).fontWeight(.medium)
            if paths.isEmpty {Text("Eşleşme bulunamadı").font(.caption).foregroundStyle(Color.faint)}
            ForEach(paths,id:\.self) { path in
                Button {follow(path)} label:{
                    HStack {
                        Text(verbatim:path).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Image(systemName:"arrow.up.right").font(.caption)
                    }.padding(.horizontal,10).frame(height:29).surface(.field,8,edge:.rule)
                }.buttonStyle(Action()).help(path)
            }
        }
    }
    private func detail(_ file:ProjectBrain.File)->some View {
        let callers=map.files.filter{$0.dependencies.contains(file.path)}.map(\.path)
        return ScrollView {
            VStack(alignment:.leading,spacing:13) {
                HStack {
                    if !previous.isEmpty {
                        Button {selection=previous.popLast();query="";filter=nil} label:{
                            Image(systemName:"chevron.backward")
                        }.buttonStyle(.plain).help("Önceki dosya")
                    }
                    Text(verbatim:(file.path as NSString).lastPathComponent)
                        .font(.system(size:17,weight:.semibold,design:.rounded)).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button {takeNote(file)} label:{Label("Not ekle",systemImage:"square.and.pencil")}
                }
                Text(verbatim:file.path).foregroundStyle(Color.faint).font(.system(size:12,design:.monospaced)).textSelection(.enabled)
                HStack {
                    Text(file.kind.rawValue)
                    Text("·  \(file.lines) satır")
                    if let v=file.version {Text("·  v"+v)}
                }.foregroundStyle(Color.sea).font(.system(size:12,weight:.medium))
                if file.kind == .document,let v=file.version,let current=map.version,v != current {
                    Label("Belge ve proje sürümü farklı. Proje sürümü \(current).",systemImage:"exclamationmark.triangle")
                        .foregroundStyle(Color.peach)
                }
                if !file.symbols.isEmpty {
                    Text("TANIMLAR").smallTitle().foregroundStyle(Color.faint)
                    Text(verbatim:file.symbols.joined(separator:"   ·   ")).textSelection(.enabled).lineSpacing(3)
                }
                Divider()
                links("Kullandığı dosyalar","arrow.down.right",file.dependencies)
                links("Bu dosyayı kullananlar","arrow.up.left",callers)
                if !file.imports.isEmpty {
                    Text("İÇE AKTARILANLAR").smallTitle().foregroundStyle(Color.faint)
                    Text(verbatim:file.imports.joined(separator:"   ·   ")).textSelection(.enabled)
                }
                Text("Bağlantılar kod ve tür adlarından çıkarılır. Hangi yolun çalıştığı ayrıca sınanmalıdır.")
                    .foregroundStyle(Color.faint).font(.caption)
            }.padding(.trailing,10).frame(maxWidth:.infinity,alignment:.leading)
        }.id(file.path)
    }
    private var delta:some View {
        VStack(alignment:.leading,spacing:9) {
            Text("Son tarama").font(.headline)
            Text("\(map.reused) dosyanın dizini tekrar kullanıldı. \(map.skipped) öğe atlandı.")
                .foregroundStyle(Color.faint)
            ScrollView {
                LazyVStack(alignment:.leading,spacing:6) {
                    ForEach(map.addedPaths,id:\.self) {Text(verbatim:"+  "+$0).foregroundStyle(Color.sea)}
                    ForEach(map.changedPaths,id:\.self) {Text(verbatim:"~  "+$0).foregroundStyle(Color.lilac)}
                    ForEach(map.removedPaths,id:\.self) {Text(verbatim:"−  "+$0).foregroundStyle(Color.peach)}
                }.frame(maxWidth:.infinity,alignment:.leading)
            }.textSelection(.enabled)
        }.padding(16).frame(width:370,height:250).background(Color.rail)
    }
    var body:some View {
        let hits=query.isEmpty ? map.files:map.matches(query,limit:map.files.count)
        let rows=hits.filter{filter==nil || $0.kind==filter}
        let file=rows.first{$0.id==selection} ?? (query.isEmpty && filter==nil ? rows.first{
            ["electron/main.ts","src/main.ts","src/main.tsx","sources/app.swift","main.py","index.html"].contains($0.path.lowercased())
        }:nil) ?? rows.first
        VStack(spacing:14) {
            HStack(spacing:12) {
                Text("\(map.files.count) dosya").fontWeight(.semibold)
                if let v=map.version {Text("v"+v).foregroundStyle(Color.sea)}
                Text(map.technologies.joined(separator:"  ·  ")).lineLimit(1).foregroundStyle(Color.faint)
                    .help(map.technologies.joined(separator:", "))
                Spacer(minLength:4)
                Button {showDelta=true} label:{
                    Text(map.limited ? "Kısmi tarama" : "+\(map.added)   ~\(map.changed)   −\(map.removed)")
                        .foregroundStyle(map.limited ? Color.peach:.lilac).monospacedDigit()
                }.popover(isPresented:$showDelta){delta}
                Text(map.date,style:.time).foregroundStyle(Color.faint)
            }.padding(.horizontal,12).frame(height:40).surface(.surface,10,edge:.rule)
            HStack(spacing:15) {
                VStack(spacing:9) {
                    HStack {
                        Image(systemName:"magnifyingglass").foregroundStyle(Color.faint)
                        TextField("Dosya veya tanım ara",text:$query).textFieldStyle(.plain)
                        if !query.isEmpty {Button {query=""} label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain)}
                    }.padding(.horizontal,10).frame(height:33).surface(.field,9,edge:.rule)
                    HStack {
                        Picker("Tür",selection:$filter) {
                            Text("Tüm dosyalar").tag(nil as ProjectBrain.Kind?)
                            ForEach(ProjectBrain.Kind.allCases,id:\.self){Text($0.rawValue).tag(Optional($0))}
                        }.labelsHidden().frame(width:164)
                        Spacer()
                        Text("\(rows.count) sonuç").font(.caption).foregroundStyle(Color.faint)
                    }
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing:5) {
                                ForEach(rows) {item in
                                    let chosen=file?.path==item.path
                                    Button {selection=item.path;previous=[]} label:{
                                        VStack(alignment:.leading,spacing:5) {
                                            Text(verbatim:(item.path as NSString).lastPathComponent).lineLimit(1).fontWeight(.medium)
                                            Text(verbatim:item.path).font(.caption).foregroundStyle(Color.faint).lineLimit(1).truncationMode(.middle)
                                        }.padding(10).frame(maxWidth:.infinity,alignment:.leading)
                                            .surface(chosen ? .sea.opacity(0.08):.surface,9,edge:chosen ? .sea.opacity(0.42):.rule)
                                    }.buttonStyle(.plain).id(item.path).help(item.path)
                                }
                            }.padding(.trailing,8)
                        }.onChange(of:file?.path,initial:true){_,path in if let path {proxy.scrollTo(path)}}
                    }
                }.frame(width:282)
                Divider()
                if let file {detail(file)}
                else {Text("Bu seçimde dosya yok.").foregroundStyle(Color.faint).frame(maxWidth:.infinity)}
            }
        }
    }
}

private struct EvidenceList:View {
    let report:EvidenceCheck.Report
    @State private var expanded=Set<Int>()
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text(report.summary).fontWeight(.semibold)
                Spacer()
                Button {clip(report.detail)} label:{Image(systemName:"doc.on.doc")}.help("Sonuçları kopyala")
            }
            ScrollView {
                LazyVStack(spacing:8) {
                    ForEach(report.items.sorted{($0.status == .warning ? 0:1)<($1.status == .warning ? 0:1)}) {item in
                        let tint:Color=item.status == .warning ? .peach:item.status == .matched ? .sea:.lilac
                        VStack(alignment:.leading,spacing:7) {
                            HStack {
                                Text(item.status == .warning ? "Uyarı":item.status == .matched ? "Eşleşti":"Belirsiz")
                                    .foregroundStyle(tint).fontWeight(.semibold)
                                Text(verbatim:item.reference).font(.system(size:12,design:.monospaced))
                            }
                            Text(verbatim:item.message).fixedSize(horizontal:false,vertical:true).lineSpacing(2)
                            if let lines=item.excerpt {
                                let open=expanded.contains(item.id)
                                Button {
                                    if open {expanded.remove(item.id)} else {expanded.insert(item.id)}
                                } label:{
                                    Label("Kaynak satırları",systemImage:open ? "chevron.down":"chevron.right")
                                        .font(.caption).foregroundStyle(Color.faint)
                                }.buttonStyle(.plain)
                                if open {
                                    ScrollView(.horizontal) {
                                        Text(verbatim:lines).font(.system(size:12,design:.monospaced))
                                            .lineSpacing(4).fixedSize().padding(9)
                                    }.surface(.field,8,edge:.rule)
                                }
                            }
                        }.padding(12).frame(maxWidth:.infinity,alignment:.leading).surface(.surface,11,edge:tint.opacity(0.22))
                    }
                }.textSelection(.enabled).padding(.trailing,8)
            }
            Text("Eşleşme, metin veya konum içindir. Denetçi kod çalıştırmaz ve bir testin geçtiğini varsaymaz.")
                .foregroundStyle(Color.faint).font(.caption).fixedSize(horizontal:false,vertical:true)
        }
    }
}

struct BrainPanel:View {
    @EnvironmentObject private var s:Studio
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var brain:BrainModel
    let request:BrainRequest
    private enum Tab:String,CaseIterable {case map="Dosya haritası", notes="Proje notları", audit="Kanıt Denetçisi"}
    @State private var tab:Tab = .map
    @State private var store:ProjectBrain?
    @State private var map:ProjectBrain.Snapshot?
    @State private var notes=[ProjectNote]()
    @State private var selection:String?
    @State private var noteFile:ProjectBrain.File?
    @State private var category:ProjectNote.Category = .decision
    @State private var draft=""
    @State private var report=""
    @State private var result:EvidenceCheck.Report?
    @State private var error=""
    @State private var busy=false
    @State private var clearing=false
    @State private var share=false
    @State private var deleting:ProjectNote?
    private var options:BrainOptions? {
        guard let store,let value=brain.options(s.thread.root),value.scope==store.scope else {return nil}
        return value
    }
    private func updateOptions(_ change:(inout BrainOptions)->Void) {
        guard var value=options,let store,!busy,!s.active,(try? store.checkRoot()) != nil else {return}
        let oldReceiver=value.receiver
        change(&value)
        brain.configure(store.root,options:value)
        if oldReceiver != value.receiver {
            s.resetSkillSession()
            s.setAutoApproval(false)
        }
    }
    private func load(_ root:URL?) async {
        map=nil;selection=nil;store=nil;noteFile=nil;draft="";notes=[];result=nil;error=""
        guard let root,let directory=brain.directory else {return}
        do {
            store=try ProjectBrain(root:root,directory:directory)
            if tab == .audit {
                if !report.isEmpty {await run(.inspect)}
            } else if options != nil {await run(.refresh)}
        } catch {self.error=error.localizedDescription}
    }
    private enum Work {case refresh,inspect,clear}
    private func run(_ work:Work) async {
        guard !busy,!s.active,let store,store.root.path==s.thread.root?.standardizedFileURL.path else {return}
        error="";busy=true
        defer {busy=false}
        do {
            try store.checkRoot()
            switch work {
            case .refresh:
                let snapshot=try await brain.worker.refresh(store)
                guard !Task.isCancelled,store.scope==self.store?.scope else {return}
                if options==nil {brain.configure(store.root,options:BrainOptions(scope:store.scope))}
                map=snapshot
                notes=try store.notes()
                result=nil
            case .inspect:
                result=nil
                let checked=try await brain.worker.review(report,brain:store,indexed:options != nil,includeExcerpts:true)
                guard !Task.isCancelled,store.scope==self.store?.scope else {return}
                result=checked.report
                if let snapshot=checked.map {
                    map=snapshot
                    notes=try store.notes()
                }
            case .clear:
                let sharing=options?.receiver != nil
                brain.reset()
                try await brain.worker.clear(store)
                brain.configure(store.root,options:nil)
                if sharing {
                    s.resetSkillSession()
                    s.setAutoApproval(false)
                }
                notes=[];draft="";noteFile=nil;map=nil;result=nil;tab = .map
            }
        } catch {
            if work == .refresh {map=nil}
            self.error=error.localizedDescription
        }
    }
    private func editNotes(_ edit:(inout [ProjectNote])->Void) {
        guard let store,!busy,options != nil else {return}
        do {
            notes=try store.editNotes(edit)
            error="";draft="";noteFile=nil
        } catch {self.error=error.localizedDescription}
    }

    private var header:some View {
        HStack(spacing:12) {
            Image(systemName:"point.3.connected.trianglepath.dotted").font(.system(size:22)).foregroundStyle(Color.lilac)
                .frame(width:43,height:43).surface(.lilac.opacity(0.10),12,edge:.lilac.opacity(0.18))
            VStack(alignment:.leading,spacing:4) {
                Text("Proje Beyni").font(.system(size:21,weight:.semibold,design:.rounded))
                Text(verbatim:s.thread.root?.lastPathComponent ?? "Klasör seçilmedi").foregroundStyle(Color.faint)
                    .lineLimit(1).help(s.thread.root?.path ?? "")
            }
            Spacer(minLength:8)
            if busy {ProgressView().controlSize(.small)}
            Label("Bu Mac’te",systemImage:"lock.shield").foregroundStyle(Color.sea)
            if options != nil {
                Button {Task {await run(tab == .audit && !report.isEmpty ? .inspect:.refresh)}} label:{Label("Yenile",systemImage:"arrow.clockwise")}
                    .disabled(busy)
                Button {clearing=true} label:{Image(systemName:"trash").foregroundStyle(Color.peach)}
                    .help("Haritayı ve proje notlarını temizle").disabled(busy)
            }
            Button {dismiss()} label:{Image(systemName:"xmark").frame(width:28,height:28)}
                .buttonStyle(Action()).keyboardShortcut(.cancelAction).disabled(busy).accessibilityLabel("Kapat")
        }
    }
    private var start:some View {
        VStack(spacing:15) {
            Image(systemName:"point.3.connected.trianglepath.dotted").font(.system(size:42)).foregroundStyle(Color.lilac)
            Text("Projenin dosya haritasını çıkar").font(.system(size:21,weight:.semibold,design:.rounded))
            Text("Dosyalar, tanımlar, sürümler ve aralarındaki bağlantılar bu Mac’te dizine alınır. Sonraki taramalarda değişmeyen dosyaların dizini kullanılır.")
                .foregroundStyle(Color.faint).lineSpacing(3)
            Text("İlk tarama yerel yanıt denetimini açar. Ajanla kısa dizin paylaşımı ayrı bir seçimdir.")
                .foregroundStyle(Color.faint)
            Button {Task {await run(.refresh)}} label:{
                Label("Haritayı oluştur",systemImage:"folder.badge.gearshape").fontWeight(.semibold)
                    .foregroundStyle(Color.ink).padding(.horizontal,16).frame(height:37)
            }.buttonStyle(Action(filled:true)).disabled(busy || store==nil)
        }.multilineTextAlignment(.center).frame(width:460).frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    private func notebook(_ snapshot:ProjectBrain.Snapshot)->some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Picker("Tür",selection:$category) {
                    ForEach(ProjectNote.Category.allCases,id:\.self){Text($0.rawValue).tag($0)}
                }.frame(width:220)
                Spacer()
                if let noteFile {
                    Text(verbatim:noteFile.path).lineLimit(1).truncationMode(.middle)
                    Button {self.noteFile=nil} label:{Image(systemName:"xmark.circle")}
                } else {Text("Dosyaya bağlamak için haritada Not ekle’yi seç.").foregroundStyle(Color.faint)}
            }
            HStack {
                TextField("Kararı, sorunu veya denediğin çözümü yaz",text:$draft,axis:.vertical)
                    .textFieldStyle(.plain).lineLimit(2...4).padding(12).surface(.field,10,edge:.rule)
                Button("Kaydet") {
                    let note=ProjectNote(id:UUID(),date:Date(),category:category,
                        text:draft.trimmingCharacters(in:.whitespacesAndNewlines),path:noteFile?.path,digest:noteFile?.digest)
                    editNotes{$0.insert(note,at:0)}
                }.disabled(draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
            Text("Bu notlar yereldir. Ajanla paylaşılmaz. Bağlı dosya değiştiğinde not yeniden inceleme için işaretlenir.")
                .font(.caption).foregroundStyle(Color.faint)
            ScrollView {
                LazyVStack(alignment:.leading,spacing:8) {
                    ForEach(notes) {note in
                        VStack(alignment:.leading,spacing:9) {
                            HStack {
                                Text(note.category.rawValue).fontWeight(.semibold).foregroundStyle(Color.lilac)
                                if let path=note.path {Text(verbatim:path).lineLimit(1).truncationMode(.middle)}
                                if note.outdated(in:snapshot) {
                                    Label("Dosya değişti veya dizinde yok",systemImage:"exclamationmark.triangle")
                                        .foregroundStyle(Color.peach)
                                }
                                Spacer()
                                Text(note.date,style:.date).foregroundStyle(Color.faint)
                                Button {deleting=note} label:{Image(systemName:"trash")}.help("Notu sil")
                            }.font(.system(size:12))
                            Text(verbatim:note.text).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                        }.padding(13).surface(.surface,11,edge:.rule)
                    }
                }
            }
        }
    }
    private var audit:some View {
        HStack(alignment:.top,spacing:17) {
            VStack(alignment:.leading,spacing:11) {
                HStack {
                    Text("İncelenecek yanıt").font(.headline)
                    Spacer()
                    Button("Son yanıt") {report=s.thread.messages.last(where:{!$0.user && $0.ready})?.body ?? "";result=nil}
                        .disabled(!s.thread.messages.contains{!$0.user && $0.ready})
                }
                TextEditor(text:Binding(get:{report},set:{report=$0;result=nil}))
                    .scrollContentBackground(.hidden).font(.system(size:12.5)).padding(9).surface(.field,11,edge:.rule)
                Text("Metni yapıştır veya bir yanıt seç. Örnek atıf  src/main.ts:12–18")
                    .foregroundStyle(Color.faint).font(.caption)
                HStack {
                    Button("Temizle"){report="";result=nil}
                    Spacer()
                    Button {Task{await run(.inspect)}} label:{
                        Label("Yerelde denetle",systemImage:"doc.text.magnifyingglass")
                            .foregroundStyle(Color.ink).fontWeight(.semibold).padding(.horizontal,13).frame(height:35)
                    }.buttonStyle(Action(filled:true)).disabled(report.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || store==nil)
                }
            }.frame(width:338)
            Divider()
            if let result {EvidenceList(report:result)}
            else {
                VStack(spacing:14) {
                    Image(systemName:"doc.text.magnifyingglass").font(.system(size:34)).foregroundStyle(Color.lilac)
                    Text(busy ? "Dosyalar okunuyor…":"Atıfları projeyle karşılaştır").font(.headline)
                    Text("Satırlar, alıntılar ve belge sürümleri kontrol edilir. Rapor kaydedilmez. Metindeki komutlar uygulanmaz.")
                        .foregroundStyle(Color.faint).lineSpacing(3)
                }.multilineTextAlignment(.center).padding(24).frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }
    }
    private var settings:some View {
        HStack(spacing:18) {
            Toggle("Yanıtları denetle",isOn:Binding(get:{options?.audit==true},set:{value in updateOptions{$0.audit=value}}))
                .help("Yerel modelden gelen yanıtlar tamamlanınca bu Mac’te atıf denetimi yap.")
            Toggle("Ajana dizin ekle",isOn:Binding(get:{s.brainAccess != nil},set:{value in
                if value {share=true} else {updateOptions{$0.receiver=nil}}
            })).disabled(s.brainTarget==nil)
            Text(s.brainTarget.map{$0+" · "+s.thread.model} ?? "Dizin için yerel bir ajan seç.")
                .lineLimit(1).truncationMode(.middle).font(.caption).foregroundStyle(Color.faint)
            Spacer(minLength:0)
        }.toggleStyle(.switch).controlSize(.small)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            header
            if !error.isEmpty {Text(verbatim:error).foregroundStyle(Color.peach).lineLimit(3).help(error)}
            if s.thread.root==nil {
                VStack(spacing:16) {
                    Text("Yerel bir proje klasörü seç.").font(.headline)
                    Button("Klasör seç"){s.pickFolder()}
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                Picker("Görünüm",selection:$tab){
                    ForEach(Tab.allCases,id:\.self){Text($0.rawValue).tag($0)}
                }.pickerStyle(.segmented).labelsHidden().disabled(busy)
                Group {
                    if tab == .audit {audit}
                    else if let map {
                        if tab == .notes {notebook(map)}
                        else {
                            ProjectMapView(map:map,selection:$selection) {file in
                                noteFile=file
                                tab = .notes
                            }
                        }
                    } else {start}
                }.disabled(busy)
                Divider()
                if options != nil {settings.disabled(busy)}
                else {Label("İnternet gerekmez. Yalnızca okunabilir proje metinleri incelenir.",systemImage:"lock").foregroundStyle(Color.faint)}
            }
        }.padding(21).frame(width:826,height:598).font(.system(size:13)).foregroundStyle(Color.bright)
            .background(Color.ink).tint(.sea).preferredColorScheme(.dark).interactiveDismissDisabled(busy)
            .task(id:s.thread.root) {
                if let body=request.report {report=body;tab = .audit}
                await load(s.thread.root)
            }
            .onChange(of:tab){_,value in
                if value != .audit,map==nil,options != nil,!busy {Task{await run(.refresh)}}
            }
            .alert("Harita ve notlar temizlensin mi?",isPresented:$clearing) {
                Button("Vazgeç",role:.cancel){}
                Button("Temizle",role:.destructive){Task{await run(.clear)}}
            } message:{Text("Bu klasörün yerel dizini ve özel notları kaldırılır. Otomatik denetim ve dizin paylaşımı kapanır. Proje dosyaları korunur.")}
            .alert("Seçili ajana dizin eklensin mi?",isPresented:$share) {
                Button("Vazgeç",role:.cancel){}
                Button("Bu model için aç"){updateOptions{$0.receiver=s.brainReceiver}}
            } message:{
                Text("Bu klasörde yeni isteklerine ilgili dosya adları, tanımlar, bağlantılar ve sürüm bilgisi eklenebilir. Hedef \(s.brainTarget ?? "") · \(s.thread.model). Özel proje notları eklenmez.")
            }
            .alert("Not silinsin mi?",isPresented:Binding(get:{deleting != nil},set:{if !$0 {deleting=nil}}),presenting:deleting) {note in
                Button("Vazgeç",role:.cancel){}
                Button("Sil",role:.destructive){editNotes{$0.removeAll{$0.id==note.id}}}
            }
    }
}
