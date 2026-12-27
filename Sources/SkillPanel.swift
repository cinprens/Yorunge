import SwiftUI
import AppKit

// The library follows the current conversation's scope. Never render a
// storage identifier or a scope digest in place of the visible project name.
struct SkillLink:View {
    @EnvironmentObject var s:Studio
    @ObservedObject var book:SkillBook
    @Environment(\.openWindow) private var openWindow
    var body:some View {
        let count=book.entries.filter{$0.scope == s.skillScope && $0.status == .pending}.count
        Button {openWindow(id:"skills")} label:{
            HStack(spacing:9) {
                Image(systemName:"books.vertical").font(.system(size:14,weight:.medium))
                    .frame(width:17).foregroundStyle(Color.lilac)
                Text("Beceri kütüphanesi").font(.system(size:13,weight:.medium)).lineLimit(1)
                Spacer(minLength:2)
                if s.skillBusy {ProgressView().controlSize(.mini)}
                else if count>0 {
                    Text("\(count)").font(.system(size:11,weight:.semibold)).monospacedDigit()
                        .foregroundStyle(Color.lilac).padding(.horizontal,6).frame(height:19).surface(.lilac.opacity(0.12),7)
                }
                Image(systemName:"arrow.up.right").font(.system(size:10))
            }.padding(.horizontal,10).frame(height:34)
                .surface(.white.opacity(0.035),9,edge:.rule)
        }.buttonStyle(Action()).help("Beceri kütüphanesi  ⇧⌘K")
            .accessibilityLabel("Beceri kütüphanesi").accessibilityValue("\(count) öneri")
    }
}

struct TeachSkillButton:View {
    @EnvironmentObject var s:Studio
    @ObservedObject var book:SkillBook
    let postID:UUID
    @State private var explaining=false
    var body:some View {
        if !book.storage.busy,s.canTeachSkill { teach }
    }
    private var teach:some View {
        Button {explaining=true} label:{
            Label("İşe yaradı · Beceri çıkar",systemImage:"hand.thumbsup")
                .font(.system(size:12,weight:.medium)).foregroundStyle(Color.lilac)
                .padding(.horizontal,11).frame(height:30).surface(.lilac.opacity(0.06),9,edge:.lilac.opacity(0.13))
        }.buttonStyle(Action()).disabled(s.skillBusy || s.active || !s.canTeachSkill)
            .help("Son yanıttaki yöntemi Muşmula ile incele")
            .popover(isPresented:$explaining) {
                VStack(alignment:.leading,spacing:12) {
                    Label("Bu yöntem işe yaradı mı?",systemImage:"sparkles")
                        .font(.system(size:16,weight:.semibold,design:.rounded)).foregroundStyle(Color.lilac)
                    Text("Onaylarsan son istek ve yanıttan alıntılar, araç adları, test durumu ve varsa yöntem, beceri çıkarma ve Muşmula denetimi için aynı Unsloth modeline yeniden gönderilebilir.")
                    Text("Geri bildirimin bir test sonucu sayılmaz. Dosya veya komut izni vermez.")
                        .foregroundStyle(Color.faint)
                    HStack {
                        Spacer()
                        Button("Vazgeç"){explaining=false}.keyboardShortcut(.cancelAction)
                        Button("İşe yaradı, incele") {
                            explaining=false
                            guard s.canTeachSkill, s.thread.messages.last?.id == postID else {return}
                            s.teachLastSkill()
                        }.buttonStyle(.borderedProminent).tint(.sea).foregroundStyle(Color.ink)
                            .disabled(s.thread.messages.last?.id != postID || !s.canTeachSkill)
                    }
                }.font(.system(size:13)).lineSpacing(3).padding(18).frame(width:356)
                    .fixedSize(horizontal:false,vertical:true).background(Color.rail).preferredColorScheme(.dark)
            }
    }
}

struct SkillNotice:View {
    @EnvironmentObject var s:Studio
    @Environment(\.openWindow) private var openWindow
    var inLibrary=false
    var body:some View {
        let text=s.skillNotice.isEmpty ? "Muşmula beceriyi inceliyor…":s.skillNotice
        HStack(spacing:8) {
            if s.skillBusy {ProgressView().controlSize(.mini)}
            else {Image(systemName:"books.vertical").foregroundStyle(Color.lilac)}
            Text(verbatim:text).lineLimit(inLibrary ? 3:2).help(text)
            Spacer(minLength:0)
            if s.skillBusy {
                Button("Durdur"){s.cancelLearning()}.accessibilityLabel("Beceri incelemesini durdur")
            } else {
                if !inLibrary {
                    Button {openWindow(id:"skills")} label:{
                        Image(systemName:"arrow.up.right.square").frame(width:22,height:22)
                    }.accessibilityLabel("Beceri kütüphanesini aç").help("Beceri kütüphanesini aç")
                }
                Button {s.skillNotice=""} label:{
                    Image(systemName:"xmark").font(.system(size:11,weight:.medium)).frame(width:22,height:22)
                }.accessibilityLabel("Bildirimi kapat")
            }
        }.font(.system(size:12,weight:.medium)).buttonStyle(.plain)
            .padding(.horizontal,12).padding(.vertical,7).surface(.lilac.opacity(0.06),10,edge:.lilac.opacity(0.14))
    }
}

