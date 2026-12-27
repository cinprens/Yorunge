import SwiftUI
import AppKit

struct Portrait: View {
    let name: String
    var size: CGFloat = 34
    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors:[Color(rgb:0xabfce4),Color(rgb:0x75c8c9)], startPoint:.topLeading,endPoint:.bottomTrailing))
            if let initial = name.first {
                Text(String(initial).uppercased(with:Locale(identifier:"tr_TR"))).font(.system(size:size * 0.43,weight:.semibold,design:.rounded))
            } else { Image(systemName:"person.fill").font(.system(size:size * 0.42)) }
        }.foregroundStyle(Color(rgb:0x123b43)).frame(width:size,height:size)
    }
}

struct Side:View {
    @EnvironmentObject var s:Studio
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:8) {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:39,height:39)
                Text("Yörünge").font(.system(size:21,weight:.semibold,design:.rounded)).tracking(-0.55)
            }.padding(.bottom,17).padding(.leading,3)
            Button {s.new();s.composerFocus=UUID()} label:{
                HStack(spacing:9){
                    Image(systemName:"plus").font(.system(size:14,weight:.semibold))
                    Text("Yeni sohbet").font(.system(size:13.5,weight:.semibold))
                    Spacer()
                    Text("⌘ N").font(.system(size:11,weight:.medium)).foregroundStyle(Color.ink.opacity(0.67))
                }.foregroundStyle(Color.ink).padding(.horizontal,13).frame(height:39)
            }.buttonStyle(Action(filled:true)).keyboardShortcut("n").disabled(s.active)
            Button {s.openHistory(s.currentScope)} label:{
                HStack(spacing:9) {
                    Image(systemName:"magnifyingglass").font(.system(size:13)).frame(width:16)
                    Text(s.currentProject == nil ? "Sohbetlerde ara":"Projede ara").font(.system(size:13))
                    Spacer()
                    Text("⌘ F").font(.system(size:11))
                }.foregroundStyle(Color.faint).padding(.horizontal,11).frame(height:35)
                    .surface(.white.opacity(0.025),10,edge:.rule)
            }.buttonStyle(Action()).padding(.top,10).disabled(s.active)
            Button {s.openSemantic(s.currentScope)} label:{
                HStack(spacing:9) {
                    Image(systemName:"brain.head.profile").font(.system(size:14))
                    Text("Anlam araması").font(.system(size:13,weight:.medium))
                    Spacer()
                    Text("⇧ ⌘ F").font(.system(size:11)).foregroundStyle(Color.dim)
                }.foregroundStyle(Color.lilac).padding(.horizontal,11).frame(height:35)
                  .surface(.lilac.opacity(0.05),10,edge:.lilac.opacity(0.1))
            }.buttonStyle(Action()).keyboardShortcut("f",modifiers:[.command,.shift]).disabled(s.active)
                .help("Bu Mac’te BGE-M3 ile sohbetlerde benzer anlamları ara").padding(.top,7)
            Button {s.showVisuals=true} label:{
                HStack(spacing:7) {
                    Image(systemName:"chart.xyaxis.line").font(.system(size:14)).frame(width:16)
                    Text("Grafikler ve şemalar").font(.system(size:13,weight:.medium)).lineLimit(1).minimumScaleFactor(0.9).layoutPriority(1)
                    Spacer(minLength:0)
                    Image(systemName:"chevron.right").font(.system(size:10,weight:.semibold))
                }.foregroundStyle(Color.sea).padding(.horizontal,11).frame(height:35)
                    .surface(.sea.opacity(0.05),10,edge:.sea.opacity(0.10))
            }.buttonStyle(Action()).disabled(s.active).padding(.top,7).help("Örnek görselleri incele ve sohbette kullan")
            ProjectSidebar().frame(minHeight:104).padding(.top,12)
            ScrollView {
                VStack(alignment:.leading,spacing:0) {
                    utilityLinks
                }
            }.frame(maxHeight:286).layoutPriority(1).scrollBounceBehavior(.basedOnSize)
            profileLink
        }.padding(.horizontal,15).padding(.top,43).padding(.bottom,14)
            .frame(width:262).background(Color.rail)
    }
    @ViewBuilder private var utilityLinks:some View {
            Button {s.openBrain()} label:{
                HStack(spacing:9) {
                    Image(systemName:"point.3.connected.trianglepath.dotted").foregroundStyle(Color.lilac).frame(width:17)
                    Text("Proje Beyni").font(.system(size:13,weight:.medium))
                    Spacer()
                    Text("⇧ ⌘ B").font(.system(size:11)).foregroundStyle(Color.faint)
                }.padding(.horizontal,10).frame(height:34).surface(.lilac.opacity(0.055),9,edge:.lilac.opacity(0.12))
            }.buttonStyle(Action()).disabled(s.active).padding(.top,7)
                .help("Dosya haritası, proje notları ve Kanıt Denetçisi")
            Button {s.showTimeMachine=true} label:{
                HStack(spacing:9) {
                    Image(systemName:"clock.arrow.circlepath").foregroundStyle(Color.sea).frame(width:17)
                    Text("Zaman Makinesi").font(.system(size:13,weight:.medium))
                    Spacer()
                    Text("⇧ ⌘ T").font(.system(size:11)).foregroundStyle(Color.faint)
                }.padding(.horizontal,10).frame(height:34).surface(.sea.opacity(0.055),9,edge:.sea.opacity(0.12))
            }.buttonStyle(Action()).disabled(s.active || s.skillBusy).padding(.top,7)
                .help("Proje sürümlerini bu Mac’te sakla ve karşılaştır")
            PersonalLink().padding(.top,7)
            ToolLink().padding(.top,7)
            KitchenLink(kitchen:s.kitchen).padding(.top,7)
            SkillLink(book:s.skills).padding(.top,7)
            PerformanceLink(store:s.performance).padding(.top,6)
    }
    @ViewBuilder private var profileLink:some View {
            Rectangle().fill(Color.rule).frame(height:1).padding(.top,17).padding(.bottom,12)
            Button {s.settingsPage = .connections} label:{
                HStack(spacing:11) {
                    Portrait(name:s.profile.name)
                    VStack(alignment:.leading,spacing:3) {
                        Text(s.profile.name.isEmpty ? "Profilim" : s.profile.name).lineLimit(1).font(.system(size:14,weight:.semibold))
                        Text("Ayarlar").font(.system(size:11.5)).foregroundStyle(Color.faint)
                    }
                    Spacer()
                    if s.updates.pending {
                        Image(systemName:"arrow.down.circle.fill").foregroundStyle(Color.sea).help("EVREN CLI güncellemesi var")
                    }
                    Image(systemName:"gearshape").foregroundStyle(Color.dim).font(.system(size:15))
                }.padding(.horizontal,8).frame(height:52)
            }.buttonStyle(Action()).disabled(s.active).help("Ayarlar  ⌘,").accessibilityLabel("Ayarlar")
    }
}

