import SwiftUI

struct ChangeDiff:View {
    let preview:String
    private var rows:[String] {preview.components(separatedBy:"\n")}
    private func tint(_ row:String)->Color {
        if row.hasPrefix("+++ ") || row.hasPrefix("--- ") || row.hasPrefix("@@") {return .faint}
        if row.hasPrefix("+") {return .sea}
        if row.hasPrefix("-") {return Color(rgb:0xffa9a5)}
        return .bright
    }
    var body:some View {
        let lines=rows
        LazyVStack(alignment:.leading,spacing:0) {
            ForEach(lines.indices,id:\.self){ i in
                let color=tint(lines[i])
                Text(verbatim:lines[i]).font(.system(size:12,design:.monospaced)).foregroundStyle(color)
                    .textSelection(.enabled).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
                    .padding(.horizontal,12).padding(.vertical,3)
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .background(color == .sea || color == Color(rgb:0xffa9a5) ? color.opacity(0.07):.clear)
            }
        }.padding(.vertical,8)
    }
}

private struct ManualReviewSummary:View {
    @EnvironmentObject var s:Studio
    let fallback:String

    private var assessment:(title:String,icon:String,tint:Color) {
        guard let advice=s.manualAdvice else {
            return (s.advicePending ? "İşlem inceleniyor…" : "Öneri alınamadı","questionmark.circle",.lilac)
        }
        if s.advicePending && advice.verdict == .suitable {return ("İnceleniyor","magnifyingglass",.lilac)}
        switch advice.verdict {
        case .suitable:return ("Uygun görünüyor","checkmark.circle",.sea)
        case .caution:return ("Dikkat","exclamationmark.triangle",.peach)
        case .uncertain:return ("Emin değilim","questionmark.circle",.lilac)
        }
    }

    private static let portrait: NSImage? = {
        guard let url=Bundle.main.url(forResource:"Musmula",withExtension:"png") else {return nil}
        return NSImage(contentsOf:url)
    }()

    private var mascot:some View {
        ZStack {
            Circle().fill(RadialGradient(colors:[.sea.opacity(0.16), .clear],center:.center,startRadius:6,endRadius:58))
            Ellipse().stroke(Color.sea.opacity(0.26),lineWidth:1)
                .frame(width:108,height:32).rotationEffect(.degrees(-23))
            Image(systemName:"sparkle").font(.system(size:11)).foregroundStyle(Color.sea).offset(x:-42,y:-36)
            Image(systemName:"sparkle").font(.system(size:8)).foregroundStyle(Color.lilac).offset(x:43,y:-17)
            if let avatar=Self.portrait {
                Image(nsImage:avatar).resizable().interpolation(.high).scaledToFit()
                    .frame(width:110,height:110)
                    .shadow(color:Color.black.opacity(0.22),radius:4,y:5)
            } else {
                Image(systemName:"sparkle.magnifyingglass").font(.system(size:46)).foregroundStyle(Color.sea)
            }
        }.frame(width:112,height:116).accessibilityHidden(true)
    }

