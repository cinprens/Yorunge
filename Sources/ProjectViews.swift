import SwiftUI
import AppKit

struct ProjectEditor:View {
    @EnvironmentObject var s:Studio
    @Environment(\.dismiss) private var dismiss
    let request:ProjectEditorRequest
    @State private var name=""
    @State private var root:URL?
    @State private var error=""
    @FocusState private var focused:Bool
    private var editing:Bool {request.editing != nil}
    private func pick() {
        let picker=NSOpenPanel()
        picker.canChooseDirectories=true; picker.canChooseFiles=false; picker.allowsMultipleSelection=false
        picker.title="Güvendiğin bir proje klasörünü seç"
        picker.prompt="Klasörü seç"
        guard picker.runModal() == .OK, let selected=picker.url else {return}
        do {
            let folder=try ChatProject.verifiedFolder(selected)
            if name.isEmpty || name==root?.lastPathComponent {
                name=ChatProject.folderName(folder,existing:s.projects)
            }
            root=folder;error=""
        } catch {self.error=error.localizedDescription}
    }
    private func save() {
        do {
            if let project=request.editing {try s.renameProject(project.id,to:name)}
            else {
                let project=try s.createProject(name:name,root:root)
                if let id=request.moving {s.moveChat(id,to:project.id)}
                else {try s.startProject(project.id)}
            }
            dismiss()
        } catch {self.error=error.localizedDescription}
    }
    var body:some View {
        VStack(alignment:.leading,spacing:18) {
            HStack(spacing:12) {
                Image(systemName:editing ? "pencil":"folder.badge.plus")
                    .font(.system(size:19,weight:.medium)).foregroundStyle(Color.sea)
                    .frame(width:41,height:41).surface(.sea.opacity(0.1),12)
                Text(editing ? "Projeyi yeniden adlandır":"Yeni proje").font(.system(size:21,weight:.semibold,design:.rounded))
            }
            VStack(alignment:.leading,spacing:8) {
                Text("Proje adı").font(.system(size:13,weight:.medium))
                TextField("Örneğin, Yörünge",text:$name).textFieldStyle(.plain).font(.system(size:15))
                    .padding(.horizontal,13).frame(height:41).focused($focused)
                    .surface(.field,10,edge:focused ? .sea.opacity(0.55):.rule)
                    .onSubmit {save()}
            }
            if !editing {
                VStack(alignment:.leading,spacing:9) {
                    HStack {
                        Text("Çalışma klasörü").fontWeight(.medium)
                        Text("İsteğe bağlı").foregroundStyle(Color.faint)
                    }
                    HStack {
                        Button(action:pick) {
                            HStack(spacing:10) {
                                Image(systemName:"folder")
                                Text(verbatim:root?.path ?? "Klasör seç").lineLimit(1).truncationMode(.middle)
                                Spacer()
                                if root==nil {Image(systemName:"chevron.right").font(.system(size:11))}
                            }.padding(.horizontal,13).frame(height:40)
                        }.buttonStyle(Action()).help(root?.path ?? "Proje klasörü seç")
                        if root != nil {
                            Button {root=nil;error=""} label:{Image(systemName:"xmark.circle.fill").frame(width:34,height:34)}
                                .buttonStyle(Action()).accessibilityLabel("Klasörü kaldır")
                        }
                    }.foregroundStyle(Color.sea).surface(.sea.opacity(0.05),10,edge:.sea.opacity(0.16))
                    Text(request.moving==nil ?
                         "Bu projede açacağın yeni sohbetler seçtiğin klasörü kullanır. Klasör seçmeden de sohbetlerini gruplayabilirsin." :
                         "Taşınan sohbetin dosya erişimi değişmez. Klasör yalnızca bu projede açacağın yeni sohbetlerde kullanılır.")
                        .font(.system(size:12.5)).foregroundStyle(Color.faint).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
                }
            }
            if !s.profile.rememberChats {Text("Geçmiş kapalı. Projeler uygulamadan çıkana kadar saklanır.").foregroundStyle(Color.peach)}
            if !error.isEmpty {Text(error).foregroundStyle(Color.peach).fixedSize(horizontal:false,vertical:true)}
            HStack {
                Spacer()
                Button("Vazgeç"){dismiss()}.keyboardShortcut(.cancelAction).buttonStyle(.plain).padding(.horizontal,12)
                Button(action:save) {
                    Text(editing ? "Kaydet":request.moving == nil ? "Proje oluştur":"Oluştur ve taşı")
                        .fontWeight(.semibold).padding(.horizontal,17).frame(height:36).foregroundStyle(Color.ink)
                }.buttonStyle(Action(filled:true)).keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || s.active)
                    .opacity(name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? 0.52:1)
            }.padding(.top,5)
        }.padding(24).frame(width:452).background(Color.ink).font(.system(size:13)).foregroundStyle(Color.bright)
            .onAppear {name=request.editing?.name ?? "";focused=true}
    }
}

