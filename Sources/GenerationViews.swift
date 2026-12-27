import SwiftUI

private func countText(_ n:Int) -> String {
    n.formatted(.number.locale(Locale(identifier:"tr_TR")))
}

private extension ThinkingMode {
    var icon:String {
        switch self {
        case .quick:return "bolt.fill"
        case .balanced:return "scale.3d"
        case .max:return "brain.head.profile"
        case .ultra:return "sparkles"
        }
    }
    var hint:String {
        switch self {
        case .quick:return "Düşünmeyi kapatır. Kısa sorular için."
        case .balanced:return "Günlük işler ve küçük değişiklikler."
        case .max:return "Planlama ve zor kod sorunları."
        case .ultra:return "Ayrıntılı inceleme. Daha uzun sürebilir."
        }
    }
    func level(_ features:ModelFeatures?)->String {
        guard let effort else {return "Kapalı"}
        guard let supported=features?.levels else {return effort}
        guard let index=ModelFeatures.knownLevels.firstIndex(of:effort),!supported.isEmpty else {return "Açık"}
        return ModelFeatures.knownLevels[...index].last(where:supported.contains) ?? supported[0]
    }
}

private struct ThinkingPicker:View {
    @EnvironmentObject private var s:Studio
    @State private var presented=false
    var body:some View {
        let mode=s.thinkingMode
        Button {presented.toggle()} label:{
            HStack(spacing:6) {
                Image(systemName:mode.icon)
                Text(mode.title)
                Image(systemName:"chevron.down").font(.system(size:9,weight:.semibold))
            }.fixedSize().padding(.horizontal,9).frame(height:28)
                .foregroundStyle(Color.lilac).surface(.lilac.opacity(0.09),8,edge:.lilac.opacity(0.14))
        }.buttonStyle(Action()).disabled(s.active || s.showConsent)
            .accessibilityLabel("Düşünme düzeyi").accessibilityValue(mode.title)
            .help("Ana ajanın düşünme düzeyini ayarla")
            .popover(isPresented:$presented,arrowEdge:.top){
                VStack(alignment:.leading,spacing:6) {
                    Label("Düşünme düzeyi",systemImage:"brain.head.profile")
                        .font(.system(size:15,weight:.semibold)).padding(.bottom,5)
                    ForEach(ThinkingMode.allCases) { option in
                        let selected=mode==option
                        let disabled=option == .quick && s.modelFeatures?.alwaysOn==true
                        Button {
                            s.chooseThinking(option)
                            presented=false
                        } label:{
                            HStack(spacing:11) {
                                Image(systemName:option.icon).font(.system(size:16))
                                    .frame(width:30,height:30).foregroundStyle(selected ? Color.sea:Color.lilac)
                                VStack(alignment:.leading,spacing:4) {
                                    HStack {
                                        Text(option.title).fontWeight(.semibold)
                                        Text(disabled ? "Devre dışı":option.level(s.modelFeatures))
                                            .font(.system(size:11,weight:.medium,design:.monospaced))
                                            .foregroundStyle(Color.faint)
                                        Spacer()
                                        if selected {Image(systemName:"checkmark.circle.fill").foregroundStyle(Color.sea)}
                                    }
                                    Text(disabled ? "Bu modelde düşünme hep açık.":option.hint)
                                        .font(.system(size:12)).foregroundStyle(Color.faint)
                                        .fixedSize(horizontal:false,vertical:true)
                                }
                            }.padding(9).contentShape(Rectangle())
                                .surface(selected ? .sea.opacity(0.085):.clear,10,edge:selected ? .sea.opacity(0.22):.clear)
                        }.buttonStyle(Action()).disabled(disabled).opacity(disabled ? 0.62:1)
                    }
                    Divider().padding(.vertical,4)
                    Text("Bu sohbette ana ajan için geçerli. Modelin desteklediği düzey kullanılır. Hız ve süre değişebilir.")
                        .foregroundStyle(Color.faint).font(.system(size:12)).fixedSize(horizontal:false,vertical:true)
                }.padding(15).frame(width:343).foregroundStyle(Color.bright).background(Color.rail).preferredColorScheme(.dark)
            }
    }
}

