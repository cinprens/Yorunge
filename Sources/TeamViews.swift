import SwiftUI

extension Specialist {
    var color:Color {
        switch self {
        case .architect: return .lilac
        case .developer: return .sea
        case .design: return Color(rgb:0xf4a9ca)
        case .game: return .peach
        case .qa: return Color(rgb:0x94caff)
        case .performance: return Color(rgb:0xc0e58b)
        }
    }
}

private extension Array where Element==Specialist {
    var names:String {map(\.title).joined(separator:" + ")}
}

struct TeamButton:View {
    @EnvironmentObject var s:Studio
    @State private var presented=false
    private var name:String {
        let choice=s.teamSettings
        switch choice.mode {
        case .auto: return "Ekip · Oto"
        case .manual: return choice.selected.names
        case .solo: return "Tek ajan"
        }
    }
    var body:some View {
        let choice=s.teamSettings
        let active=choice.mode != .solo
        Button {presented.toggle()} label:{
            HStack(spacing:5) {
                Image(systemName:active ? "person.2.fill":"person.fill")
                ViewThatFits(in:.horizontal) {
                    Text(verbatim:name).fixedSize()
                    if choice.mode == .manual {Text("Ekip · \(choice.selected.count)").fixedSize()}
                    Text(active ? "Ekip":"Tek").fixedSize()
                    Color.clear.frame(width:0)
                }
                Image(systemName:"chevron.down").font(.system(size:8,weight:.bold))
            }.padding(.horizontal,8).frame(height:28).foregroundStyle(active ? Color.lilac:.faint)
                .surface(.lilac.opacity(active ? 0.09:0.035),8,edge:.lilac.opacity(0.13))
        }.buttonStyle(Action()).disabled(s.active || s.showConsent || s.settingUpUnsloth)
            .accessibilityLabel("Uzman ekibi").accessibilityValue(name)
            .help("Uzmanları ve otomatik görev dağıtımını ayarla · "+name)
            .popover(isPresented:$presented,arrowEdge:.top) {
                TeamChooser(settings:choice) { mode,roles,peerReview in
                    s.chooseTeam(mode,selected:roles,peerReview:peerReview)
                    presented=false
                }.id(s.thread.id)
            }
    }
}

struct TeamChooser:View {
    @EnvironmentObject var s:Studio
    @State private var mode:TeamMode
    @State private var selected:[Specialist]
    @State private var peerReview:Bool
    let apply:(TeamMode,[Specialist],Bool)->Void
    init(settings:TeamSettings,apply:@escaping (TeamMode,[Specialist],Bool)->Void) {
        _mode=State(initialValue:settings.mode)
        _selected=State(initialValue:settings.selected)
        _peerReview=State(initialValue:settings.peerReview)
        self.apply=apply
    }