struct ChatActions:View {
    @EnvironmentObject var s:Studio
    let item:ThreadData
    var body:some View {
        Button {s.pin(item.id)} label:{Label(item.pinned ? "Sabitlemeyi kaldır":"Sabitle",systemImage:item.pinned ? "pin.slash":"pin")}
        Button {s.renameID=item.id} label:{Label("Yeniden adlandır…",systemImage:"pencil")}
        Menu {
            ForEach(s.orderedProjects) {project in
                Button {s.moveChat(item.id,to:project.id)} label:{
                    Label(project.name,systemImage:item.projectID == project.id ? "checkmark":"folder")
                }.disabled(item.projectID == project.id)
            }
            if item.projectID != nil {
                Button {s.moveChat(item.id,to:nil)} label:{Label("Projeden çıkar",systemImage:"folder.badge.minus")}
            }
            if !s.projects.isEmpty {Divider()}
            Button {s.projectEditor=ProjectEditorRequest(moving:item.id)} label:{Label("Yeni proje…",systemImage:"folder.badge.plus")}
        } label:{Label("Projeye taşı",systemImage:"folder")}
        Divider()
        Button {s.setArchived(item.id,item.archived != true)} label:{
            Label(item.archived == true ? "Arşivden çıkar":"Arşivle",systemImage:"archivebox")
        }
        Button(role:.destructive) {s.deleteID=item.id} label:{Label("Sohbeti sil…",systemImage:"trash")}
    }
}

struct ThreadRow:View {
    @EnvironmentObject var s:Studio
    let item:ThreadData
    @State private var hover=false
    private var selected:Bool {item.id==s.thread.id}
    private var stamp:String {
        let day=Calendar.current
        if day.isDateInToday(item.modified) {return item.modified.formatted(.dateTime.hour().minute())}
        if day.isDateInYesterday(item.modified) {return "Dün"}
        return item.modified.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier:"tr_TR")))
    }
    private var symbol:String {
        if item.pinned {return "pin.fill"}
        if !item.draft.isEmpty {return "square.and.pencil"}
        return item.projectID == nil ? "bubble.left":"circle.fill"
    }
    var body:some View {
        HStack(spacing:0) {
            Button {
                s.select(item)
                DispatchQueue.main.async {s.composerFocus=UUID()}
            } label:{
                HStack(spacing:8) {
                    Image(systemName:symbol).font(.system(size:symbol=="circle.fill" ? 5:11.5))
                        .foregroundStyle(selected || item.pinned ? Color.sea : Color.faint.opacity(0.78)).frame(width:14)
                    Text(verbatim:item.title).lineLimit(1).truncationMode(.tail)
                        .font(.system(size:13,weight:selected ? .medium:.regular))
                    Spacer(minLength:3)
                    if selected && s.active {ProgressView().controlSize(.mini)}
                    else if !hover && !selected {
                        Text(stamp).font(.system(size:10.5)).monospacedDigit().foregroundStyle(Color.faint.opacity(0.86)).fixedSize()
                    }
                }.padding(.leading,9).frame(height:33).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(item.title)
                .help((item.draft.isEmpty ? "":"Taslak · ")+item.title+"\n"+item.modified.formatted(date:.abbreviated,time:.shortened))
            if hover || selected {
                Menu {ChatActions(item:item)} label:{
                    Image(systemName:"ellipsis").frame(width:25,height:26)
                }.menuIndicator(.hidden).menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Sohbet seçenekleri")
            }
        }.padding(.trailing,8)
            .foregroundStyle(selected ? Color.sea:Color.bright.opacity(0.9))
            .surface(selected ? .sea.opacity(0.09) : .white.opacity(hover ? 0.045:0),9)
            .onHover {hover=$0}.contextMenu {ChatActions(item:item)}.disabled(s.active)
    }
}