private extension SkillMode {
    var caption:String {
        switch self {
        case .manual:return "Manuel"
        case .balanced:return "Dengeli"
        case .automatic:return "Otomatik"
        }
    }
    var symbol:String {
        switch self {
        case .manual:return "hand.tap"
        case .balanced:return "slider.horizontal.3"
        case .automatic:return "sparkles"
        }
    }
    var explanation:String {
        switch self {
        case .manual:return "Yalnızca “İşe yaradı” dediğin yanıtlardan öneri hazırlanır. Hangilerini etkinleştireceğini sen seçersin."
        case .balanced:return "Başarılı testlerden sonra öneriler hazırlanır. Hangilerini etkinleştireceğini sen seçersin."
        case .automatic:return "Muşmula’nın uygun bulduğu bir yöntem, iki bağımsız testle doğrulanırsa otomatik etkinleşir."
        }
    }
}

private extension SkillState {
    var caption:String {
        switch self {
        case .pending:return "Öneri"
        case .active:return "Etkin"
        case .paused:return "Duraklatıldı"
        }
    }
    var tint:Color {
        switch self {
        case .pending:return .lilac
        case .active:return .sea
        case .paused:return .faint
        }
    }
}

private extension SkillProof {
    var caption:String {
        switch self {
        case .preview:return "Önizleme testi geçti"
        case .visual:return "Görsel test doğrulandı"
        case .user:return "Sen “İşe yaradı” dedin"
        }
    }
}

private struct SkillMascot:View {
    let size:CGFloat
    private static let portrait=Bundle.main.url(forResource:"Musmula",withExtension:"png").flatMap(NSImage.init(contentsOf:))
    var body:some View {
        ZStack {
            Circle().fill(RadialGradient(colors:[Color.lilac.opacity(0.2),.clear],center:.center,
                                        startRadius:0,endRadius:size/2))
            Ellipse().stroke(Color.sea.opacity(0.34)).frame(width:size*1.04,height:size*0.32).rotationEffect(.degrees(-23))
            Image(systemName:"sparkle").font(.system(size:size*0.13)).foregroundStyle(Color.sea).offset(x:-size*0.39,y:-size*0.29)
            Image(systemName:"sparkle").font(.system(size:size*0.085)).foregroundStyle(Color.lilac).offset(x:size*0.4,y:-size*0.25)
            if let picture=Self.portrait {
                Image(nsImage:picture).resizable().interpolation(.high).scaledToFit().shadow(color:.black.opacity(0.23),radius:4,y:5)
            } else {Image(systemName:"sparkles").font(.system(size:size*0.5)).foregroundStyle(Color.lilac)}
        }.frame(width:size,height:size).accessibilityHidden(true)
    }
}