    private func select(_ role:Specialist) {
        if mode != .manual {mode = .manual;selected=[role];return}
        if selected.contains(role) {selected.removeAll{$0==role}}
        else if selected.count<2 {selected.append(role)}
    }
    private func tile(_ role:Specialist,route:TeamRoute) -> some View {
        let on = mode == .manual ? selected.contains(role):route.roles.contains(role)
        let limited=mode == .manual && !on && selected.count>=2
        return Button {select(role)} label:{
            VStack(alignment:.leading,spacing:6) {
                HStack(spacing:7) {
                    Image(systemName:role.icon).font(.system(size:13,weight:.semibold))
                        .foregroundStyle(role.color).frame(width:25,height:25).surface(role.color.opacity(0.10),7)
                    Text(role.title).font(.system(size:13,weight:.semibold))
                    Spacer(minLength:3)
                    if on && mode == .auto {
                        Image(systemName:"sparkles").foregroundStyle(role.color)
                    } else {
                        Image(systemName:on ? "checkmark.circle.fill":"circle")
                            .foregroundStyle(on ? role.color:Color.faint.opacity(0.5))
                    }
                }
                Text(role.hint).font(.system(size:11.5)).foregroundStyle(Color.faint)
                    .lineLimit(2,reservesSpace:true).multilineTextAlignment(.leading)
                    .fixedSize(horizontal:false,vertical:true)
            }.padding(.horizontal,10).padding(.vertical,8).frame(maxWidth:.infinity,alignment:.leading)
                .surface(on ? role.color.opacity(0.09):.field,11,edge:on ? role.color.opacity(0.45):.rule)
        }.buttonStyle(Action()).disabled(limited).opacity(limited ? 0.67:1)
            .accessibilityLabel(role.title+" uzmanı")
            .accessibilityValue(on ? (mode == .manual ? "Seçildi":"Öneri"):"Seçilmedi")
            .help(limited ? "Başka bir uzman eklemek için önce bir seçimi kaldır.":role.hint)
    }
    private func explanation(_ route:TeamRoute)->String {
        if mode == .manual && selected.isEmpty {return "Bir veya iki uzman seç. İki uzman seçersen Qwen’den işleri aynı turda dağıtması istenir."}
        if mode == .solo {return "Qwen görevi yardımcısız yürütür. Dosya, komut ve testlerin onay ayarları değişmez."}
        if route.mode == .solo {return route.reason}
        if mode == .manual {return "Qwen işi seçtiğin uzmanlara böler ve gelen raporları birleştirir."}
        if s.currentPrompt.isEmpty {return "Bir görev yazdığında önerileri burada görürsün. Qwen gerekirse uzman çağırır. Kendin seçmek için bir karta tıkla."}
        return route.reason
    }
    private var reviewChoice:some View {
        VStack(alignment:.leading,spacing:4) {
            Toggle(isOn:$peerReview) {
                HStack(spacing:7) {
                    Image(systemName:"arrow.left.arrow.right").foregroundStyle(Color.lilac)
                    Text("Karşılıklı inceleme").fontWeight(.semibold)
                    Spacer()
                    Text(peerReview ? "Açık":"Kapalı").foregroundStyle(peerReview ? Color.sea:.faint)
                }
            }.toggleStyle(.switch).controlSize(.small).tint(.sea)
                .accessibilityLabel("Karşılıklı inceleme")
            Text(s.thread.root == nil
                 ? "İki rapor gelirse uzmanlar birbirinin önerilerini inceler. Qwen bulguları karşılaştırır. Bu ek tur zaman alır."
                 : "İki rapor gelirse uzmanlar birbirinin bulgularını inceler. Bu ek tur zaman alır. Qwen gerekirse düzeltme önerir. Onay kuralları değişmez.")
                .font(.system(size:12)).foregroundStyle(Color.faint).fixedSize(horizontal:false,vertical:true)
        }
    }
    var body:some View {
        let route=SpecialistRouter.route(s.currentPrompt,mode:mode,selected:selected,hasProject:s.thread.root != nil)
        let valid=mode != .manual || !selected.isEmpty
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:8) {
                Image(systemName:"person.2.fill").foregroundStyle(Color.lilac)
                Text("Uzman ekibi").font(.system(size:16,weight:.semibold))
                Spacer()
                Text(s.nativeAgentTitle).smallTitle()
            }
            Picker("Görev dağıtımı",selection:$mode) {
                Text("Otomatik").tag(TeamMode.auto)
                Text("Ben seçeyim").tag(TeamMode.manual)
                Text("Tek ajan").tag(TeamMode.solo)
            }.labelsHidden().pickerStyle(.segmented)
            VStack(alignment:.leading,spacing:5) {
                if mode == .auto && !route.roles.isEmpty {
                    Label("Öneri · "+route.roles.names,systemImage:"sparkles")
                        .fontWeight(.semibold).foregroundStyle(Color.lilac)
                } else if mode == .manual {
                    HStack {
                        Text("Bu sohbet için seç").fontWeight(.semibold)
                        Spacer()
                        Text("\(selected.count) / 2").monospacedDigit().foregroundStyle(Color.lilac)
                    }
                }
                Text(verbatim:explanation(route)).lineSpacing(2)
                    .foregroundStyle(route.mode == .solo && mode != .solo && valid ? Color.peach:.faint)
                    .fixedSize(horizontal:false,vertical:true)
            }
            if mode != .solo {
                Grid(horizontalSpacing:8,verticalSpacing:8) {
                    GridRow {tile(.architect,route:route);tile(.developer,route:route)}
                    GridRow {tile(.design,route:route);tile(.game,route:route)}
                    GridRow {tile(.qa,route:route);tile(.performance,route:route)}
                }
                if mode == .auto || selected.count==2 {reviewChoice}
                Label(s.thread.root==nil ? "Klasör seçili değil. Uzmanlar yalnızca verilen metni inceler." :
                    "Uzmanlar proje kopyasını okuyabilir. Dosya değiştiremez, komut çalıştıramaz ve görselleri göremez.",systemImage:"eye")
                    .foregroundStyle(Color.faint).font(.system(size:12)).fixedSize(horizontal:false,vertical:true)
            }
            Button {apply(mode,mode == .manual ? selected:[],peerReview)} label:{
                Text(mode == .manual && !valid ? "En az bir uzman seç":"Bu sohbet için uygula")
                    .fontWeight(.semibold).foregroundStyle(valid ? Color.ink:.faint)
                    .frame(maxWidth:.infinity).frame(height:34)
                    .surface(valid ? Color.clear:.field,10)
            }.buttonStyle(Action(filled:valid)).disabled(!valid || s.active || s.showConsent)
        }.font(.system(size:12.5)).foregroundStyle(Color.bright)
            .padding(16).frame(width:396).fixedSize(horizontal:false,vertical:true)
            .background(Color.rail).preferredColorScheme(.dark)
    }
}