    var body:some View {
        let status=assessment
        let advice=s.manualAdvice
        VStack(alignment:.leading,spacing:11) {
            HStack(alignment:.center,spacing:14) {
                mascot
                VStack(alignment:.leading,spacing:7) {
                    HStack(spacing:6) {
                        Text("Uzaylı Muşmula").font(.system(size:13,weight:.bold,design:.rounded)).fixedSize()
                        if s.advicePending {
                            ProgressView().controlSize(.mini)
                            Text("Yorum bekleniyor…").font(.caption).foregroundStyle(Color.faint)
                        } else if let source=advice?.source {
                            Text(verbatim:"·  " + source).font(.caption).foregroundStyle(Color.faint)
                                .lineLimit(2).help(source)
                        }
                        Spacer(minLength:4)
                        Label(status.title,systemImage:status.icon)
                            .font(.system(size:12,weight:.semibold)).foregroundStyle(status.tint).fixedSize()
                            .padding(.horizontal,8).padding(.vertical,4).surface(status.tint.opacity(0.10),8)
                    }
                    if !s.reviewStep.isEmpty {
                        Label {Text(verbatim:"Planda şimdi · " + s.reviewStep)}
                            icon:{Image(systemName:"checklist")}
                            .font(.system(size:12,weight:.medium)).foregroundStyle(Color.lilac)
                            .lineLimit(1).help(s.reviewStep)
                    }
                    Text(verbatim:advice?.summary ?? fallback)
                        .font(.system(size:16,weight:.semibold,design:.rounded))
                        .accessibilityLabel("Onaylarsan ne olacak? " + (advice?.summary ?? fallback))
                    if let advice,!advice.reason.isEmpty {
                        Text(verbatim:advice.reason).foregroundStyle(Color.bright.opacity(0.86))
                    }
                }
            }
            if !s.reviewReason.isEmpty,s.reviewReason != advice?.reason {
                Divider()
                (Text("Neden sana soruyorum?  ").fontWeight(.semibold).foregroundColor(.bright)
                 + Text(verbatim:s.reviewReason).foregroundColor(Color.faint))
            }
        }.lineSpacing(2).fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
            .frame(maxWidth:.infinity,alignment:.leading).padding(14)
            .background(LinearGradient(colors:[Color.lilac.opacity(0.08),status.tint.opacity(0.04)],
                                      startPoint:.topLeading,endPoint:.bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius:16,style:.continuous))
            .surface(.clear,16,edge:status.tint.opacity(0.19))
    }
}

// The decision controls stay in place even when a long explanation arrives
// or a proposal contains hundreds of lines. Only the review content scrolls.
struct ManualReviewSheet<Details:View>:View {
    @EnvironmentObject var s:Studio
    let id:String
    let title:String
    let icon:String
    let root:String
    let path:String
    let fallback:String
    let approveTitle:String
    let approveIcon:String
    let decide:(Bool)->Void
    @ViewBuilder let details:()->Details
    @State private var enabled=false

    private var header:some View {
        HStack(spacing:12) {
            Image(systemName:icon).font(.system(size:20)).foregroundStyle(Color.lilac)
                .frame(width:44,height:44).surface(.lilac.opacity(0.10),13,edge:.lilac.opacity(0.10))
            VStack(alignment:.leading,spacing:4) {
                Text(title).font(.system(size:20,weight:.semibold,design:.rounded))
                Text("Bu adım henüz başlamadı. Süre sınırı yok.")
                    .font(.system(size:12.5)).foregroundStyle(Color.faint)
            }
            Spacer()
            Label("Onayını bekliyorum",systemImage:"pause.circle.fill")
                .font(.system(size:12,weight:.semibold)).foregroundStyle(Color.peach)
                .padding(.horizontal,10).padding(.vertical,6).surface(.peach.opacity(0.09),14)
                .help(s.nativeAgentMode ? s.nativeAgentTitle+" bu adımı önerdi. Sen onaylayana kadar bekler." : "Sen onaylayana kadar bekler.")
        }.padding(.horizontal,20).padding(.vertical,15)
    }

    private var location:some View {
        Grid(alignment:.leading,horizontalSpacing:12,verticalSpacing:5) {
            GridRow(alignment:.firstTextBaseline) {
                Label("Klasör",systemImage:"folder")
                Text(verbatim:root).font(.system(size:12,design:.monospaced))
            }.foregroundStyle(Color.faint)
            if !path.isEmpty {
                GridRow(alignment:.firstTextBaseline) {
                    Label("Dosya",systemImage:"doc").foregroundStyle(Color.faint)
                    Text(verbatim:path).font(.system(size:13,weight:.semibold,design:.monospaced))
                }
            }
        }.font(.system(size:12)).fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
    }