private struct SkillModeMenu:View {
    @EnvironmentObject var s:Studio
    @ObservedObject var book:SkillBook
    let locked:Bool
    @State private var open=false
    @State private var choice:SkillMode = .manual
    private func row(_ mode:SkillMode)->some View {
        let selected=mode==choice
        return Button {choice=mode} label:{
            HStack(alignment:.top,spacing:11) {
                Image(systemName:mode.symbol).frame(width:18).foregroundStyle(selected ? Color.sea:.faint)
                VStack(alignment:.leading,spacing:4) {
                    Text(mode.caption).fontWeight(.semibold)
                    Text(mode.explanation).foregroundStyle(Color.faint).font(.system(size:12.5))
                        .fixedSize(horizontal:false,vertical:true)
                }
                Spacer(minLength:2)
                Image(systemName:selected ? "checkmark.circle.fill":"circle").foregroundStyle(selected ? Color.sea:.faint)
            }.padding(11).multilineTextAlignment(.leading)
                .surface(selected ? .sea.opacity(0.08):.field,10,edge:selected ? .sea.opacity(0.23):.rule)
        }.buttonStyle(Action()).accessibilityAddTraits(selected ? .isSelected:[])
    }
    var body:some View {
        Button {choice=book.mode;open=true} label:{
            HStack(spacing:8) {
                Image(systemName:book.mode.symbol).foregroundStyle(Color.lilac)
                Text("Öğrenme · "+book.mode.caption).fontWeight(.medium)
                Image(systemName:"chevron.down").font(.system(size:9,weight:.bold))
            }.padding(.horizontal,12).frame(height:33).surface(.field,10,edge:.rule)
        }.buttonStyle(Action()).help(book.mode.explanation).accessibilityLabel("Öğrenme ayarları")
            .accessibilityValue(book.mode.caption)
            .popover(isPresented:$open) {
                VStack(alignment:.leading,spacing:10) {
                    Text("Yörünge nasıl öğrensin?").font(.system(size:17,weight:.semibold,design:.rounded))
                    Text("Seçimin tüm projelerde geçerli. Her yöntem kendi projesinde kalır.")
                        .foregroundStyle(Color.faint).fixedSize(horizontal:false,vertical:true)
                    ForEach(SkillMode.allCases,id:\.self){mode in row(mode)}
                    Text("Öneri hazırlamak ve denetlemek için son istek ve yanıtın ilgili bölümleriyle araç adları kayıtlı Unsloth modeline yeniden gönderilebilir. Öğrenme, dosya veya terminal izinlerini değiştirmez.")
                        .font(.system(size:12)).lineSpacing(2).foregroundStyle(Color.faint).fixedSize(horizontal:false,vertical:true)
                    HStack {
                        Spacer()
                        Button("Vazgeç"){open=false}.keyboardShortcut(.cancelAction)
                        Button("Uygula"){s.setSkillMode(choice);open=false}
                            .buttonStyle(.borderedProminent).tint(.sea).foregroundStyle(Color.ink).disabled(locked)
                    }
                }.padding(18).frame(width:394).fixedSize(horizontal:false,vertical:true)
                    .background(Color.rail).preferredColorScheme(.dark)
            }
    }
}

private struct SkillDetail:View {
    let item:SkillEntry
    private func toolName(_ name:String)->String {
        switch name {
        case "task","delegate_task":return "Yardımcı ajan"
        case "todo_write":return "Görev planı"
        default:return Activity.title(name)
        }
    }
    private func measure(_ number:Int,_ title:String)->some View {
        HStack(spacing:6) {
            Text("\(number)").font(.system(size:15,weight:.semibold,design:.rounded)).monospacedDigit()
            Text(title).font(.system(size:11.5)).foregroundStyle(Color.faint)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private var origin:some View {
        HStack(spacing:8) {
            Text(item.status.caption).fontWeight(.semibold).foregroundStyle(item.status.tint)
                .padding(.horizontal,8).padding(.vertical,4).surface(item.status.tint.opacity(0.1),7)
            Text(item.sourceName)
            Text("·")
            if let proof=item.proof {
                Label(proof.caption,systemImage:proof == .user ? "hand.thumbsup":"checkmark.seal")
                    .foregroundStyle(Color.bright).fontWeight(.medium)
            } else {
                Label("Hazır beceri",systemImage:"books.vertical")
            }
            Spacer(minLength:3)
            Text(item.created,format:.dateTime.day().month(.abbreviated).year().locale(Locale(identifier:"tr_TR")))
        }.font(.system(size:12)).foregroundStyle(Color.faint)
    }
    private var review:some View {
        HStack(spacing:12) {
            SkillMascot(size:68)
            VStack(alignment:.leading,spacing:5) {
                Label("Muşmula’nın yorumu",systemImage:"checkmark.shield").fontWeight(.semibold).foregroundStyle(Color.lilac)
                Text(verbatim:item.feedback).fixedSize(horizontal:false,vertical:true).lineSpacing(3)
            }.frame(maxWidth:.infinity,alignment:.leading)
        }.padding(13).surface(.lilac.opacity(0.06),13,edge:.lilac.opacity(0.16))
    }
    private var steps:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("YÖNTEM").smallTitle().foregroundStyle(Color.faint)
            ForEach(item.recipe.steps.indices,id:\.self) { index in
                HStack(alignment:.top,spacing:10) {
                    Text("\(index+1)").font(.system(size:12,weight:.semibold,design:.rounded)).foregroundStyle(Color.sea)
                        .frame(width:21,height:21).background(Color.sea.opacity(0.09),in:Circle())
                    Text(verbatim:item.recipe.steps[index]).fixedSize(horizontal:false,vertical:true).lineSpacing(3).padding(.top,1)
                }
            }
            Divider()
            Label("Sonuç nasıl kontrol edilir?",systemImage:"checkmark.circle").fontWeight(.medium).foregroundStyle(Color.sea)
            Text(verbatim:item.recipe.check).fixedSize(horizontal:false,vertical:true).lineSpacing(3)
        }.padding(16).frame(maxWidth:.infinity,alignment:.leading).surface(.surface,13,edge:.rule)
    }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:13) {
                origin
                VStack(alignment:.leading,spacing:6) {
                    Text(verbatim:item.recipe.title).font(.system(size:21,weight:.semibold,design:.rounded))
                    Text(verbatim:item.recipe.trigger).foregroundStyle(Color.faint).lineSpacing(3)
                }.fixedSize(horizontal:false,vertical:true)
                if item.feedback.isEmpty {
                    Label("Türkçe uyarlama. Bu projede henüz doğrulanmadı.",systemImage:"info.circle")
                        .font(.system(size:12)).foregroundStyle(Color.faint)
                } else {review}
                steps
                HStack(spacing:8) {
                    measure(item.verified,"Bağımsız test")
                    measure(item.uses,"Kullanım").help("Yöntemin modelin bağlamına eklenme sayısı")
                    measure(item.successes,"Doğrulanan kullanım")
                }.padding(.horizontal,13).padding(.vertical,9).surface(.surface,11,edge:.rule)
                if !item.tools.isEmpty {
                    HStack(alignment:.firstTextBaseline,spacing:8) {
                        Label("Araçlar",systemImage:"wrench.and.screwdriver").fontWeight(.medium)
                        Text(verbatim:item.tools.map(toolName).joined(separator:"  ·  "))
                            .foregroundStyle(Color.faint).fixedSize(horizontal:false,vertical:true)
                    }.font(.system(size:12))
                }
            }.padding(.trailing,12).padding(.bottom,12).textSelection(.enabled)
        }.id(item.id)
    }
}