private struct ProjectGroup:View {
    @EnvironmentObject var s:Studio
    let project:ChatProject
    let chats:[ThreadData]
    @State private var removing=false
    private var current:Bool {s.thread.projectID==project.id}
    private var preview:[ThreadData] {
        let sorted=chats.filter(\.pinned)+chats.filter{!$0.pinned}
        let limit=max(4,chats.filter(\.pinned).count)
        var visible=Array(sorted.prefix(limit))
        if current, let active=sorted.dropFirst(limit).first(where:{$0.id==s.thread.id}) {visible.append(active)}
        return visible
    }
    private func start() {
        do {try s.startProject(project.id)} catch {s.note=error.localizedDescription}
    }
    private func search() {s.openHistory(.project(project.id))}
    @ViewBuilder private var options:some View {
        Button(action:start) {Label("Projede yeni sohbet",systemImage:"square.and.pencil")}
        Button(action:search) {Label("Projede ara",systemImage:"magnifyingglass")}
        Button {s.openSemantic(.project(project.id))} label:{Label("Anlam araması",systemImage:"brain.head.profile")}
        Divider()
        Button {s.toggleProjectPin(project.id)} label:{
            Label(project.pinned ? "Sabitlemeyi kaldır":"Projeyi sabitle",systemImage:project.pinned ? "pin.slash":"pin")
        }
        Button {s.projectEditor=ProjectEditorRequest(editing:project)} label:{Label("Yeniden adlandır…",systemImage:"pencil")}
        if let root=project.root {
            Button {NSWorkspace.shared.activateFileViewerSelecting([root])} label:{Label("Finder’da göster",systemImage:"folder")}
        }
        Divider()
        Button {removing=true} label:{Label("Projeyi kaldır…",systemImage:"folder.badge.minus")}
    }
    private var header:some View {
        HStack(spacing:1) {
            Button {s.toggleProjectCollapse(project.id)} label:{
                HStack(spacing:5) {
                    Image(systemName:project.collapsed ? "chevron.right":"chevron.down")
                        .font(.system(size:9,weight:.semibold)).frame(width:9).foregroundStyle(Color.faint)
                    Image(systemName:project.pinned ? "pin.fill":project.root == nil ? "folder":"folder.fill")
                        .font(.system(size:13)).foregroundStyle(current ? Color.sea:Color.lilac)
                    Text(verbatim:project.name).font(.system(size:13,weight:.semibold))
                        .lineLimit(1).minimumScaleFactor(0.9).truncationMode(.middle).layoutPriority(1)
                    Spacer(minLength:0)
                }.contentShape(Rectangle()).frame(height:32)
            }.buttonStyle(.plain).accessibilityLabel(project.name)
                .help(project.name+" · \(chats.count) sohbet"+(project.root.map {"\n"+$0.path} ?? ""))
            Button(action:search) {Image(systemName:"magnifyingglass").frame(width:21,height:27)}
                .buttonStyle(Action()).accessibilityLabel("Projede ara").help(project.name+" içinde ara")
            Button(action:start) {Image(systemName:"square.and.pencil").frame(width:21,height:27)}
                .buttonStyle(Action()).accessibilityLabel("Projede yeni sohbet").help(project.name+" içinde yeni sohbet")
            Menu {options} label:{Image(systemName:"ellipsis").frame(width:22,height:27)}
                .menuIndicator(.hidden).menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Proje seçenekleri")
        }.font(.system(size:12.5,weight:.medium)).padding(.horizontal,7)
            .foregroundStyle(current ? Color.sea:Color.bright.opacity(0.92))
            .surface(current ? .sea.opacity(0.06):.clear,9).contextMenu {options}
            .disabled(s.active)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:1) {
            header
            if !project.collapsed {
                VStack(alignment:.leading,spacing:1) {
                    if current && !s.thread.hasContent {
                        Label("Yeni sohbet",systemImage:"square.and.pencil").font(.system(size:12.5,weight:.medium))
                            .foregroundStyle(Color.sea).padding(.leading,11).frame(height:30)
                    } else if chats.isEmpty {
                        Button(action:start) {
                            Label("Sohbet başlat",systemImage:"plus").font(.system(size:12))
                                .foregroundStyle(Color.faint).padding(.horizontal,11).frame(height:28)
                        }.buttonStyle(Action()).disabled(s.active)
                    }
                    let recent=preview
                    ForEach(recent) {chat in ThreadRow(item:chat)}
                    if recent.count<chats.count {
                        Button(action:search) {
                            Text("Tümünü gör (\(chats.count))").font(.system(size:12)).foregroundStyle(Color.faint)
                                .padding(.horizontal,12).frame(height:27)
                        }.buttonStyle(Action()).disabled(s.active)
                    }
                }.padding(.leading,7).overlay(alignment:.leading) {Color.rule.frame(width:1)}.padding(.leading,11)
            }
        }.padding(.vertical,2)
            .alert("“\(project.name)” kaldırılsın mı?",isPresented:$removing){
                Button("Vazgeç",role:.cancel){}
                Button("Projeyi kaldır"){s.removeProject(project.id)}
            } message:{
                Text("Sohbetler projesiz olarak saklanır. Konuşmalar, arşiv durumu ve dosyalar korunur. Otomatik hafıza aynı çalışma klasöründeki diğer projesiz sohbetleri de kullanabilir.")
            }
    }
}