    @ViewBuilder private var taskApproval:some View {
        if s.taskApprovalActive {
            HStack(spacing:10) {
                Label("Bu görevde tek dosya için otomatik onay açık · \(s.taskAutoCount) işlem",
                      systemImage:"checkmark.shield.fill")
                    .monospacedDigit().foregroundStyle(Color.lilac)
                Spacer(minLength:0)
                Button {s.cancelTaskApproval()} label:{
                    Label("İzni kaldır",systemImage:"xmark.circle").fontWeight(.semibold)
                        .padding(.horizontal,9).frame(height:28).surface(.white.opacity(0.04),8,edge:.rule)
                }.buttonStyle(Action()).help("Sonraki adımlar için tekrar sor. Bu adım kararını bekler.")
            }.font(.system(size:12))
        } else if let offer=s.taskApprovalOffer {
            VStack(alignment:.leading,spacing:4) {
                Toggle("Bu görevde yalnızca bu dosya için otomatik onaya izin ver",isOn:$s.trustNextSteps)
                    .toggleStyle(.checkbox).fontWeight(.semibold)
                    .accessibilityHint("İznin başlaması için bu adımı da onaylaman gerekir.")
                VStack(alignment:.leading,spacing:2) {
                    Text(verbatim:offer)
                    Text("İzin bu adımı onayladığında başlar. Mesaj kutusundaki kalkandan izni kaldırabilirsin.")
                }.font(.system(size:12)).foregroundStyle(Color.faint).padding(.leading,20)
            }.fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading)
                .padding(.horizontal,10).padding(.vertical,8)
                .surface(.lilac.opacity(0.06),10,edge:.lilac.opacity(s.trustNextSteps ? 0.38:0.14))
        }
    }

    private var actions:some View {
        VStack(alignment:.leading,spacing:8) {
            taskApproval
            Text(s.nativeAgentMode
                 ? "Reddedersen bu görevde başka değişiklik, komut veya test yapılmaz."
                 : "Reddedersen bu görevde başka değişiklik veya komut çalıştırma isteği gelmez.")
                .font(.system(size:12)).foregroundStyle(Color.faint).fixedSize(horizontal:false,vertical:true)
            HStack(spacing:12) {
                Button {s.stop()} label:{
                    Label("Görevi durdur",systemImage:"stop.circle").foregroundStyle(Color.faint).padding(9)
                }.buttonStyle(Action())
                    .help("Görevi sonlandırır. Önceki değişiklikler korunur.")
                Spacer()
                Button {decide(false)} label:{
                    Text("Reddet").padding(.horizontal,17).frame(height:37).surface(.white.opacity(0.04),9,edge:.rule)
                }.buttonStyle(Action()).keyboardShortcut(.cancelAction)
                Button {decide(true)} label:{
                    Label(approveTitle,systemImage:approveIcon).fontWeight(.semibold)
                        .foregroundStyle(Color.ink).padding(.horizontal,16).frame(height:37)
                }.buttonStyle(Action(filled:s.manualAdvice?.verdict != .caution))
                    .background(s.manualAdvice?.verdict == .caution ? Color.peach:.clear,in:RoundedRectangle(cornerRadius:11))
                    .disabled(!enabled).opacity(enabled ? 1:0.55)
            }
        }.padding(.horizontal,20).padding(.vertical,12)
    }

    var body:some View {
        VStack(spacing:0) {
            header
            Divider()
            ScrollView {
                VStack(alignment:.leading,spacing:13) {
                    ManualReviewSummary(fallback:fallback)
                    location
                    details()
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,20).padding(.vertical,14)
            }.scrollBounceBehavior(.basedOnSize)
            Divider()
            actions
        }.font(.system(size:13)).frame(width:668,height:min(708,max(540,(NSScreen.main?.visibleFrame.height ?? 700)-116)))
            .background(Color.rail).foregroundStyle(Color.bright)
            .interactiveDismissDisabled().task(id:id) {
                enabled=false
                try? await Task.sleep(for:.milliseconds(450))
                if !Task.isCancelled {enabled=true}
            }
    }
}