private struct ReadySkills:View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var book:SkillBook
    let project:String
    let scope:String
    let locked:Bool
    let added:(UUID)->Void
    @State private var selected=Set<String>()
    @State private var error=""

    private func add() {
        guard !locked else {return}
        do {
            let rows=try book.activateReady(selected,scope:scope)
            if let first=rows.first {added(first.id)}
            dismiss()
        } catch {self.error=error.localizedDescription}
    }
    private func card(_ recipe:SkillRecipe,existing:Bool)->some View {
        HStack(alignment:.top,spacing:10) {
            Toggle(recipe.title,isOn:Binding(get:{selected.contains(recipe.title)},set:{value in
                if value {selected.insert(recipe.title)} else {selected.remove(recipe.title)}
            })).toggleStyle(.checkbox).labelsHidden().disabled(existing)
            DisclosureGroup {
                VStack(alignment:.leading,spacing:6) {
                    ForEach(recipe.steps.indices,id:\.self) { i in
                        Text("\(i+1). \(recipe.steps[i])")
                    }
                    Text("Kontrol · "+recipe.check).foregroundStyle(Color.sea)
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,8)
            } label:{
                VStack(alignment:.leading,spacing:4) {
                    Text(recipe.title).fontWeight(.semibold)
                    Text(recipe.trigger).foregroundStyle(Color.faint)
                }
            }.fixedSize(horizontal:false,vertical:true)
            if existing {Text("Kayıtlı").font(.caption).foregroundStyle(Color.sea)}
        }.padding(12).surface(.surface,10,edge:.rule)
    }
    var body:some View {
        let packs=SkillPack.bundled
        let taken=book.existingTitles(scope:scope)
        let remaining=Set(packs.flatMap(\.recipes).map(\.title).filter{!taken.contains(ChatProject.nameKey($0))})
        let space=200-book.entries.count
        VStack(alignment:.leading,spacing:12) {
            Text("Hazır beceriler").font(.system(size:21,weight:.semibold,design:.rounded))
            Text("Seçtiklerin “\(project)” projesinde etkinleşir. Bu Türkçe uyarlamalar henüz projede sınanmadı. Adımları görmek için başlığı aç.").foregroundStyle(Color.faint)
            if packs.isEmpty {Text("Hazır beceri paketi okunamadı.").foregroundStyle(Color.peach)}
            ScrollView {
                VStack(alignment:.leading,spacing:8) {
                    ForEach(packs) {pack in
                        Text(pack.collection.rawValue).font(.headline).foregroundStyle(Color.lilac).padding(.top,6)
                        ForEach(pack.recipes,id:\.title) { recipe in
                            card(recipe,existing:taken.contains(ChatProject.nameKey(recipe.title)))
                        }
                    }
                }.padding(.trailing,10)
            }
            if !error.isEmpty {Text(error).foregroundStyle(Color.peach)}
            if !book.recall {Text("Becerileri kullan kapalı. Etkin kartlar da modele gönderilmez.").foregroundStyle(Color.peach)}
            HStack {
                Button(selected==remaining ? "Seçimi temizle":"Tümünü seç") {
                    selected=selected==remaining ? []:remaining
                }.disabled(remaining.isEmpty)
                Text("\(selected.count) seçili · \(space) boş yer").foregroundStyle(selected.count>space ? Color.peach:.faint)
                Spacer()
                Button("Vazgeç"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("Seçilenleri etkinleştir",action:add)
                    .buttonStyle(.borderedProminent).tint(.sea).foregroundStyle(Color.ink)
                    .disabled(locked || selected.isEmpty || selected.count>space)
            }
        }.padding(20).frame(width:620,height:510).background(Color.ink)
            .foregroundStyle(Color.bright).preferredColorScheme(.dark)
    }
}