private struct SpecialistReport:View {
    let item:Activity
    @State private var expanded=false
    @State private var completeReport=false
    // Only show a compact opinion for a completed, non-redacted peer
    // report. Its text never changes a tool result or grants permission.
    private var opinion:(String,String,Color,String)? {
        guard item.reviewOf != nil,item.status=="done",let split=item.detail.range(of:"\n\n") else {return nil}
        let start=item.detail[split.upperBound...].prefix(40)
        guard let colon=start.firstIndex(where:{$0==":" || $0=="："}) else {return nil}
        let word=start[..<colon].filter(\.isLetter).uppercased().replacingOccurrences(of:"İ",with:"I")
        let excerpt=item.detail[item.detail.index(after:colon)...].prefix(150)
            .trimmingCharacters(in:CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn:"*")))
            .prefix(while:{$0 != "\n"})
        switch word {
        case "BULGU":return ("exclamationmark.triangle","Bulgu var",.peach,String(excerpt))
        case "UYGUN":return ("checkmark.circle","Uygun buldu",.sea,String(excerpt))
        case "BELIRSIZ":return ("questionmark.circle","Kanıt yetersiz",.lilac,String(excerpt))
        default:return nil
        }
    }
    private var state:String {
        switch item.status {
        case "running":return "Çalışıyor"
        case "done":return item.reviewOf == nil ? "Rapor hazır":"İnceleme hazır"
        case "empty","failed":return item.reviewOf == nil ? "Rapor yok":"İnceleme yok"
        case "stopped":return "Durduruldu"
        default:return "Hata"
        }
    }
    private var roles:some View {
        HStack(spacing:6) {
            Text(verbatim:item.specialist?.title ?? item.label).foregroundStyle(Color.bright)
            if let target=item.reviewOf {
                Image(systemName:"arrow.right").font(.system(size:10,weight:.bold)).foregroundStyle(Color.faint)
                Text(target.title).foregroundStyle(target.color)
            }
        }.fontWeight(.semibold).lineLimit(1)
    }
    private var metrics:some View {
        HStack(spacing:6) {
            if item.count>0 {Text("· \(item.count) işlem")}
            Spacer(minLength:0)
            if let ms=item.elapsed {
                Text(String(format:"%.1f sn",Double(ms)/1000))
            }
        }.foregroundStyle(Color.faint).monospacedDigit().lineLimit(1)
    }
    private var status:some View {
        HStack(spacing:6) {
            if item.status=="running" {ProgressView().controlSize(.mini)}
            Text(state).foregroundStyle(item.status=="done" ? Color.sea:item.status=="running" ? .lilac:.peach)
                .font(.system(size:11.5,weight:.medium))
            Image(systemName:expanded ? "chevron.up":"chevron.down").font(.system(size:9))
                .foregroundStyle(Color.faint)
        }.fixedSize()
    }
    private var summary:some View {
        let caption=String(item.detail.prefix(while:{$0 != "\n"}))
        return VStack(alignment:.leading,spacing:4) {
            ViewThatFits(in:.horizontal) {
                HStack(spacing:6) {roles;metrics;status}
                HStack(spacing:6) {roles;Spacer(minLength:0);status}
                VStack(alignment:.leading,spacing:4) {roles;status}
            }
            if let (icon,opinionText,color,excerpt)=opinion {
                HStack(spacing:5) {
                    Image(systemName:icon).foregroundStyle(color)
                    Text(opinionText).foregroundStyle(color).fontWeight(.medium).fixedSize()
                    if !excerpt.isEmpty {
                        Text(verbatim:"· "+excerpt).foregroundStyle(Color.faint).lineLimit(1)
                    }
                }.font(.system(size:12))
            } else {
                Text(verbatim:caption).lineLimit(2).foregroundStyle(Color.faint).multilineTextAlignment(.leading)
            }
        }
    }
    private func live(_ entry:AtlasTrail.Entry,_ tint:Color)->some View {
        let accent=entry.status=="error" ? Color.peach:tint
        return ViewThatFits(in:.horizontal) {
            HStack(spacing:10) {
                VStack(alignment:.leading,spacing:3) {
                    roles
                    Text("\(item.count) işlem").font(.caption).monospacedDigit().foregroundStyle(Color.faint)
                }.fixedSize(horizontal:true,vertical:false).frame(minWidth:94,alignment:.leading)
                AtlasTarget(entry:entry,tint:tint).frame(minWidth:136)
                HStack(spacing:6) {
                    if entry.status=="running" {
                        Circle().fill(accent).frame(width:6,height:6).shadow(color:accent.opacity(0.5),radius:4)
                    } else if entry.status=="unknown" {Image(systemName:"questionmark.circle")}
                    else {Image(systemName:entry.status=="done" ? "checkmark.circle":"exclamationmark.circle")}
                    Text(entry.verb).fontWeight(.medium)
                }.font(.system(size:11.5)).foregroundStyle(accent).fixedSize()
                Image(systemName:expanded ? "chevron.up":"chevron.down").font(.system(size:9)).foregroundStyle(Color.faint)
            }
            VStack(alignment:.leading,spacing:6) {
                HStack {roles;Spacer(minLength:0);Text(entry.verb).foregroundStyle(accent).font(.caption)
                    Image(systemName:expanded ? "chevron.up":"chevron.down").font(.system(size:9))}
                AtlasTarget(entry:entry,tint:tint)
            }
        }
    }
    private var details:some View {
        let split=item.detail.range(of:"\n\n")
        let task=split.map{String(item.detail[..<$0.lowerBound])} ?? item.detail
        let report=split.map{String(item.detail[$0.upperBound...])} ?? ""
        let long=report.count>260 || report.filter{$0.isNewline}.count>4
        return VStack(alignment:.leading,spacing:10) {
            Text(verbatim:task).textSelection(.enabled).foregroundStyle(Color.faint)
                .frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true)
            if let trail=item.trail,!trail.entries.isEmpty {
                AtlasHistory(trail:trail,tint:item.specialist?.color ?? .sea)
            }
            if !report.isEmpty {
                Divider()
                Text(verbatim:long && !completeReport ? String(report.prefix(240))+"…":report)
                    .lineLimit(long && !completeReport ? 4:nil).textSelection(.enabled)
                    .fixedSize(horizontal:false,vertical:true).lineSpacing(2)
                if long {
                    Button(completeReport ? "Raporu daralt":"Tüm raporu göster"){completeReport.toggle()}
                        .buttonStyle(.plain).foregroundStyle(Color.lilac)
                }
            }
        }.padding(12)
    }
    var body:some View {
        let tint=item.specialist?.color ?? Color.sea
        VStack(alignment:.leading,spacing:0) {
            Button {expanded.toggle()} label:{
                HStack(spacing:10) {
                    Image(systemName:item.icon).font(.system(size:14,weight:.medium)).foregroundStyle(tint)
                        .frame(width:30,height:30).surface(tint.opacity(0.105),9)
                    if item.status=="running",let entry=item.trail?.entries.first {
                        live(entry,tint)
                    } else {summary}
                }.padding(10).contentShape(Rectangle())
            }.buttonStyle(Action()).accessibilityHint("Alt görevi, araçları ve raporu göster")
            if expanded {
                Divider()
                if let target=item.reviewOf,let reviewer=item.specialist {
                    Text("\(reviewer.title) uzmanının incelediği rapor · \(target.title)")
                        .foregroundStyle(Color.lilac).padding(.horizontal,12).padding(.top,10)
                }
                details
            }
        }.surface(.ink.opacity(0.48),10,edge:.rule)
    }
}