struct ProjectSidebar:View {
    @EnvironmentObject var s:Studio
    @State private var day=Date()
    private enum Period:String,CaseIterable {
        case pinned="Sabitlenenler",today="Bugün",yesterday="Dün",week="Son 7 gün",month="Son 30 gün",older="Daha eski"
    }
    private func periods(_ chats:[ThreadData]) -> [Period:[ThreadData]] {
        let calendar=Calendar.current, today=Calendar.current.startOfDay(for:day)
        let yesterday=calendar.date(byAdding:.day,value:-1,to:today) ?? today
        let week=calendar.date(byAdding:.day,value:-6,to:today) ?? yesterday
        let month=calendar.date(byAdding:.day,value:-29,to:today) ?? week
        return Dictionary(grouping:chats) {chat in
            if chat.pinned {return .pinned}
            if chat.modified >= today {return .today}
            if chat.modified >= yesterday {return .yesterday}
            if chat.modified >= week {return .week}
            return chat.modified >= month ? .month:.older
        }
    }
    private func create() {s.projectEditor=ProjectEditorRequest()}
    private var projectsHeader:some View {
        HStack {
            Text("PROJELER").smallTitle()
            Spacer()
            Button(action:create) {
                Image(systemName:"plus").font(.system(size:13,weight:.medium)).frame(width:26,height:25)
            }.buttonStyle(Action()).disabled(s.active).accessibilityLabel("Yeni proje").help("Yeni proje  ⇧⌘N")
        }.padding(.leading,9).padding(.trailing,3).foregroundStyle(Color.faint).padding(.bottom,3)
    }
    private func historyHeader(_ count:Int) -> some View {
        HStack(spacing:3) {
            Text("SOHBETLER").smallTitle()
            Spacer()
            Button {s.openHistory(.all,archived:true)} label:{
                Image(systemName:"archivebox").frame(width:26,height:25)
            }.buttonStyle(Action()).accessibilityLabel("Arşiv").help("Arşiv · \(count) sohbet")
            Button {s.openHistory(.all)} label:{
                Image(systemName:"clock.arrow.circlepath").frame(width:26,height:25)
            }.buttonStyle(Action()).accessibilityLabel("Tüm geçmiş").help("Tüm sohbet geçmişi")
        }.padding(.leading,9).padding(.trailing,3).font(.system(size:13)).foregroundStyle(Color.faint).disabled(s.active)
    }
    var body:some View {
        let all=[s.thread]+s.saved
        let chats=all.filter {$0.hasContent && $0.archived != true}.sorted {$0.modified>$1.modified}
        let groups=Dictionary(grouping:chats,by:\.projectID)
        let ungrouped=periods(groups[nil] ?? [])
        ScrollView {
            LazyVStack(alignment:.leading,spacing:1) {
                projectsHeader
                if s.projects.isEmpty {
                    Button(action:create) {
                        HStack(spacing:9) {
                            Image(systemName:"folder.badge.plus").font(.system(size:15))
                            Text("Proje oluştur").font(.system(size:13,weight:.medium))
                            Spacer()
                        }.padding(.horizontal,11).frame(height:35)
                            .foregroundStyle(Color.bright.opacity(0.86)).surface(.white.opacity(0.022),9,edge:.rule)
                    }.buttonStyle(Action()).disabled(s.active).help("Sohbetleri grupla veya bir çalışma klasörü seç")
                } else {
                    ForEach(s.orderedProjects) {project in
                        ProjectGroup(project:project,chats:groups[project.id] ?? [])
                    }
                }
                Rectangle().fill(Color.rule).frame(height:1).padding(.vertical,13)
                historyHeader(all.filter{$0.archived==true}.count)
                if ungrouped.isEmpty {
                    Text(s.projects.isEmpty ? "İlk sohbetin burada görünecek.":"Projesiz sohbetlerin burada görünür.")
                        .font(.system(size:12)).foregroundStyle(Color.faint).padding(.horizontal,10).padding(.top,6)
                }
                ForEach(Period.allCases,id:\.self) {period in
                    if let entries=ungrouped[period] {
                        Text(period.rawValue).foregroundStyle(Color.faint).font(.system(size:11.5,weight:.medium))
                            .padding(.leading,10).padding(.top,11).padding(.bottom,3)
                        ForEach(entries) {item in ThreadRow(item:item)}
                    }
                }
            }.padding(.vertical,5)
        }.scrollIndicators(.never)
            .onReceive(NotificationCenter.default.publisher(for:.NSCalendarDayChanged)) {_ in day=Date()}
            .onReceive(NotificationCenter.default.publisher(for:.NSSystemTimeZoneDidChange)) {_ in day=Date()}
            .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) {_ in day=Date()}
    }
}