struct SkillPanel:View {
    @EnvironmentObject var s:Studio
    @Environment(\.openWindow) private var openWindow
    @ObservedObject var book:SkillBook
    @ObservedObject var storage:SkillStorage
    @State private var search=""
    @State private var filter:SkillState?
    @State private var chosen:UUID?
    @State private var removing:SkillEntry?
    @State private var clearing=false
    @State private var information=false
    @State private var ready=false
    private var problem:String {storage.issue.isEmpty ? book.issue:storage.issue}
    private var occupied:Bool {
        s.active || s.skillBusy || s.showConsent || s.settingUpUnsloth || s.undoReview != nil || storage.busy
    }
    private var locked:Bool {occupied || !problem.isEmpty}
    private var visible:[SkillEntry] {
        guard let scope=s.skillScope else {return []}
        return book.entries.filter{$0.scope == scope}
    }
    private var name:String {
        if let project=s.currentProject {return project.name}
        return s.thread.root?.lastPathComponent ?? "Proje seçilmedi"
    }
    private func reset() {
        ready=false
        filter=nil
        search=""
        chosen=nil
        removing=nil
        clearing=false
    }
    private func selectFolder() {
        let picker=NSOpenPanel()
        picker.title="Beceri kütüphanesini nerede saklayalım?"
        picker.canChooseDirectories=true
        picker.canChooseFiles=false
        picker.allowsMultipleSelection=false
        picker.canCreateDirectories=true
        picker.prompt="Bu klasörü kullan"
        picker.message="Bu Mac’teki bir klasörü veya Finder’a bağlı SMB paylaşımını seç. Yörünge, Yorunge-Beceriler klasörünü kullanır. Eski kayıtlar taşınmaz. Kütüphanenin anahtarı bu Mac’te kalır."
        if picker.runModal() == .OK,let url=picker.url,!occupied {storage.selectFolder(url)}
    }