/// One actual upstream request, never the sum of all CLI rounds. Drafts stay
/// local, so we explicitly label any approximation instead of tokenizing remotely.
private struct WindowReading {
    let limit:Int?
    let used:Int
    let measurement:TokenUse?
    @MainActor init(_ s:Studio) {
        let last=s.thread.messages.last
        let measured=last?.contextUsage
        let draft = !s.thread.draft.isEmpty || !s.draftImages.isEmpty
        limit=s.contextCapacity
        if !draft,let measured,measured.valid {
            measurement=measured
            used=measured.total
        } else {
            measurement=nil
            var bytes=s.thread.recentTurns.reduce(0) { $0+$1.body.utf8.count+12 }
            if s.active,let last,!last.user,!last.ready {
                bytes += last.body.utf8.count + (s.thread.messages.dropLast().last?.body.utf8.count ?? 0)
            }
            bytes += s.thread.draft.utf8.count
            used=(bytes+2)/3
        }
    }
    var left:Int? {limit.map {max(0,$0-used)}}
    var fraction:Double {min(1,Double(used)/Double(limit ?? 1))}
    var tint:Color {limit==nil ? .faint : fraction>=0.8 ? .peach:.sea}
    var compactTitle:String {
        guard let left else {return "Bağlam"}
        return (measurement==nil && used>0 ? "≈ ":"")+countText(left)
    }
    var title:String {
        guard let left else {return "Bağlam"}
        if measurement==nil && used==0 {return "Bağlam · "+countText(left)}
        return (measurement==nil ? "≈ ":"")+countText(left)+" token kaldı"
    }
}

/// Render only when opened. Extracting old excerpts is unnecessary on every
/// keystroke or streamed token in the normal composer.
struct ContextPanel:View {
    @EnvironmentObject var s:Studio
    @Environment(\.dismiss) private var dismiss
    @State private var custom=""
    @State private var page=0
    @State private var confirmForget=false

    init(page:Int=0) {_page=State(initialValue:page)}