struct ActionPanel:View {
    @EnvironmentObject var s:Studio
    let item:ActionReview
    @State private var expanded=false
    private var question:String {
        if item.shell {return "Terminal komutunu çalıştırayım mı?"}
        return item.name == "create_file" ? "Yeni bir dosya oluşturayım mı?" : "Bu dosyayı düzenleyeyim mi?"
    }
    private var fallback:String {
        if item.shell {return "Aşağıdaki komut proje klasöründe bir kez çalışacak."}
        return item.name == "create_file"
            ? "Yeni bir dosya oluşturacağım. Gerekirse alt klasörleri de oluşturacağım."
            : "Dosyada yalnızca aşağıda gösterilen bölüm değiştirilecek."
    }
    private var impact:some View {
        VStack(alignment:.leading,spacing:6) {
            if item.shell {
                if ManualReviewer.terminal(item.preview).verdict != .suitable {
                    Label("Komutun yaptığı değişiklikleri Yörünge geri alamaz.",systemImage:"exclamationmark.triangle.fill")
                        .foregroundStyle(Color.peach)
                }
                Text("Komut bir kez çalışır. Çalışma sınırı 60 saniyedir. Ağ erişimi kapalıdır. Seçili model komutun sonucunu görür.")
            } else {
                Text(s.taskApprovalOffer == nil
                    ? "Onayın yalnızca bu değişikliği kapsar. Dosya bu sırada değişirse işlem durur."
                    : "Dosya sen karar vermeden önce değişirse bu işlem durur.")
                if item.undoDigest != nil {
                    Label("Bu oturumdaki son 40 dosya değişikliğini geri alabilirsin.",systemImage:"arrow.uturn.backward")
                        .foregroundStyle(Color.sea)
                }
            }
        }.foregroundStyle(Color.faint).lineSpacing(2).fixedSize(horizontal:false,vertical:true)
    }
    var body:some View {
        ManualReviewSheet(id:item.id,title:question,
            icon:item.shell ? "terminal" : (item.name == "create_file" ? "doc.badge.plus" : "pencil.line"),
            root:item.root,path:item.path,fallback:fallback,
            approveTitle:item.shell ? "Bir kez çalıştır" : (item.name == "create_file" ? "Dosyayı oluştur" : "Değişikliği uygula"),
            approveIcon:item.shell ? "play.fill" : "checkmark",
            decide:{s.decide(item,allow:$0)}) {
            if !item.shell {impact}
            VStack(alignment:.leading,spacing:6) {
                HStack(spacing:10) {
                    if item.shell {Text("Çalışacak komut").fontWeight(.semibold)}
                    else {
                        Button {expanded.toggle()} label:{
                            Label(expanded ? "Değişiklikleri gizle":"Değişiklikleri göster",
                                  systemImage:expanded ? "chevron.down":"chevron.right")
                                .fontWeight(.semibold).padding(6)
                        }.buttonStyle(Action())
                        if expanded {
                            Text("+ Eklenecek").foregroundStyle(Color.sea)
                            Text("− Kaldırılacak").foregroundStyle(Color(rgb:0xffa9a5))
                        }
                    }
                    Spacer()
                    Button {clip(item.preview)} label:{
                        Label("Kopyala",systemImage:"doc.on.doc").padding(6)
                    }.buttonStyle(Action()).help(item.shell ? "Komutun tamamını kopyala" : "Tüm değişiklikleri kopyala")
                }.font(.system(size:12))
                if item.shell {
                    Text(verbatim:item.preview).font(.system(size:14,weight:.medium,design:.monospaced))
                        .lineSpacing(5).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                        .frame(maxWidth:.infinity,alignment:.leading).padding(14).surface(.ink,12,edge:.rule)
                    impact
                } else if expanded {
                    ChangeDiff(preview:item.preview).surface(.ink,12,edge:.rule)
                }
            }
        }.onAppear {expanded = !item.shell && (item.name=="edit_file" || s.taskApprovalOffer != nil || s.manualAdvice?.verdict != .suitable)}
         .onChange(of:s.manualAdvice?.verdict) {_,value in
             if !item.shell && (value == .caution || value == .uncertain) {expanded=true}
         }
    }
}