    private var info:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Üç ajan, bir kütüphane").font(.system(size:16,weight:.semibold,design:.rounded))
            Text("EVREN, Claude Code ve Codex aynı proje, klasör, sunucu ve modelde ortak yöntemleri kullanır. Becerileri kullan seçeneği açıkken ilgili etkin yöntem yeni isteğe eklenebilir.")
            Text("Yörünge bu Mac’te BGE-M3 ile eşleşme arar. Modele erişemezse ortak kelimelere bakar. Kullanım sayısı yöntemin modele kaç kez sunulduğunu gösterir. Doğrulanan kullanımlarda hem test hem Muşmula denetimi başarılıdır.")
            Text("Muşmula aynı Unsloth modelini ayrı bir istekte kullanır. Beceriyi etkinleştirmek dosya, test veya komut izni vermez.")
            Text("Kütüphane şifrelenir. Anahtarı bu Mac’te kalır. Konum değiştirince o klasörün kütüphanesi ve ayarları açılır. Eski kayıtlar yerinde kalır.")
        }.font(.system(size:13)).lineSpacing(2).padding(18).frame(width:355)
            .fixedSize(horizontal:false,vertical:true).background(Color.rail).preferredColorScheme(.dark)
    }

    private var header:some View {
        HStack(spacing:12) {
            Image(systemName:"books.vertical").font(.system(size:21,weight:.medium)).foregroundStyle(Color.lilac)
                .frame(width:41,height:41).surface(.lilac.opacity(0.09),12,edge:.lilac.opacity(0.15))
            VStack(alignment:.leading,spacing:4) {
                Text("Beceri kütüphanesi").font(.system(size:21,weight:.semibold,design:.rounded)).fixedSize()
                HStack(spacing:5) {
                    Image(systemName:"folder")
                    Text(verbatim:name).lineLimit(1).truncationMode(.middle)
                }.font(.system(size:12)).foregroundStyle(Color.faint).help(s.thread.root?.path ?? name)
            }
            Spacer(minLength:2)
            Button {ready=true} label:{
                Label("Hazır beceriler",systemImage:"books.vertical").fontWeight(.medium)
                    .padding(.horizontal,10).frame(height:33).surface(.sea.opacity(0.08),10)
            }.buttonStyle(Action()).foregroundStyle(Color.sea).disabled(locked || s.skillScope==nil)
            SkillModeMenu(book:book,locked:locked)
            Toggle("Becerileri kullan",isOn:Binding(get:{book.recall},set:{s.setSkillRecall($0)}))
                .toggleStyle(.switch).controlSize(.small).fixedSize()
                .fontWeight(.medium).disabled(locked)
                .help("Etkin becerileri aynı projedeki benzer isteklerde modele ilet. Öğrenme ayarını değiştirmez.")
            Button {information.toggle()} label:{
                Image(systemName:"info.circle").font(.system(size:16)).foregroundStyle(Color.faint).frame(width:28,height:29)
            }.buttonStyle(Action()).accessibilityLabel("Beceriler ve gizlilik")
                .popover(isPresented:$information){info}
        }.padding(.bottom,17)
    }

    private var missing:String {
        if !s.profile.rememberChats || s.libraryBlocked {return "Beceriler için ayarlardan sohbet geçmişini aç ve yerel hafıza durumunu kontrol et."}
        if !s.nativeAgentMode {return "Sohbette Unsloth bağlantısını ve EVREN, Claude Code ya da Codex ajanını seç. Ardından bir proje aç."}
        if s.thread.root==nil {return "Bir proje aç veya sohbet için çalışma klasörü seç. Öğrenilen yöntemler aynı proje içinde kalır."}
        return "Bu sohbetin proje ve Unsloth bağlantısı ayarlarını kontrol et."
    }
    private func suggestion(_ icon:String,_ title:String,_ text:String,_ tint:Color)->some View {
        VStack(alignment:.leading,spacing:9) {
            Image(systemName:icon).font(.system(size:18)).foregroundStyle(tint)
                .frame(width:33,height:33).surface(tint.opacity(0.09),9)
            Text(title).font(.system(size:14,weight:.semibold,design:.rounded))
            Text(text).font(.system(size:12.5)).lineSpacing(2).foregroundStyle(Color.faint)
                .fixedSize(horizontal:false,vertical:true)
        }.padding(17).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .surface(.surface,14,edge:.rule)
    }
    private var onboarding:some View {
        let eligible=s.skillScope != nil
        return GeometryReader { bounds in
            ScrollView {
                VStack(spacing:18) {
                    HStack(spacing:22) {
                        SkillMascot(size:130)
                        VStack(alignment:.leading,spacing:9) {
                            Text("MUŞMULA  ·  "+book.mode.caption.uppercased(with:Locale(identifier:"tr_TR")))
                                .smallTitle().foregroundStyle(Color.lilac)
                            Text(eligible ? "Bu projede ilk becerini öğrenelim":"Önce bir proje açalım")
                                .font(.system(size:22,weight:.semibold,design:.rounded))
                            Text(eligible ? book.mode.explanation:missing).lineSpacing(3).foregroundStyle(Color.faint)
                                .fixedSize(horizontal:false,vertical:true)
                            if !eligible,s.nativeAgentMode,s.thread.root==nil,s.profile.rememberChats,!s.libraryBlocked {
                                Button(action:s.pickFolder) {
                                    Label("Proje klasörü seç",systemImage:"folder")
                                        .fontWeight(.semibold).foregroundStyle(Color.ink).padding(.horizontal,13).frame(height:32)
                                }.buttonStyle(Action(filled:true)).disabled(occupied)
                                    .help("Sohbetin çalışma klasörünü seç. Mevcut iletilerin varsa yeni sohbet açılır.")
                            } else {
                                Button {openWindow(id:"main")} label:{
                                    Label("Sohbete dön",systemImage:"arrow.up.left").fontWeight(.medium).foregroundStyle(Color.sea)
                                        .padding(.horizontal,10).frame(height:29).surface(.sea.opacity(0.06),9)
                                }.buttonStyle(Action())
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }.padding(.vertical,22).padding(.horizontal,26)
                        .background(LinearGradient(colors:[Color.lilac.opacity(0.10),Color.sea.opacity(0.035)],
                                                   startPoint:.topLeading,endPoint:.bottomTrailing))
                        .clipShape(RoundedRectangle(cornerRadius:18)).surface(.clear,18,edge:.lilac.opacity(0.14))
                    HStack(alignment:.top,spacing:12) {
                        suggestion("hand.thumbsup","1. Bir yöntem bul","Son yanıtta “İşe yaradı” de. Dengeli ve Otomatik modlarda başarılı testlerden de öneri çıkarılır.",.peach)
                        suggestion("checkmark.shield","2. Muşmula incelesin","Ayrı bir model çağrısında yöntemin sonuçla uyumunu denetler. Uygun bulduğu öneriler burada görünür.",.lilac)
                        suggestion("books.vertical","3. Tekrar kullan","Etkin beceriler benzer görevlerde EVREN, Claude Code ve Codex’e yol gösterebilir.",.sea)
                    }.fixedSize(horizontal:false,vertical:true)
                }.padding(.vertical,8).frame(maxWidth:790).frame(maxWidth:.infinity,minHeight:bounds.size.height)
            }
        }
    }
    private func select(_ item:SkillEntry,selected:Bool)->some View {
        Button {chosen=item.id} label:{
            VStack(alignment:.leading,spacing:7) {
                HStack(spacing:6) {
                    Circle().fill(item.status.tint).frame(width:6,height:6)
                    Text(item.status.caption).foregroundStyle(item.status.tint)
                    Spacer(minLength:3)
                    Text(item.sourceName).foregroundStyle(Color.faint).lineLimit(1)
                }.font(.system(size:11.5,weight:.medium))
                Text(verbatim:item.recipe.title).lineLimit(2).font(.system(size:14,weight:.semibold))
                Text(verbatim:item.recipe.trigger).lineLimit(2).font(.system(size:12)).foregroundStyle(Color.faint)
            }.padding(13).frame(maxWidth:.infinity,alignment:.leading).multilineTextAlignment(.leading)
                .surface(selected ? .sea.opacity(0.065):.surface,12,edge:selected ? .sea.opacity(0.43):.rule)
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected:[])
    }
    private func list(_ rows:[SkillEntry],selection:UUID?)->some View {
        VStack(spacing:12) {
            HStack(spacing:8) {
                Image(systemName:"magnifyingglass").foregroundStyle(Color.faint)
                TextField("Becerilerde ara",text:$search).textFieldStyle(.plain)
                if !search.isEmpty {
                    Button {search=""} label:{Image(systemName:"xmark.circle.fill")}
                        .buttonStyle(.plain).accessibilityLabel("Aramayı temizle")
                }
            }.padding(.horizontal,11).frame(height:34).surface(.field,10,edge:.rule)
            HStack {
                Picker("Durum",selection:$filter) {
                    Text("Tümü").tag(nil as SkillState?)
                    Text("Öneriler").tag(SkillState.pending as SkillState?)
                    Text("Etkin").tag(SkillState.active as SkillState?)
                    Text("Duraklatılanlar").tag(SkillState.paused as SkillState?)
                }.labelsHidden().frame(width:147)
                Spacer(minLength:4)
                Text("\(rows.count) beceri").font(.system(size:12)).foregroundStyle(Color.faint)
            }
            ScrollView {
                LazyVStack(spacing:8) {
                    ForEach(rows) {item in select(item,selected:item.id==selection)}
                }.padding(.trailing,9)
            }
        }.frame(width:255)
    }
    private func controls(_ item:SkillEntry)->some View {
        VStack(alignment:.leading,spacing:9) {
            Divider()
            Text(book.recall ? "Bu yöntem işlem izni vermez. Dosya ve komut onayları ayrı kalır.":"Becerileri kullan kapalı. Etkin yöntemler de modele gönderilmez.")
                .font(.system(size:11.5)).foregroundStyle(book.recall ? Color.faint:.peach).fixedSize(horizontal:false,vertical:true)
            HStack(spacing:10) {
                Button {removing=item} label:{
                    Label(item.status == .pending ? "Öneriyi kaldır":"Sil",systemImage:"trash")
                        .foregroundStyle(Color.peach).padding(.horizontal,10).frame(height:34)
                }.buttonStyle(Action())
                Spacer(minLength:1)
                let active=item.status == .active
                Button {
                    guard !locked,item.scope == s.skillScope else {return}
                    if active {book.pause(item.id)} else {book.activate(item.id)}
                    if filter != nil {filter=active ? .paused:.active}
                    chosen=item.id
                } label:{
                    Label(active ? "Duraklat":"Bu projede etkinleştir",systemImage:active ? "pause.circle":"checkmark")
                        .foregroundStyle(active ? Color.bright:.ink).fontWeight(.semibold)
                        .padding(.horizontal,15).frame(height:36).surface(active ? .field:.clear,11)
                }.buttonStyle(Action(filled:!active))
            }.disabled(locked).opacity(locked ? 0.55:1)
        }
    }
    private func library(_ entries:[SkillEntry])->some View {
        let query=ChatProject.nameKey(search.trimmingCharacters(in:.whitespacesAndNewlines))
        let rows=entries.filter { row in
            guard filter==nil || row.status==filter else {return false}
            return query.isEmpty || ChatProject.nameKey(row.recipe.title+" "+row.recipe.trigger).contains(query)
        }
        let selection=rows.first{$0.id==chosen} ?? rows.first
        return HStack(alignment:.top,spacing:17) {
            list(rows,selection:selection?.id)
            Divider()
            if let item=selection {
                VStack(alignment:.leading,spacing:2) {
                    SkillDetail(item:item)
                    controls(item)
                }
            } else {
                VStack(spacing:12) {
                    Image(systemName:"magnifyingglass").font(.system(size:27)).foregroundStyle(Color.lilac)
                    Text("Bu seçimde beceri yok").font(.headline)
                    Button("Tüm becerileri göster",action:reset)
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }
    }

    private var footer:some View {
        HStack(spacing:12) {
            Menu {
                Button("Klasör seç…",action:selectFolder)
                Button("Bu Mac’te sakla",action:storage.useDefaultFolder)
                if !problem.isEmpty {Button("Yeniden bağlan",action:storage.retry)}
            } label:{
                Label(storage.isCustom ? "Seçilen klasör":"Bu Mac",systemImage:"lock.shield")
            }.fixedSize().disabled(occupied).accessibilityLabel("Beceri kayıt konumu")
            if let path=storage.directory?.path {
                Text(verbatim:path).lineLimit(1).truncationMode(.middle).help(path)
            }
            Spacer(minLength:3)
            Text("\(book.entries.count) / 200 beceri").monospacedDigit().fixedSize().help("Bu konumdaki tüm projeler")
            Button {clearing=true} label:{
                Image(systemName:"trash").frame(width:28,height:28)
            }.buttonStyle(Action()).disabled(locked || book.entries.isEmpty)
                .help("Bu konumdaki tüm becerileri sil").accessibilityLabel("Tüm becerileri sil")
        }.foregroundStyle(Color.faint).font(.system(size:11.5)).frame(height:39)
    }

    var body:some View {
        let entries=visible
        VStack(alignment:.leading,spacing:0) {
            header
            if s.skillBusy || !s.skillNotice.isEmpty {
                SkillNotice(inLibrary:true).padding(.bottom,12)
            }
            if !problem.isEmpty {
                VStack(spacing:15) {
                    Image(systemName:"exclamationmark.triangle").font(.system(size:29)).foregroundStyle(Color.peach)
                    Text(verbatim:problem).multilineTextAlignment(.center).frame(maxWidth:480)
                    Button("Yeniden dene",action:storage.retry).disabled(occupied)
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            } else if storage.busy {
                ProgressView("Kütüphane yükleniyor…").frame(maxWidth:.infinity,maxHeight:.infinity)
            } else if entries.isEmpty {
                onboarding
            } else {
                library(entries)
            }
            Divider().padding(.top,15)
            footer
        }.font(.system(size:13)).foregroundStyle(Color.bright).tint(.sea)
            .padding(.horizontal,23).padding(.top,14).padding(.bottom,5)
            .frame(minWidth:820,minHeight:558).background(Color.ink.ignoresSafeArea())
            .onChange(of:storage.directory){_,_ in reset()}
            .onChange(of:s.skillScope){_,_ in reset()}
            .sheet(isPresented:$ready) {
                if let scope=s.skillScope {
                    ReadySkills(book:book,project:name,scope:scope,locked:locked) {id in
                        search=""
                        filter=nil
                        chosen=id
                    }
                }
            }
            .alert("Beceri silinsin mi?",isPresented:Binding(get:{removing != nil},set:{if !$0 {removing=nil}}),presenting:removing) { item in
                Button("Vazgeç",role:.cancel){}
                Button("Sil",role:.destructive){
                    if !locked,item.scope==s.skillScope {book.remove(item.id)}
                }
            } message:{item in Text(verbatim:"“"+item.recipe.title+"” bu projeden silinecek. Sohbetlerin ve proje dosyaların korunacak.")}
            .alert("Bu konumdaki tüm beceriler silinsin mi?",isPresented:$clearing){
                Button("Vazgeç",role:.cancel){}
                Button("Tümünü sil",role:.destructive){if !locked {book.clear()}}
            } message:{Text("Bu konumdaki tüm projelerin becerileri ve önerileri silinecek. Sohbetler ve dosyalar korunacak. Bu işlem geri alınamaz.")}
    }
}