struct SpecialistRunCard:View {
    let team:TeamRoute
    let helpers:[Activity]
    let finished:Bool
    var peerReview:PeerReviewStage?
    var writes:[AtlasWrite]=[]
    @State private var why=false

    private var info:String {
        let names=team.roles.names
        let prefix=team.mode == .manual ? "Seçimin": "Öneri"
        return (names.isEmpty ? "":prefix+" · "+names+"\n")+team.reason
    }
    private var feedback:(String,String,Color)? {
        switch peerReview {
        case .assessing:
            return ("sparkle",finished ? "İki inceleme de Qwen’e iletildi.":"Qwen iki incelemeyi değerlendiriyor.",.lilac)
        case .edited:
            return ("pencil.line","Qwen incelemeden sonra kodu düzenledi.",.sea)
        case .readback:
            return ("doc.text.magnifyingglass","Qwen kodu düzenledi ve değişen dosyaları yeniden okudu.",.sea)
        case .denied:
            return ("hand.raised","İnceleme sonrasındaki işlem reddedildi.",.peach)
        case .partial:
            return ("exclamationmark.circle","İki inceleme birden alınamadı.",.peach)
        case .skipped:
            return ("minus.circle","Karşılıklı inceleme atlandı.",.faint)
        case nil:
            return nil
        }
    }
    var body:some View {
        let reports=helpers.filter{$0.reviewOf == nil}
        let reviews=helpers.filter{$0.reviewOf != nil}
        let done=reports.filter{$0.status=="done"}.count
        let reviewed=reviews.filter{$0.status=="done"}.count
        let missing=team.roles.filter{role in !reports.contains(where:{$0.specialist==role})}
        if !helpers.isEmpty || peerReview != nil || team.mode == .manual || (team.mode == .auto && !team.roles.isEmpty) {
            VStack(alignment:.leading,spacing:8) {
                HStack(spacing:7) {
                    Button {why.toggle()} label:{
                        HStack(spacing:6) {
                            Image(systemName:"person.2.fill").foregroundStyle(Color.lilac)
                            Text("Uzman ekibi").fontWeight(.semibold)
                            Image(systemName:"info.circle").foregroundStyle(Color.faint)
                        }.padding(.vertical,3)
                    }.buttonStyle(Action()).help("Görev dağıtımını açıkla")
                    Spacer(minLength:2)
                    if !reports.isEmpty {
                        Text("\(done)/\(reports.count) rapor").monospacedDigit().foregroundStyle(Color.sea)
                    }
                    Label("Salt okunur",systemImage:"eye").font(.caption).foregroundStyle(Color.faint).fixedSize()
                }
                if why || helpers.isEmpty && !finished {
                    Text(verbatim:info).foregroundStyle(Color.faint).fixedSize(horizontal:false,vertical:true)
                }
                ForEach(reports) { SpecialistReport(item:$0) }
                if !reviews.isEmpty {
                    HStack {
                        Label("Karşılıklı inceleme",systemImage:"arrow.left.arrow.right")
                            .fontWeight(.semibold).foregroundStyle(Color.lilac)
                        Spacer(minLength:2)
                        Text("\(reviewed)/2 inceleme").monospacedDigit()
                            .foregroundStyle(reviewed==2 ? Color.sea:finished ? .peach:.faint)
                    }.padding(.top,4)
                    ForEach(reviews) { SpecialistReport(item:$0) }
                }
                if !helpers.isEmpty {
                    AtlasBoard(helpers:helpers,writes:writes,finished:finished).equatable()
                }
                if let (icon,text,color)=feedback {
                    Label(text,systemImage:icon).foregroundStyle(color)
                        .fixedSize(horizontal:false,vertical:true).padding(.top,3)
                }
                if finished && team.mode == .manual && !missing.isEmpty {
                    Text(verbatim:"Başlamayan uzmanlar · "+missing.names).foregroundStyle(Color.peach)
                } else if finished && helpers.isEmpty {
                    Text("Bu görevde uzman çağrısı kaydedilmedi.").foregroundStyle(Color.faint)
                }
            }.font(.system(size:12.5)).foregroundStyle(Color.bright)
                .padding(11).surface(.lilac.opacity(0.055),13,edge:.lilac.opacity(0.16))
        }
    }
}