struct ActivityLine:View {
    let item:Activity
    @State private var expanded=false
    private var hasDetails:Bool {!item.detail.isEmpty || item.approvalNote?.isEmpty == false}
    private var narrative:Bool {["memory","controller","compact","task_note","skill"].contains(item.name)}
    private var approvalLabel:String {
        guard item.autoApproved==true else {return "Elle inceleme"}
        return item.name=="run_command" ? "Güvenli okuma":"Otomatik onay"
    }
    private var approvalIcon:String {item.autoApproved == true ? "checkmark.shield.fill":"hand.raised"}
    private var approvalColor:Color {item.autoApproved == true ? .sea:.peach}
    private var approvalBadge:some View {
        ViewThatFits(in:.horizontal) {
            Label(approvalLabel,systemImage:approvalIcon).fixedSize()
            Image(systemName:approvalIcon)
        }.font(.caption.weight(.medium)).foregroundStyle(approvalColor)
            .padding(.horizontal,6).padding(.vertical,3).surface(approvalColor.opacity(0.09),6)
            .accessibilityLabel(approvalLabel).help(item.approvalNote ?? approvalLabel)
    }
    var color: Color {
        if narrative && item.status == "skipped" {return .peach}
        if narrative && item.status == "done" {return .lilac}
        switch item.status {
        case "failed","denied","approval","stopped":return .peach
        case "done":return .sea
        default:return .bright
        }
    }
    var state:String {
        if narrative && item.status == "skipped" {return "Atlandı"}
        if narrative && item.status == "done" {return "Ayrıntılar"}
        if item.name == "cli" {return "Ayrıntılar"}
        switch item.status {
        case "undone":return "Geri alındı"
        case "approval":return "Onay bekliyor"
        case "failed":return "Hata"
        case "denied":return "Reddedildi"
        case "done":return item.visualTest==true ? "Adımlar bitti":item.name=="test_preview" ? "Test geçti":"Tamamlandı"
        case "stopped":return "Durduruldu"
        default:return "Çalışıyor"
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:0){
            Button {expanded.toggle()} label:{
                HStack(spacing:8){
                    Image(systemName:item.icon).frame(width:17).foregroundStyle(narrative ? Color.lilac:.faint)
                    Text(verbatim:item.label).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength:8)
                    if item.autoApproved != nil {approvalBadge}
                    if item.status == "running" {ProgressView().controlSize(.mini)}
                    Text(state).font(.caption).foregroundStyle(color)
                    if let ms=item.elapsed {Text(ms < 1000 ? "\(ms) ms" : String(format:"%.1f sn",Double(ms)/1000.0)).font(.caption.monospacedDigit()).foregroundStyle(Color.faint)}
                    Image(systemName:expanded ? "chevron.up" : "chevron.down").font(.system(size:9,weight:.bold))
                        .foregroundStyle(Color.faint).opacity(hasDetails ? 1:0)
                }.padding(.horizontal,10).frame(height:32)
            }.buttonStyle(Action()).disabled(!hasDetails)
            if expanded,let note=item.approvalNote,!note.isEmpty {
                Label {Text(verbatim:note).fixedSize(horizontal:false,vertical:true)}
                    icon:{Image(systemName:approvalIcon)}
                    .foregroundStyle(approvalColor).textSelection(.enabled)
                    .padding(.horizontal,12).padding(.bottom,9)
            }
            if expanded && !item.detail.isEmpty {
                Text(verbatim:item.detail).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                    .font(.system(size:12,design:narrative ? .default:.monospaced)).lineSpacing(3)
                    .padding(12).frame(maxWidth:.infinity,alignment:.leading).background(Color.ink.opacity(0.6))
            }
        }.font(.system(size:12)).surface(.white.opacity(0.027),9,edge:.rule)
    }
}