    private func metric(_ label:String,_ value:String,_ color:Color = .bright)->some View {
        VStack(alignment:.leading,spacing:4) {
            Text(label).font(.system(size:11)).foregroundStyle(Color.faint).lineLimit(1)
            Text(verbatim:value).font(.system(size:16,weight:.semibold,design:.rounded))
                .monospacedDigit().foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.72)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private func hint(_ text:String)->some View {
        Text(verbatim:text).foregroundStyle(Color.faint).fixedSize(horizontal:false,vertical:true)
    }
    private func budget(_ info:WindowReading,_ window:ContextWindow?)->some View {
        VStack(alignment:.leading,spacing:13) {
            if let limit=info.limit,let left=info.left {
                HStack(alignment:.firstTextBaseline,spacing:6) {
                    Text((info.measurement==nil ? "≈ ":"")+countText(left))
                        .font(.system(size:25,weight:.semibold,design:.rounded)).foregroundStyle(info.tint)
                    Text("token kaldı").foregroundStyle(Color.faint)
                    Spacer()
                    Text("%"+countText(Int((info.fraction*100).rounded()))+" dolu").foregroundStyle(info.tint)
                }
                GeometryReader { proxy in
                    ZStack(alignment:.leading) {
                        Capsule().fill(Color.white.opacity(0.10))
                        Capsule().fill(info.tint).frame(width:proxy.size.width*info.fraction)
                    }
                }.frame(height:6)
                HStack {
                    if let use=info.measurement {
                        metric("Girdi",countText(use.prompt))
                        metric("Çıktı",countText(use.completion))
                    } else {metric("Kullanım",countText(info.used))}
                    metric("Kapasite",countText(limit))
                }
                hint(info.measurement != nil ? "Sunucunun son ana model turu için bildirdiği kullanım." :
                    "Metin tahmini. Araçlar, sistem iletileri ve görseller gönderim sırasında hesaba katılır.")
            }
            if s.modelFeatures?.contextLength==nil && !s.readingFeatures {
                hint("Sunucudan kapasite alınamadı. Araç geçmişini de kısaltmak için bu sohbete modelin token sınırını gir.")
                HStack {
                    TextField("Token sayısı",text:$custom).textFieldStyle(.roundedBorder)
                    Button(custom.isEmpty ? "Sıfırla":"Uygula") {
                        s.thread.contextFallback=ModelFeatures.limit(Int(custom))
                    }.disabled(s.active || s.showConsent || (custom.isEmpty ? s.thread.contextFallback==nil:ModelFeatures.limit(Int(custom))==nil))
                }
            }
            Divider()
            Toggle(isOn:Binding(get:{s.compactionEnabled},set:{s.setCompaction($0)})) {
                HStack {
                    Label("Otomatik sıkıştırma",systemImage:"arrow.down.right.and.arrow.up.left")
                        .fontWeight(.semibold)
                    Spacer()
                    Text(s.compactionEnabled ? "Açık":"Kapalı")
                        .foregroundStyle(s.compactionEnabled ? Color.sea:Color.faint)
                }
            }.toggleStyle(.switch).controlSize(.small).tint(.sea).disabled(s.active || s.showConsent)
            if s.compactionEnabled {
                if !s.keepsTaskNotes {
                    hint("Yerel sohbet kaydı kapalı veya kullanılamıyor. Sadece görev içindeki araç geçmişi kısaltılabilir.")
                } else if let window {
                    let count=window.compactedPairs
                    hint(count==0 ? "Eski turlar ve uzun araç çıktıları gerektiğinde kısaltılır. Mesajların bu sohbette kalır." :
                        "Sıradaki istekte \(window.retained.count/2) tur tam kalacak. \(count) eski turdan seçilen parçaları Özet’te görebilirsin.")
                    HStack {
                        metric("Tahmini girdi","≈ "+countText(window.estimatedTokens),.lilac)
                        metric("Yanıt payı",countText(window.reserve))
                    }.padding(11).surface(.field,10)
                    if let limit=info.limit,window.estimatedTokens+window.reserve>limit {
                        Label("İstek ve yanıt payı kapasiteyi aşabilir. Görsel sayısını veya düşünme düzeyini azaltabilirsin.",systemImage:"exclamationmark.triangle")
                            .foregroundStyle(Color.peach).fixedSize(horizontal:false,vertical:true)
                    }
                } else {hint("Eski araç çıktıları gerektiğinde kısaltılır.")}
                if s.thread.taskCheckpoint != nil {hint("Kapatırsan bu sohbetin görev notu da silinir.")}
            } else {hint("Yalnızca son sekiz tura kadar konuşma geçmişi kullanılır. Görev notu tutulmaz.")}
        }
    }
    @ViewBuilder private func history(_ window:ContextWindow?)->some View {
        if let window {
            HStack(spacing:10) {
                metric("Tam tur",String(window.retained.count/2),.sea)
                metric("Kısaltılan tur",String(window.compactedPairs),.lilac)
                metric("Yanıt payı",countText(window.reserve))
            }.padding(12).surface(.field,10)
            if window.compactedPairs>0 {
                if window.displaySummary.isEmpty {
                    hint("Eski turlardan güvenle eklenebilecek veya pencereye sığan bir alıntı bulunamadı.")
                } else {
                    Text("SEÇİLEN ALINTILAR").smallTitle()
                    ScrollView {
                        Text(verbatim:window.displaySummary).frame(maxWidth:.infinity,alignment:.leading)
                            .textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                    }.frame(height:174)
                }
            } else {hint("Şu an tüm uygun konuşma turları sığıyor. Sıkıştırma gerektiğinde eski iletilerden seçilen parçalar burada görünecek.")}
            let saved=window.rawTokens-window.estimatedTokens
            if saved>0 {
                Label("Tüm geçmişe göre yaklaşık \(countText(saved)) token daha az",systemImage:"arrow.down.right")
                    .foregroundStyle(Color.sea).fontWeight(.medium)
            }
            hint("Sonraki gönderim için yerel tahmin. Arama ve görev talimatları eklendiğinde seçim değişebilir. Özgün mesajlar korunur.")
        } else {
            hint(s.active ? "Yeni özet, bu yanıt bittiğinde hazırlanır." : "Özet için yerel sohbet kaydını ve bu sohbette otomatik sıkıştırmayı aç.")
        }
    }
    @ViewBuilder private func noteLines(_ title:String,_ rows:[String],icon:String,color:Color)->some View {
        if !rows.isEmpty {
            Text(title).smallTitle()
            ForEach(rows.indices,id:\.self) { i in
                HStack(alignment:.top,spacing:7) {
                    Image(systemName:icon).foregroundStyle(color)
                    Text(verbatim:rows[i]).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                }
            }
        }
    }
    @ViewBuilder private var task:some View {
        if let note=s.taskNote {
            ScrollView {
                VStack(alignment:.leading,spacing:9) {
                    Text("GÖREV").smallTitle()
                    Text(verbatim:note.goal).fontWeight(.medium).textSelection(.enabled)
                    hint(note.status)
                    noteLines("EK İSTEKLER",note.updates,icon:"text.bubble",color:.faint)
                    noteLines("AÇIK ADIMLAR",note.open,icon:"circle",color:.peach)
                    noteLines("MODELİN TAMAMLANDI DEDİĞİ ADIMLAR",note.completed,icon:"checkmark.circle",color:.sea)
                    noteLines("DEĞİŞEN DOSYALAR",note.files,icon:"doc",color:.lilac)
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.trailing,8)
            }.frame(height:244)
            hint("“Devam et” yazdığında bu not aynı sohbete eklenir. Eski onaylar geçerli olmaz.")
            HStack {
                Button("Notu unut") {confirmForget=true}.disabled(s.active || s.showConsent)
                    .confirmationDialog("Görev notu silinsin mi?",isPresented:$confirmForget,titleVisibility:.visible) {
                        Button("Notu unut",role:.destructive) {s.forgetTaskNote()}
                    } message:{Text("Sohbet mesajların korunacak.")}
                Spacer()
                if note.unfinished {
                    Button {s.resumeTask();dismiss()} label:{
                        Text("Devam taslağı hazırla").fontWeight(.semibold)
                            .padding(.horizontal,11).frame(height:30)
                            .foregroundStyle(s.canResumeTask ? Color.ink:Color.faint)
                    }.buttonStyle(Action(filled:s.canResumeTask)).disabled(!s.canResumeTask)
                        .help("Taslağı değiştirmeden önce mesaj kutusunun boş olması gerekir.")
                }
            }
        } else {
            Label("Henüz görev notu yok",systemImage:"bookmark").fontWeight(.semibold).foregroundStyle(Color.lilac)
            hint(s.keepsTaskNotes ? "Hedef, açık adımlar, değişen dosyalar ve test durumu burada görünür. Not bu ajana aittir. Ajanı değiştirirsen silinir." : "Görev notu için yerel sohbet kaydı ve otomatik sıkıştırma açık olmalı.")
        }
    }
    var body:some View {
        let window = !s.active && s.keepsTaskNotes && page != 2 ? s.prepareConversation(s.currentPrompt).window:nil
        VStack(alignment:.leading,spacing:13) {
            HStack {
                Label("Bağlam ve hafıza",systemImage:"brain.head.profile").font(.system(size:15,weight:.semibold))
                Spacer()
                if s.readingFeatures {ProgressView().controlSize(.small)}
                else {
                    Button {Task {await s.refreshModelFeatures()}} label:{
                        Image(systemName:"arrow.clockwise").frame(width:24,height:24)
                    }.buttonStyle(Action()).help("Model kapasitesini yenile").accessibilityLabel("Kapasiteyi yenile")
                }
            }
            Picker("Görünüm",selection:$page) {
                Text("Bağlam").tag(0)
                Text("Özet").tag(1)
                Text("Görev notu").tag(2)
            }.labelsHidden().pickerStyle(.segmented)
            switch page {
            case 1:history(window)
            case 2:task
            default:budget(WindowReading(s),window)
            }
        }.font(.system(size:12.5)).lineSpacing(2).fixedSize(horizontal:false,vertical:true)
            .padding(16).frame(width:363).foregroundStyle(Color.bright).background(Color.rail)
            .preferredColorScheme(.dark).onAppear{custom=s.thread.contextFallback.map(String.init) ?? ""}
    }
}

struct ResumeTaskCard:View {
    @EnvironmentObject var s:Studio
    let note:TaskCheckpoint
    @State private var details=false
    var body:some View {
        HStack(spacing:12) {
            Button {details=true} label:{
                HStack(spacing:10) {
                    Image(systemName:"bookmark.fill").foregroundStyle(Color.lilac)
                    VStack(alignment:.leading,spacing:4) {
                        Text("Görev notu · " + (note.open.isEmpty ? "Kontrol gerekli":"\(note.open.count) açık adım")).fontWeight(.semibold)
                        Text(verbatim:note.open.first.map{"Sırada · "+$0} ?? note.status)
                            .foregroundStyle(Color.faint).lineLimit(2)
                    }.multilineTextAlignment(.leading)
                    Image(systemName:"chevron.down").font(.caption).foregroundStyle(Color.lilac)
                }
            }.buttonStyle(Action()).popover(isPresented:$details){ContextPanel(page:2)}
            Spacer(minLength:0)
            if s.canResumeTask {
                Button {s.resumeTask()} label:{
                    Label("Devam et",systemImage:"arrow.right").fontWeight(.semibold)
                        .padding(.horizontal,10).frame(height:30).foregroundStyle(Color.ink)
                }.buttonStyle(Action(filled:true)).help("Taslak hazırla. Göndermeden önce düzenleyebilirsin.")
            }
        }.font(.system(size:12.5)).padding(12).surface(.lilac.opacity(0.06),11,edge:.lilac.opacity(0.16))
    }
}

private struct ContextIndicator:View {
    @EnvironmentObject private var s:Studio
    @State private var presented=false
    var body:some View {
        let info=WindowReading(s)
        Button {presented.toggle()} label:{
            HStack(spacing:7) {
                ZStack {
                    Circle().stroke(Color.white.opacity(0.16),lineWidth:2.5)
                    if info.limit != nil {
                        Circle().trim(from:0,to:1-info.fraction).stroke(info.tint,style:StrokeStyle(lineWidth:2.5,lineCap:.round))
                            .rotationEffect(.degrees(-90))
                    }
                }.frame(width:14,height:14)
                ViewThatFits(in:.horizontal) {
                    Text(info.title).monospacedDigit().fixedSize()
                    Text(info.compactTitle).monospacedDigit().fixedSize()
                }
            }.padding(.horizontal,5).frame(height:28)
                .foregroundStyle(info.fraction>=0.8 && info.limit != nil ? Color.peach:Color.faint)
        }.buttonStyle(Action()).accessibilityLabel("Model bağlamı").accessibilityValue(info.title)
            .help("Bağlam, özet ve görev notu · "+info.title+(info.measurement==nil ? " · Metin tahmini":" · Son tur"))
            .popover(isPresented:$presented,arrowEdge:.top){ContextPanel()}
    }
}

struct GenerationBar:View {
    @EnvironmentObject private var s:Studio
    var body:some View {
        HStack(spacing:8) {
            AttachmentButton()
            if s.modelFeatures?.reasoning != false {ThinkingPicker()}
            TeamButton()
            if s.canPlayTest {PlayTestPicker()}
            if s.importingImages {ProgressView().controlSize(.mini).accessibilityLabel("Görsel hazırlanıyor")}
            Spacer(minLength:0)
            ContextIndicator()
        }.font(.system(size:12,weight:.medium)).frame(height:28)
            .task(id:[s.unslothProfile?.address ?? "",s.thread.model,s.nativeAgentTitle]){
                await s.refreshModelFeatures()
            }
    }
}

/// Per-message choice. It requests a verification loop, without granting
/// write, command or preview permissions.
private struct PlayTestPicker:View {
    @EnvironmentObject var s:Studio
    @State private var details=false
    var body:some View {
        let on=s.verifyPreview
        Button {
            if on {s.requestPlayTest(false)} else {details=true}
        } label:{
            HStack(spacing:5) {
                Image(systemName:on ? "gamecontroller.fill":"gamecontroller").font(.system(size:15))
                ViewThatFits(in:.horizontal) {
                    Text("Oyna ve denetle").fixedSize()
                    Color.clear.frame(width:0)
                }
                if on {Image(systemName:"xmark").font(.system(size:9,weight:.bold))}
            }.padding(.horizontal,8).frame(height:28)
                .foregroundStyle(on ? Color.ink:Color.sea)
                .surface(on ? .sea:.sea.opacity(0.065),8,edge:.sea.opacity(0.18))
        }.buttonStyle(Action()).disabled(s.active || s.showConsent)
            .accessibilityLabel("Oyna ve denetle").accessibilityValue(on ? "Bu görev için açık":"Kapalı")
            .help(on ? "Bu görevde görsel testi kapat":"Qwen oynasın, Muşmula sonucu denetlesin")
            .popover(isPresented:$details,arrowEdge:.top){
                VStack(alignment:.leading,spacing:13) {
                    Label("Oyna ve denetle",systemImage:"gamecontroller.fill")
                        .font(.system(size:16,weight:.semibold)).foregroundStyle(Color.sea)
                    Text("Qwen sağ panelde HTML oyununu oynar. Muşmula ilk ve son görüntüyü karşılaştırır. Hata bulursa Qwen düzeltme önerip yeniden deneyebilir.")
                    Label("Sadece sağ panelin iki karesi, her onaylı testte bağlı Unsloth modeline gider.",systemImage:"rectangle.on.rectangle")
                    Label("En fazla 3 tur. Dosya ve test onay ayarların geçerli kalır.",systemImage:"checkmark.shield")
                    Button {s.requestPlayTest(true);details=false} label:{
                        Text("Bu görev için aç").fontWeight(.semibold).frame(maxWidth:.infinity).frame(height:33)
                    }.buttonStyle(Action(filled:true))
                }.font(.system(size:13)).lineSpacing(2).fixedSize(horizontal:false,vertical:true)
                    .padding(16).frame(width:318).background(Color.rail).foregroundStyle(Color.bright).preferredColorScheme(.dark)
            }
    }
}