struct Starter: View {
    @EnvironmentObject var s:Studio
    let icon:String, title:String, detail:String, prompt:String
    let color:Color
    var requiresFolder=true
    @State private var hovering=false
    var body:some View {
        Button {
            guard !s.active else {return}
            if requiresFolder && s.thread.root == nil {s.pickFolder()}
            guard !requiresFolder || s.thread.root != nil else {return}
            if !s.thread.draft.isEmpty { s.thread.draft += "\n" }
            s.thread.draft += prompt
            s.composerFocus = UUID()
        } label:{
            VStack(alignment:.leading,spacing:0) {
                HStack {
                    Image(systemName:icon).font(.system(size:16,weight:.medium)).foregroundStyle(color)
                    Spacer()
                    Image(systemName:"arrow.up.right").font(.system(size:11,weight:.medium)).foregroundStyle(hovering ? color:.faint.opacity(0.68))
                }.frame(height:20)
                Text(title).font(.system(size:14,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.86).padding(.top,13)
                Text(detail).foregroundStyle(Color.faint).lineLimit(1).minimumScaleFactor(0.84).font(.system(size:12)).padding(.top,4)
            }.padding(.horizontal,16).padding(.vertical,15).frame(maxWidth:.infinity,alignment:.leading)
                .background(LinearGradient(colors:[color.opacity(hovering ? 0.13:0.055),Color.surface.opacity(0.42)],
                                           startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:15))
                .surface(.clear,15,edge:hovering ? color.opacity(0.45):Color.rule)
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover{hovering=$0}.animation(.easeOut(duration:0.13),value:hovering)
            .help((requiresFolder && s.thread.root == nil ? "Klasör seçip taslağa ekle":"Taslağa ekle")+"\n"+prompt)
    }
}

struct Welcome: View {
    @EnvironmentObject var s:Studio
    private var greeting: String {
        let hour = Calendar.current.component(.hour,from:Date())
        switch hour {
        case 5..<12: return "Günaydın"
        case 18..<23: return "İyi akşamlar"
        default: return "Merhaba"
        }
    }
    private var teamStarter:String {
        guard s.nativeAgentMode else {return "İki yardımcı çağır"}
        switch s.teamSettings.mode {
        case .solo: return "Görevi planla"
        case .manual: return s.teamSettings.selected.count==1 ? "Uzmana danış":"Ekibe danış"
        case .auto: return "İki uzman çağır"
        }
    }
    private var parallelPrompt:String {
        if s.nativeAgentMode && s.teamSettings.mode != .auto {
            let subject=s.thread.root==nil ? "Basit bir alışkanlık takip uygulaması":"Bu proje"
            if s.teamSettings.mode == .solo {
                return subject+" için tek başına kısa bir geliştirme planı hazırla. Dosya değiştirme, komut çalıştırma."
            }
            let roles=s.teamSettings.selected.map(\.title).joined(separator:" ve ")
            return subject+" için seçtiğim uzman ekibini kullan ("+roles+"). Her birinden alanına göre bir öneri al, raporları özetle. Dosya değiştirme, komut çalıştırma."
        }
        let start=s.evrenAgentMode
            ? "EVREN’in task aracıyla aynı turda iki ayrı explore yardımcısını paralel çağır."
            : "İki yardımcıyı aynı anda çağır."
        if s.thread.root == nil {
            return start+" Basit bir görev takip uygulaması için biri temel özellikleri, diğeri test senaryolarını önersin. Raporlarını kısa bir planda birleştir."
        }
        return start+" Biri projenin yapısını, diğeri testleri incelesin. Bulguları değerlendir ve kısa bir plan sun."
    }
    private var starters:some View {
        HStack(spacing:12) {
            Starter(icon:"folder",title:"Projeyi tanı",detail:"Yapıyı ve amacı özetle",
                    prompt:"Klasör yapısını ve varsa README dosyasını incele. Projenin amacını ve nereden başlayabileceğimi kısaca anlat.",color:.sea)
            if s.agentMode {
                Starter(icon:s.teamSettings.mode == .solo ? "checklist":"person.2",title:teamStarter,
                        detail:s.thread.root == nil ? "Örnek bir görev dene":"Projeyi değerlendir",
                        prompt:parallelPrompt,color:.lilac,requiresFolder:false)
                Starter(icon:"doc.badge.plus",title:"Dosya oluştur",
                        detail:s.autoApprovalEnabled ? "Üç öneri hazırla":"Önerileri onayıma sun",
                        prompt:s.autoApprovalEnabled
                            ? "Proje yapısını incele. Üç geliştirme önerisini ONERILER.md adlı yeni bir dosyaya yaz."
                            : "Proje yapısını incele. ONERILER.md adlı yeni bir dosya için üç geliştirme önerisi yaz ve oluşturmak üzere onayıma sun.",color:.peach)
            } else {
                Starter(icon:"chevron.left.forwardslash.chevron.right",title:"Kodu incele",detail:"Olası hataları bul",
                        prompt:"Kodu incele. Öncelikli hataları dosya ve satır numarasıyla göster. Doğrulayamadığın noktaları ayrıca belirt.",color:.lilac)
                Starter(icon:"list.bullet.rectangle",title:"Plan oluştur",detail:"Adımları önceliklendir",
                        prompt:"Seçili klasörü incele. Test kapsamını güçlendirmek için öncelik sırasına göre kısa bir plan hazırla.",color:.peach)
            }
        }
    }
    private var connect:some View {
        VStack(spacing:12) {
            Text(s.helper).font(.system(size:13)).foregroundStyle(Color.faint)
                .multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
            HStack(spacing:10) {
                if s.unslothChanged {Button("Yeni sohbet başlat"){s.new()}}
                if s.usesLMStudio && s.canStart {
                    Button(s.startBusy ? "Başlatılıyor…" : "Sunucuyu başlat"){s.startServer()}.disabled(s.startBusy)
                } else if s.usesLMStudio && s.onMac {
                    Button("LM Studio’yu aç"){NSWorkspace.shared.open(URL(fileURLWithPath:"/Applications/LM Studio.app"))}
                }
                Button {s.settingsPage = .connections} label:{
                    Label("Bağlantı ayarları",systemImage:"slider.horizontal.3").padding(.horizontal,14).frame(height:33)
                        .surface(.white.opacity(0.04),9,edge:.rule)
                }.buttonStyle(Action())
            }
        }.padding(14).frame(maxWidth:.infinity,minHeight:98).surface(.surface.opacity(0.6),14,edge:.rule)
    }
    var body:some View {
        GeometryReader { geo in
            let h = geo.size.height
            let compact = h < 635
            ScrollView {
                VStack(spacing:0) {
                    Spacer(minLength:0)
                    Orbit().equatable().frame(height:min(234,max(145,h*0.297)))
                    Group {
                        if s.profile.name.isEmpty {
                            Text("Hoş geldin")
                        } else {
                            Text(greeting + ", ") + Text(verbatim:s.profile.name).foregroundColor(.sea)
                        }
                    }.font(.system(size:compact ? 32:39,weight:.semibold,design:.rounded)).tracking(-1.2)
                        .lineLimit(1).minimumScaleFactor(0.54).padding(.horizontal,27).padding(.top,compact ? -10:-7)
                    Text(s.currentProject.map {"“" + $0.name + "” projesinde ne yapalım?"} ?? "Bugün ne üzerinde çalışalım?").lineLimit(1).truncationMode(.middle).padding(.horizontal,25).font(.system(size:compact ? 15:16)).foregroundStyle(Color.faint)
                        .padding(.top,8)
                    VStack(spacing:compact ? 14:19) {
                        Composer()
                        if s.ready {starters.disabled(s.active)} else {connect}
                    }.frame(maxWidth:718).padding(.horizontal,geo.size.width < 620 ? 12:32).padding(.top,compact ? 23:32)
                    Spacer(minLength:15)
                    Spacer(minLength:0).frame(height:min(84,max(0,(h-555)*0.39)))
                }.frame(maxWidth:.infinity,minHeight:h)
            }.scrollBounceBehavior(.basedOnSize)
        }
    }
}

private struct ApprovalControl:View {
    @EnvironmentObject private var s:Studio
    @State private var open=false
    private var enabled:Bool {s.autoApprovalEnabled}
    private var icon:String {enabled ? "checkmark.shield.fill":s.safeTerminalEnabled ? "checkmark.shield":"shield"}
    private var tint:Color {enabled || s.safeTerminalEnabled ? .sea:.bright}
    private var issue:String? {
        if enabled {return nil}
        if s.active {return "Otomatik onayı görev bittikten sonra açabilirsin."}
        return s.autoApprovalIssue
    }
    private var status:String {
        let files=enabled ? "Dosya ve test onayı açık · \(s.autoApprovalCount) işlem onaylandı":"Dosya değişikliklerinde sor"
        return files+" · "+s.terminalPolicy
    }
    private func rule(_ image:String,_ text:String, color:Color = .faint)->some View {
        HStack(alignment:.firstTextBaseline,spacing:9) {
            Image(systemName:image).frame(width:16).foregroundStyle(color)
            Text(verbatim:text).lineSpacing(2).fixedSize(horizontal:false,vertical:true)
        }
    }
    private var fileControls:some View {
        let reason=issue
        return Group {
            HStack {
                Label("Dosya ve test onayı",systemImage:"doc.badge.gearshape").font(.system(size:14,weight:.semibold))
                Spacer()
                Text(enabled ? "Açık · \(s.autoApprovalCount) işlem":"Kapalı").fontWeight(.semibold).foregroundStyle(tint)
                    .padding(.horizontal,8).padding(.vertical,3).surface(tint.opacity(0.09),7)
            }
            rule("text.bubble","Mesajın ve sohbetin son kısmı kayıtlı modele ayrıca gönderilir. Kontrolcü amacını koruyarak mesajını baştan yazabilir. Planı ve önerilen değişiklikleri de inceler.",color:.lilac)
            rule("doc.badge.plus","Denetimden geçen .html, .htm, .css, .md ve .txt dosyaları otomatik oluşturulabilir veya düzenlenebilir. Dosya başına sınır 32 KiB.")
            rule("checklist","Yalnızca bu izinle yazılan HTML sayfalarının önizleme testleri otomatik başlayabilir.")
            Text("Dosya ve test izni yalnızca bu sohbet ve proje için geçerli. Uygulamayı kapatınca sıfırlanır.")
                .foregroundStyle(Color.faint).fixedSize(horizontal:false,vertical:true)
            if let reason {
                rule("info.circle",reason,color:.peach).foregroundStyle(Color.peach)
            }
            Button {
                s.setAutoApproval(!enabled)
                open=false
            } label:{
                Text(enabled ? "Dosya ve testlerde sor":"Dosya ve testleri otomatik onayla")
                    .font(.system(size:13,weight:.semibold)).foregroundStyle(Color.ink)
                    .frame(maxWidth:.infinity).frame(height:34)
            }.buttonStyle(Action(filled:true)).disabled(reason != nil).opacity(reason == nil ? 1:0.45)
        }
    }
    private var panel:some View {
        VStack(alignment:.leading,spacing:10) {
            if let root=s.thread.root {
                Label {Text(verbatim:root.path).lineLimit(1).truncationMode(.middle)}
                    icon:{Image(systemName:"folder")}
                    .foregroundStyle(Color.faint).help(root.path)
                Divider()
            }
            Toggle(isOn:Binding(get:{s.safeTerminalEnabled},set:{s.setSafeTerminal($0)})) {
                Label("Güvenli terminal",systemImage:"terminal")
                    .font(.system(size:14,weight:.semibold))
            }.toggleStyle(.switch).tint(Color.sea).disabled(s.showConsent || (s.active && !s.safeTerminalEnabled))
            rule("eye","pwd, ls, cat ve basit aramalar seçili projede otomatik çalışır. Gizli dosyalar atlanır. Çıktıyı seçtiğin model görür.",color:.sea)
            rule("hand.raised","Diğer komutlar için sana sorulur. Terminalin ağ erişimi kapalı kalır. Bu tercih kaydedilir.",color:.peach)
            if s.active && !s.safeTerminalEnabled {
                Text("Güvenli terminali görev bitince açabilirsin.").foregroundStyle(Color.peach)
            }
            if s.nativeAgentMode && !s.taskApprovalActive {
                Divider()
                fileControls
            }
        }.font(.system(size:12)).foregroundStyle(Color.bright).padding(16)
            .frame(width:364).background(Color.rail).preferredColorScheme(.dark)
    }
    private var taskControl:some View {
        let count=s.taskAutoCount
        let description="Bu görevde tek dosya için otomatik onay açık. \(count) işlem otomatik onaylandı."
        return Button {s.cancelTaskApproval()} label:{
            ViewThatFits(in:.horizontal) {
                HStack(spacing:6) {
                    Label("Bu görev · \(count) onay",systemImage:"checkmark.shield.fill")
                    Image(systemName:"xmark.circle")
                }.fixedSize()
                Label("İzni kaldır",systemImage:"xmark.shield.fill").fixedSize()
                Image(systemName:"xmark.shield.fill").frame(width:15)
            }.font(.system(size:12,weight:.medium)).monospacedDigit()
                .foregroundStyle(Color.lilac).padding(.horizontal,8).frame(height:28)
                .surface(.lilac.opacity(0.13),8,edge:.lilac.opacity(0.3))
        }.buttonStyle(Action())
            .accessibilityLabel("Bu görev için otomatik onayı kapat").accessibilityValue(description)
            .help(description + " Sonraki adımlarda tekrar sorulması için tıkla.")
    }
    private var sessionControl:some View {
        Button {open.toggle()} label:{
            ViewThatFits(in:.horizontal) {
                HStack(spacing:5) {
                    Image(systemName:icon)
                    Text(enabled ? "Otomatik onay · \(s.autoApprovalCount)":s.safeTerminalEnabled ? "Güvenli terminal":"Her seferinde sor")
                    Image(systemName:"chevron.down").font(.system(size:9))
                }.fixedSize()
                Label(enabled ? "Otomatik":s.safeTerminalEnabled ? "Güvenli":"Elle onay",systemImage:icon).fixedSize()
                Image(systemName:icon).frame(width:15)
            }.font(.system(size:12,weight:.medium)).monospacedDigit()
                .foregroundStyle(tint).padding(.horizontal,8).frame(height:28)
                .surface(tint.opacity(enabled ? 0.13:0.035),8,edge:enabled ? .sea.opacity(0.3):.rule)
        }.buttonStyle(Action())
            .accessibilityLabel("Otomatik onay ayarları").accessibilityValue(status)
            .help("Onay ayarları · "+status)
            .popover(isPresented:$open,arrowEdge:.bottom){panel}
            .onChange(of:s.previewScope){_,_ in open=false}
            .onChange(of:enabled){_,_ in open=false}
    }
    var body:some View {
        Group {
            if s.taskApprovalActive {taskControl}
            sessionControl
        }.onChange(of:s.taskApprovalActive){_,_ in open=false}
    }
}

struct Composer:View {
    @EnvironmentObject var s:Studio
    @EnvironmentObject var preview:PreviewSession
    @FocusState private var focused:Bool
    private var empty: Bool {s.currentPrompt.isEmpty || s.importingImages}
    private var hasPosts: Bool {!s.thread.messages.isEmpty}
    private var folderSelector:some View {
        HStack(spacing:0) {
            Button {s.pickFolder()} label:{
                HStack(spacing:6) {
                    Image(systemName:s.thread.root == nil ? "folder.badge.plus" : "folder.fill").font(.system(size:13))
                    Text(s.thread.root?.lastPathComponent ?? "Klasör seç").lineLimit(1).truncationMode(.middle)
                }.padding(.horizontal,9).frame(height:29)
            }.buttonStyle(Action()).keyboardShortcut("o")
                .help(s.thread.root?.path ?? "Proje klasörü seç  ⌘O")
            if s.thread.root != nil {
                Button {s.folder(nil)} label:{Image(systemName:"xmark").font(.system(size:10)).frame(width:20,height:24)}
                    .buttonStyle(Action()).padding(.trailing,3).help("Klasörü kaldır")
            }
        }.foregroundStyle(s.thread.root == nil ? Color.bright.opacity(0.92):.sea)
            .surface(.white.opacity(0.035),9,edge:.rule).disabled(s.active)
    }
    private var controls:some View {
        let local=s.pendingTool
        return HStack(spacing:preview.isOpen ? (s.nativeAgentMode ? 4:6):10) {
            folderSelector.layoutPriority(preview.isOpen && s.thread.root == nil ? 1:0)
            Rectangle().fill(Color.rule).frame(width:1,height:16)
            if s.local || s.isUnsloth {AgentModePicker()}
            else {
                Label("Plan · Salt okunur",systemImage:"eye").foregroundStyle(Color.faint).fixedSize().help(s.helper)
            }
            if s.agentMode {ApprovalControl()}
            if s.autoRecallActive {
                Button {s.settingsPage = .profile} label:{
                    HStack(spacing:5) {
                        Image(systemName:"brain.head.profile")
                        if !preview.isOpen {Text("Hafıza")}
                    }.fixedSize().foregroundStyle(Color.lilac).padding(.horizontal,8).frame(height:27)
                        .surface(.lilac.opacity(0.08),8)
                }.buttonStyle(Action()).disabled(s.active)
                    .help("Qwen hafızası açık. Adın ve ilgili geçmiş konuşmalar otomatik eklenir. Ayarları aç.")
            }
            if !s.active {VisualMenu()}
            if s.sharesProfile {
                Image(systemName:"person.crop.circle.badge.checkmark").foregroundStyle(Color.sea)
                    .help("Yerel modele adın ve kişisel notların da gönderilecek.")
            }
            Spacer(minLength:0)
            if s.active {
                if !preview.isOpen || !s.nativeAgentMode || s.recalling || s.checkingPrompt {
                    Text(s.phase).lineLimit(1).foregroundStyle(Color.sea)
                }
                Button {s.stop()} label:{
                    Image(systemName:"stop.fill").font(.system(size:14)).frame(width:36,height:36)
                        .foregroundStyle(Color.ink).background(Color.peach,in:Circle())
                }.buttonStyle(.plain).help("Durdur").keyboardShortcut(.escape,modifiers:[]).accessibilityLabel("Durdur")
            } else {
                if local==nil && !preview.isOpen && (!empty || !hasPosts) {
                    ViewThatFits {Text("⇧ ↩  Yeni satır").fixedSize().font(.system(size:11)).foregroundStyle(Color.faint);Color.clear.frame(width:0,height:0)}
                }
                Button {s.send()} label:{
                    Image(systemName:local==nil ? "arrow.up":"bolt.fill").font(.system(size:17,weight:.bold)).frame(width:36,height:36)
                        .foregroundStyle(Color.ink).background(Color.sea.opacity(empty ? 0.62:1),in:Circle())
                }.buttonStyle(.plain).disabled(empty || (local==nil && (s.unslothChanged || (s.isUnsloth && s.settingUpUnsloth))))
                    .keyboardShortcut(.return,modifiers:.command)
                    .help(local==nil ? "Gönder  ↩":"Bu Mac’te aç  ↩")
                    .accessibilityLabel(local==nil ? "Gönder":"Yerel aracı aç")
            }
        }.font(.system(size:12,weight:.medium))
    }
    var body:some View {
        VStack(spacing:10) {
            if !s.note.isEmpty {
                HStack {Text(s.note).foregroundStyle(Color.peach).textSelection(.enabled);Spacer();Button("Kapat"){s.note=""}}.font(.callout)
            }
            if s.unslothChanged && hasPosts {
                HStack {
                    Text("Unsloth profili artık bu sohbetle eşleşmiyor.").foregroundStyle(Color.peach)
                    Spacer()
                    if s.unslothProfile == nil {Button("Bağlantıları aç"){s.settingsPage = .connections}}
                    else {Button("Yeni sohbet başlat"){s.new()}}
                }.font(.callout)
            }
            VStack(alignment:.leading,spacing:hasPosts ? 10:15){
                AttachmentStrip()
                TextField("",text:$s.thread.draft,prompt:Text("Bir soru sor veya bir görev yaz…").foregroundColor(Color.faint),axis:.vertical)
                    .lineLimit(2...7).font(.system(size:16)).textFieldStyle(.plain).focused($focused)
                    .accessibilityLabel("Mesaj").disabled(s.recalling || s.checkingPrompt)
                    .onKeyPress(.return,phases:.down){key in
                        guard !preview.expanded else {return .ignored}
                        if key.modifiers.contains(.shift) || key.modifiers.contains(.option) {
                            guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView else {return .ignored}
                            editor.insertText("\n",replacementRange:editor.selectedRange())
                            return .handled
                        }
                        s.send(); return .handled
                    }.padding(.horizontal,6).padding(.top,5)
                if s.active && !empty && !s.recalling && !s.checkingPrompt {
                    Text("Bu mesaj henüz gönderilmedi. Görev bitince gönderebilirsin.")
                        .font(.system(size:12)).foregroundStyle(Color.faint).padding(.horizontal,6)
                }
                if let request=s.pendingTool {
                    HStack(spacing:7) {
                        Image(systemName:"bolt.fill")
                        Text(verbatim:request.hint).fontWeight(.semibold).lineLimit(1)
                        Spacer()
                        Text("Yerel · Modele gönderilmez  ↩").foregroundStyle(Color.faint)
                    }.foregroundStyle(Color.sea).font(.system(size:12)).padding(.horizontal,8)
                    Divider().opacity(0.72)
                } else if s.nativeAgentMode {
                    GenerationBar()
                    Divider().opacity(0.72)
                }
                controls
            }.padding(15)
                .background(LinearGradient(colors:[Color(rgb:0x1a222e),Color(rgb:0x161e29)],startPoint:.top,endPoint:.bottom),
                            in:RoundedRectangle(cornerRadius:21,style:.continuous))
                .overlay(RoundedRectangle(cornerRadius:21,style:.continuous)
                    .strokeBorder(LinearGradient(colors:[.sea.opacity(focused ? 0.48:0.28),.white.opacity(0.105),.lilac.opacity(focused ? 0.37:0.21)],
                                                 startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:1))
                .shadow(color:.black.opacity(0.15),radius:18,y:7)
        }.modifier(AttachmentInput(focused:focused))
            .onChange(of:s.thread.id,initial:true){_,_ in focused = !preview.expanded}
            .onChange(of:s.composerFocus){_,_ in focused = !preview.expanded}
            .onChange(of:preview.expanded){_,full in if full {focused=false}}
    }
}