extension ExternalCLI {
    var modeSymbol:String {self == .codex ? "terminal":"sun.max"}
    var modeTint:Color {self == .codex ? .lilac:.peach}
}

struct CLIVersionRefresh:View {
    @EnvironmentObject var s:Studio
    var body:some View {
        Button {Task {await s.refreshCLIs()}} label:{
            HStack(spacing:6) {
                if s.checkingCLIs {ProgressView().controlSize(.mini)}
                else {Image(systemName:"arrow.clockwise")}
                Text(s.checkingCLIs ? "Aranıyor…":"Yenile")
            }.font(.system(size:11.5,weight:.medium)).foregroundStyle(Color.faint)
                .padding(.horizontal,8).frame(height:26)
        }.buttonStyle(Action()).disabled(s.active || s.checkingCLIs)
            .accessibilityLabel("Codex CLI ve Claude Code sürümlerini yenile")
            .help("Bu Mac’teki Codex CLI ve Claude Code kurulumlarını yeniden denetle")
            .task {if !s.active && !s.checkingCLIs && s.cliVersions.isEmpty {await s.refreshCLIs()}}
    }
}

struct AgentModePicker:View {
    @EnvironmentObject var s:Studio
    @State private var open=false
    private enum Choice:Equatable {
        case evren, plan, direct, external(ExternalCLI), local, read
        var title:String {
            switch self {
            case .evren:return "EVREN · Ajan"
            case .plan:return "EVREN · Plan"
            case .direct:return "Yörünge · Ajan"
            case .external(let cli):return cli.title
            case .local:return "Ajan · Onaylı"
            case .read:return "Salt okunur"
            }
        }
        var icon:String {
            switch self {
            case .evren,.local:return "person.2"
            case .external(let cli):return cli.modeSymbol
            case .direct:return "cpu"
            case .plan,.read:return "eye"
            }
        }
        var tint:Color {
            switch self {
            case .external(let cli):return cli.modeTint
            case .plan,.read:return .faint
            default:return .sea
            }
        }
        var detail:String {
            switch self {
            case .evren:return "EVREN ajanı · Varsayılan"
            case .plan:return "Salt okunur inceleme ve planlama"
            case .external(let cli):return cli == .codex ? "Codex ajanı · Yerel Unsloth modeli":"Claude Code ajanı · Yerel Unsloth modeli"
            case .direct:return "Unsloth’a doğrudan bağlanır, CLI kullanmaz"
            case .local:return "İki salt okunur yardımcı paralel çalışabilir"
            case .read:return "Yalnızca dosya listeleme, okuma ve arama"
            }
        }
    }
    private var current:Choice {
        guard s.isUnsloth else {return s.agentMode ? .local:.read}
        if let cli=s.externalCLI {return .external(cli)}
        if s.evrenAgentMode {return .evren}
        return s.agentMode ? .direct:.plan
    }
    private func select(_ choice:Choice) {
        open=false
        if current != choice {
            switch choice {
            case .external(let cli):
                guard s.cliVersions[cli]?.isEmpty==false else {return}
                s.setAgentMode(true,cli:cli)
            case .plan,.read:s.setAgentMode(false)
            case .direct:s.setAgentMode(true,direct:true)
            case .evren,.local:s.setAgentMode(true)
            }
        }
        DispatchQueue.main.async {s.composerFocus=UUID()}
    }
    private func mode(_ choice:Choice)->some View {
        let selected=current==choice
        let version:String?
        let missing:Bool
        switch choice {
        case .external(let cli):
            missing=s.cliVersions[cli]?.isEmpty != false
            version=missing ? (s.checkingCLIs ? "Aranıyor…":"Bulunamadı"):s.cliVersions[cli]
        case .evren,.plan:
            missing=s.version.isEmpty
            version=missing ? (s.updates.unverified ? "Uyum testi gerekli":"Bulunamadı"):(choice == .evren ? s.version:nil)
        default:missing=false;version=nil
        }
        return Button {select(choice)} label:{
            HStack(spacing:10) {
                Image(systemName:choice.icon).font(.system(size:14,weight:.medium))
                    .foregroundStyle(choice.tint).frame(width:32,height:32)
                    .surface(choice.tint.opacity(0.08),9)
                VStack(alignment:.leading,spacing:4) {
                    HStack(spacing:6) {
                        Text(choice.title).font(.system(size:13,weight:.semibold))
                            .foregroundStyle(selected ? choice.tint:.bright).fixedSize()
                        if let version {
                            Text(verbatim:version).font(.system(size:10.5,weight:.medium))
                                .foregroundStyle(missing ? Color.peach:.faint)
                                .lineLimit(1).truncationMode(.middle)
                                .padding(.horizontal,6).padding(.vertical,2).surface(.white.opacity(0.045),5)
                        }
                    }
                    Text(choice.detail).font(.system(size:11.5)).foregroundStyle(Color.faint)
                        .lineLimit(1).minimumScaleFactor(0.9)
                }.frame(maxWidth:.infinity,alignment:.leading)
                if selected {Image(systemName:"checkmark.circle.fill").font(.system(size:15)).foregroundStyle(choice.tint)}
            }.padding(.horizontal,10).frame(height:53)
                .surface(selected ? choice.tint.opacity(0.075):.clear,10,edge:selected ? choice.tint.opacity(0.26):.clear)
        }.buttonStyle(Action()).disabled(missing || s.active)
            .accessibilityLabel(choice.title).accessibilityValue(version ?? "")
            .accessibilityHint(choice.detail).accessibilityAddTraits(selected ? .isSelected:[])
    }
    private var options:some View {
        VStack(alignment:.leading,spacing:3) {
            HStack {
                Text("ÇALIŞMA MODU").smallTitle()
                Spacer()
                if s.isUnsloth {CLIVersionRefresh()}
            }.padding(.leading,10).frame(height:29)
            if s.isUnsloth {
                mode(.evren)
                mode(.plan)
                mode(.external(.codex))
                mode(.external(.claude))
                mode(.direct)
            } else {
                mode(.local)
                mode(.read)
            }
            Divider().padding(.top,4)
            Label(s.isUnsloth
                  ? "Üç CLI ajanında da uzmanlar, görsel testler ve otomatik onay ayarları var. "+s.terminalPolicy
                  : "Ajan modunda dosya değişiklikleri için onayın gerekir. "+s.terminalPolicy,systemImage:"checkmark.shield")
                .font(.system(size:11.5)).foregroundStyle(Color.sea).lineSpacing(2)
                .fixedSize(horizontal:false,vertical:true).padding(9)
        }.padding(9).frame(width:364).background(Color.rail).preferredColorScheme(.dark)
    }
    var body:some View {
        Button {open.toggle()} label:{
            HStack(spacing:5) {
                Image(systemName:current.icon)
                Text(current.title)
                Image(systemName:"chevron.down").font(.system(size:9))
            }.font(.system(size:12,weight:.medium)).fixedSize().foregroundStyle(current.tint)
                .padding(.horizontal,8).frame(height:28).surface(current.tint.opacity(0.08),8)
        }.buttonStyle(Action()).disabled(s.active || (s.isUnsloth && s.settingUpUnsloth))
            .accessibilityLabel("Çalışma modu").accessibilityValue(current.title)
            .help("Çalışma modunu seç. "+s.terminalPolicy)
            .popover(isPresented:$open,arrowEdge:.bottom) {options}
    }
}
