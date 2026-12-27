import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct PerformanceLink: View {
    @ObservedObject var store:PerformanceStore
    @Environment(\.openWindow) private var openWindow
    var body:some View {
        Button {openWindow(id:"performance")} label:{
            HStack(spacing:9) {
                Image(systemName:"waveform.path.ecg").font(.system(size:14,weight:.medium))
                    .frame(width:17).foregroundStyle(store.issue.isEmpty ? Color.sea:.peach)
                Text("Ajan performansı").font(.system(size:13,weight:.medium))
                Spacer()
                if !store.issue.isEmpty {Image(systemName:"exclamationmark.triangle").foregroundStyle(Color.peach)}
                else if store.needsSetup {Text("Kur").font(.system(size:11,weight:.semibold)).foregroundStyle(Color.sea)}
                else if !store.enabled {Image(systemName:"pause.circle")}
                Image(systemName:"arrow.up.right").font(.system(size:10))
            }.padding(.horizontal,10).frame(height:34).foregroundStyle(Color.bright)
                .surface(.white.opacity(0.035),9,edge:.rule)
        }.buttonStyle(Action()).help("Yerel telemetri merkezi  ⇧⌘L").accessibilityLabel("Ajan performansı")
    }
}

private enum MetricFormat {
    static func number(_ n:Double)->String {
        n.formatted(.number.locale(Locale(identifier:"tr_TR")).precision(.fractionLength(1)))
    }
    static func seconds(_ n:Double?)->String {
        guard let n else {return "—"}
        if n>0 && n<0.1 {return "<0,1 sn"}
        if n<60 {return number(n)+" sn"}
        let rounded=Int(n.rounded())
        if rounded>=3600 {return "\(rounded/3600) sa \((rounded%3600)/60) dk"}
        return "\(rounded/60) dk \(rounded%60) sn"
    }
    static func date(_ d:Date)->String {
        d.formatted(.dateTime.locale(Locale(identifier:"tr_TR")).day().month(.abbreviated).hour().minute())
    }
    static func percent(_ n:Int,_ total:Int)->String {
        total==0 ? "—":"%\(Int((100*Double(n)/Double(total)).rounded()))"
    }
}

private extension PerformanceOutcome {
    var tint:Color {
        switch self {
        case .completed:return .sea
        case .failed:return Color(rgb:0xff9791)
        case .stopped:return .peach
        }
    }
}

private struct CurrentPerformance:View {
    @EnvironmentObject var s:Studio
    var body:some View {
        if s.active,let post=s.thread.messages.last,!post.user,!post.ready {
            let helpers=post.runs.filter(\.helper)
            let tools=post.runs.filter{PerformanceTool(rawValue:$0.name) != nil}
            TimelineView(.periodic(from:.now,by:1)) { clock in
                HStack(spacing:14) {
                    Label("Canlı",systemImage:"waveform").fontWeight(.semibold).foregroundStyle(Color.sea)
                    Text(s.connectionLabel)
                    if s.evrenTurn>0 {Text("Tur \(s.evrenTurn)")}
                    if !helpers.isEmpty {Text("\(helpers.filter{$0.status=="running"}.count) aktif uzman")}
                    Text("\(tools.count) araç çağrısı")
                    Spacer()
                    Text(s.review != nil || s.invitation != nil ? "Onay bekliyor":s.phase)
                        .lineLimit(1).foregroundStyle(Color.lilac)
                    Text(MetricFormat.seconds(max(0,clock.date.timeIntervalSince(s.startedAt))))
                }.font(.system(size:12)).monospacedDigit().foregroundStyle(Color.bright)
                    .padding(.horizontal,15).frame(height:37).surface(.sea.opacity(0.065),9,edge:.sea.opacity(0.15))
                    .padding(.bottom,12)
            }
        }
    }
}

private struct MetricTile:View {
    let name:String, value:String, footnote:String, symbol:String
    let color:Color
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Text(name).font(.system(size:12,weight:.medium)).foregroundStyle(Color.faint)
                Spacer()
                Image(systemName:symbol).foregroundStyle(color)
            }
            Text(verbatim:value).font(.system(size:24,weight:.semibold,design:.rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.68)
            Text(verbatim:footnote).font(.system(size:11.5)).foregroundStyle(Color.faint)
                .lineLimit(1).minimumScaleFactor(0.85)
        }.padding(15).frame(maxWidth:.infinity,alignment:.leading)
            .surface(.surface,13,edge:.rule)
    }
}

private struct DurationBars:View {
    let entries:[PerformanceSample]
    @State private var focus:UUID?
    var body:some View {
        let rows=Array(entries.suffix(24))
        let peak=max(0.001,rows.map(\.elapsed).max() ?? 0)
        let selected=rows.first(where:{$0.id==focus}) ?? rows.last
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text("Görev süreleri").fontWeight(.semibold)
                Spacer()
                Text("Son \(rows.count) görev").font(.caption).foregroundStyle(Color.faint)
            }
            HStack(spacing:14) {
                Label("Çalışma",systemImage:"square.fill").foregroundStyle(Color.sea)
                Label("Onay bekleme",systemImage:"square.fill").foregroundStyle(Color.peach)
                Spacer()
                Text("En uzun  "+MetricFormat.seconds(rows.map(\.elapsed).max())).foregroundStyle(Color.faint)
            }.font(.system(size:11.5))
            GeometryReader { geo in
                let w=min(44,geo.size.width/CGFloat(max(rows.count,1)))
                ZStack(alignment:.bottomLeading) {
                    VStack(spacing:0) {
                        ForEach(0..<4,id:\.self) {i in
                            if i>0 {Spacer()}
                            Rectangle().fill(Color.rule).frame(height:1)
                        }
                    }
                    HStack(alignment:.bottom,spacing:0) {
                        ForEach(rows) { row in
                            let h=geo.size.height * CGFloat(row.elapsed/peak)
                            let wait=geo.size.height * CGFloat(row.approvalWait/peak)
                            Button {focus=row.id} label:{
                                VStack(spacing:0) {
                                    Spacer(minLength:0)
                                    if wait>0 {Color.peach.frame(height:wait)}
                                    Color.sea.frame(height:max(0,h-wait))
                                    if h==0 {Color.sea.frame(height:1)}
                                }.frame(width:max(2,w*0.67),height:geo.size.height)
                                    .clipShape(RoundedRectangle(cornerRadius:4))
                                    .opacity(selected?.id==row.id ? 1:0.67)
                                    .frame(width:w,height:geo.size.height)
                                    .background(selected?.id==row.id ? Color.white.opacity(0.05):.clear)
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                                .onHover {if $0 {focus=row.id}}
                                .accessibilityLabel(MetricFormat.date(row.date)+" · "+row.route.title)
                                .accessibilityValue(MetricFormat.seconds(row.elapsed)+" · onay "+MetricFormat.seconds(row.approvalWait))
                        }
                    }
                }
            }.frame(height:96)
            if let selected {
                HStack(spacing:6) {
                    Text(MetricFormat.date(selected.date))
                    Circle().fill(selected.outcome.tint).frame(width:5,height:5)
                    Text(selected.route.title)
                    Spacer()
                    Text(MetricFormat.seconds(selected.elapsed)).foregroundStyle(Color.bright)
                    Text("· Onay "+MetricFormat.seconds(selected.approvalWait))
                }.font(.system(size:11.5)).monospacedDigit().foregroundStyle(Color.faint)
                    .lineLimit(1).minimumScaleFactor(0.78)
            }
        }.padding(16).surface(.surface,14,edge:.rule)
            .help("Bir sütunun üzerine gelerek görevi incele. Çalışma süresi, toplam süreden elle onay bekleyişi çıkarılarak hesaplanır.")
    }
}

private struct OutcomeRing:View {
    let report:PerformanceSummary
    private func fraction(_ count:Int)->CGFloat {CGFloat(count)/CGFloat(max(1,report.rows.count))}
    private func key(_ outcome:PerformanceOutcome,_ n:Int)->some View {
        HStack(spacing:6) {
            Circle().fill(outcome.tint).frame(width:7,height:7)
            Text(outcome.title).foregroundStyle(Color.faint)
            Spacer()
            Text(String(n)).monospacedDigit().fontWeight(.medium)
        }
    }
    var body:some View {
        let all=report.rows.count
        let a=fraction(report.completed)
        let b=a+fraction(report.failed)
        VStack(alignment:.leading,spacing:14) {
            Text("Yanıt durumu").fontWeight(.semibold)
            HStack(spacing:18) {
                ZStack {
                    Circle().stroke(Color.rule,lineWidth:9)
                    Circle().trim(from:0,to:a).stroke(PerformanceOutcome.completed.tint,lineWidth:9).rotationEffect(.degrees(-90))
                    Circle().trim(from:a,to:b).stroke(PerformanceOutcome.failed.tint,lineWidth:9).rotationEffect(.degrees(-90))
                    Circle().trim(from:b,to:1).stroke(PerformanceOutcome.stopped.tint,lineWidth:9).rotationEffect(.degrees(-90))
                    Text(MetricFormat.percent(report.completed,all)).font(.system(size:21,weight:.bold,design:.rounded))
                }.frame(width:88,height:88).padding(.leading,4)
                VStack(spacing:10) {
                    key(.completed,report.completed)
                    key(.failed,report.failed)
                    key(.stopped,report.stopped)
                }.font(.system(size:12))
            }.frame(height:105)
            Text("Tamamlanan yanıt, kodun doğru çalıştığını göstermez.")
                .font(.system(size:11.5)).foregroundStyle(Color.faint).fixedSize(horizontal:false,vertical:true)
        }.padding(16).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).surface(.surface,14,edge:.rule)
    }
}

private struct PerformanceOverview:View {
    let report:PerformanceSummary
    private func tally(_ title:String,_ label:String,_ accent:Color = .bright)->some View {
        VStack(alignment:.leading,spacing:6) {
            Text(title).font(.system(size:11.5)).foregroundStyle(Color.faint)
            Text(verbatim:label).font(.system(size:15,weight:.semibold,design:.rounded)).monospacedDigit().foregroundStyle(accent)
        }.lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth:.infinity,alignment:.leading)
    }
    var body:some View {
        VStack(spacing:13) {
            HStack(spacing:11) {
                MetricTile(name:"Görev",value:String(report.rows.count),footnote:"Toplam "+MetricFormat.seconds(report.total),symbol:"tray.full",color:.sea)
                MetricTile(name:"Ortalama süre",value:MetricFormat.seconds(report.average),footnote:"Onay süresi dahil",symbol:"clock",color:.peach)
                MetricTile(name:"İlk metin",value:MetricFormat.seconds(report.first),footnote:"Medyan · \(report.firstTimes.count) ölçüm",symbol:"text.bubble",color:.lilac)
                MetricTile(name:"Çıktı hızı",value:report.rate.map{MetricFormat.number($0)+" t/sn"} ?? "—",
                           footnote:report.measured==0 ? "Token sayısı yok":"\(report.tokens) token · \(report.measured) ölçüm",symbol:"bolt",color:.sea)
                    .help("Çıktı tokenı bildirilen görevlerde toplam token / toplam süre. Araçlar ve bekleme dahil.")
            }
            HStack(alignment:.top,spacing:12) {
                DurationBars(entries:report.rows)
                OutcomeRing(report:report).frame(width:308)
            }.fixedSize(horizontal:false,vertical:true)
            HStack(spacing:10) {
                tally("Onay bekleme",MetricFormat.seconds(report.wait),.peach)
                tally("Elle onay","\(report.manual)")
                tally("Otomatik onay","\(report.automatic)")
                tally("Ret","\(report.rejected)")
                tally("Araç çağrısı","\(report.calls.total)")
                tally("Uzman raporu","\(report.helpers.counts.done) / \(report.helpers.counts.total)",.lilac)
            }.padding(16).surface(.surface,12,edge:.rule)
            HStack(spacing:14) {
                Label("\(report.requests) istek",systemImage:"arrow.up.right.circle")
                Label("\(report.retries) yeniden deneme",systemImage:"arrow.clockwise")
                Label("\(report.compactions) araç geçmişi sıkıştırması",systemImage:"arrow.down.right.and.arrow.up.left")
                Spacer()
            }.font(.system(size:11.5)).foregroundStyle(Color.faint)
                .help("Yalnızca çalıştırıcının bildirdiği olaylar sayılır.")
        }
    }
}

private struct PerformanceBreakdown:View {
    let report:PerformanceSummary
    let agents:Bool
    private func row(_ title:String,_ symbol:String,_ stats:PerformanceCounts,_ foot:String,_ color:Color,_ peak:Double)->some View {
        HStack(spacing:18) {
            HStack(spacing:11) {
                Image(systemName:symbol).frame(width:33,height:33).foregroundStyle(color).surface(color.opacity(0.09),10)
                VStack(alignment:.leading,spacing:4) {
                    Text(verbatim:title).fontWeight(.semibold)
                    Text(verbatim:foot).font(.system(size:11.5)).foregroundStyle(Color.faint)
                }
            }.frame(width:261,alignment:.leading)
            VStack(alignment:.leading,spacing:7) {
                Text(MetricFormat.seconds(stats.average)).monospacedDigit()
                GeometryReader { geo in
                    ZStack(alignment:.leading) {
                        Capsule().fill(Color.rule)
                        if let t=stats.average,t>0 {
                            Capsule().fill(color).frame(width:max(2,geo.size.width*CGFloat(t/max(peak,t))))
                        }
                    }
                }.frame(height:5)
            }.help("\(stats.timed) çağrıda süre bildirildi.")
            Text("\(stats.done)/\(stats.total)").foregroundStyle(Color.sea).frame(width:84,alignment:.trailing)
            Text("\(stats.failed)").foregroundStyle(stats.failed==0 ? Color.faint:.peach).frame(width:47,alignment:.trailing)
            Text("\(stats.stopped)").frame(width:79,alignment:.trailing)
        }.padding(.horizontal,16).frame(height:66).surface(.surface,11,edge:.rule)
    }
    var body:some View {
        let peak=(agents ? report.agents.values.compactMap{$0.counts.average}:report.tools.values.compactMap{$0.average}).max() ?? 0
        VStack(alignment:.leading,spacing:9) {
            HStack(spacing:18) {
                Text(agents ? "UZMAN":"ARAÇ").frame(width:261,alignment:.leading)
                Text("ORTALAMA SÜRE").frame(maxWidth:.infinity,alignment:.leading)
                Text(agents ? "RAPOR":"TAMAM").frame(width:84,alignment:.trailing)
                Text("HATA").frame(width:47,alignment:.trailing)
                Text("DURDU").frame(width:79,alignment:.trailing)
            }.smallTitle().padding(.horizontal,16).padding(.vertical,5)
            if agents {
                let roles=Specialist.allCases.map{Optional($0)}+[nil]
                ForEach(roles,id:\.self){ role in
                    if let agent=report.agents[role] {
                        row(role?.title ?? "Diğer yardımcı",role?.icon ?? "person.2",agent.counts,
                            "\(agent.reads) okuma · \(agent.reviewed)/\(agent.reviews) inceleme",.lilac,peak)
                    }
                }
                Text("Rapor sayısı ilk görevleri ve karşılıklı incelemeleri kapsar. Paralel çağrıların süreleri çakışabilir. Okumalar başlatılan işlemlerdir.")
                    .font(.system(size:12)).foregroundStyle(Color.faint).padding(.top,4)
            } else {
                ForEach(PerformanceTool.allCases,id:\.self) { tool in
                    if let value=report.tools[tool] {
                        row(tool == .blocked ? "Engellenen işlemler":Activity.title(tool.rawValue),
                            Activity(id:"",name:tool.rawValue,label:"").icon,value,
                            "\(value.total) çağrı · \(value.denied) ret",.sea,peak)
                    }
                }
                Text("Ana ajanın araçları ve engellenen istekler gösterilir. Bildirilen araç süreleri onay bekleyişini içerebilir. Uzmanların okumalarını Uzmanlar sekmesinde görebilirsin.")
                    .font(.system(size:12)).foregroundStyle(Color.faint).padding(.top,4)
            }
        }.monospacedDigit()
    }
}

private struct PerformanceRow:View {
    let item:PerformanceSample
    @State private var open=false
    private var subtitle:String {
        [MetricFormat.date(item.date),item.thinking?.title].compactMap{$0}.joined(separator:" · ")
    }
    var body:some View {
        let report=PerformanceSummary([item])
        VStack(alignment:.leading,spacing:0) {
            Button {open.toggle()} label:{
                HStack(spacing:12) {
                    Image(systemName:open ? "chevron.down":"chevron.right").font(.caption).frame(width:12)
                    VStack(alignment:.leading,spacing:3) {
                        Text(item.route.title).fontWeight(.medium)
                        Text(verbatim:subtitle).font(.caption).foregroundStyle(Color.faint)
                    }
                    Spacer()
                    Text("\(report.helpers.counts.total) uzman").foregroundStyle(Color.faint)
                    Text("\(report.calls.total) araç").foregroundStyle(Color.faint)
                    Text(verbatim:item.tokens.map{"\($0) token"} ?? "—").frame(width:97,alignment:.trailing)
                    Text(MetricFormat.seconds(item.elapsed)).frame(width:98,alignment:.trailing)
                    Text(item.outcome.title).foregroundStyle(item.outcome.tint).fontWeight(.medium)
                        .frame(width:90,alignment:.trailing)
                }.monospacedDigit().padding(14).contentShape(Rectangle())
            }.buttonStyle(Action())
            if open {
                Divider()
                VStack(alignment:.leading,spacing:9) {
                    HStack(spacing:18) {
                        Text("İlk metin  "+MetricFormat.seconds(item.first))
                        Text("Onay bekleme  "+MetricFormat.seconds(item.approvalWait))
                        Text("\(item.manual) elle · \(item.automatic) otomatik · \(item.rejected) ret")
                    }
                    Text("\(item.requests) istek · \(item.retries) yeniden deneme · \(item.compactions) sıkıştırma")
                    ForEach(item.helpers.indices,id:\.self) {i in
                        let helper=item.helpers[i]
                        let role=helper.role?.title ?? "Yardımcı"
                        HStack {
                            Image(systemName:helper.role?.icon ?? "person.2")
                            Text(verbatim:role+(helper.reviewOf.map{" → "+$0.title} ?? "")).foregroundStyle(Color.lilac)
                            Text("· \(helper.reads) okuma")
                            Spacer()
                            Text(MetricFormat.seconds(helper.seconds))
                            Text(helper.outcome.title).foregroundStyle(helper.outcome.tint)
                        }
                    }
                    ForEach(PerformanceTool.allCases,id:\.self){tool in
                        if let counts=item.tools[tool] {
                            HStack {
                                Text(Activity.title(tool.rawValue)).foregroundStyle(Color.bright)
                                Spacer()
                                Text("\(counts.done)/\(counts.total) tamam · \(counts.failed) hata · \(counts.denied) ret · \(counts.stopped) durdu")
                            }
                        }
                    }
                }.font(.system(size:12)).foregroundStyle(Color.faint).padding(15)
            }
        }.surface(.surface,11,edge:.rule)
    }
}

private enum MetricPage:String,CaseIterable {
    case overview="Özet", agents="Uzmanlar", tools="Araçlar", log="Görevler"
}

struct PerformancePanel:View {
    @ObservedObject var store:PerformanceStore
    @State private var page:MetricPage = .overview
    @State private var route:PerformanceRoute?
    @State private var period:PerformancePeriod = .week
    @State private var clearing=false
    @State private var saveProblem=false
    @State private var details=false
    @State private var now=Date()

    private func chooseFolder() {
        let dialog=NSOpenPanel()
        dialog.canChooseDirectories=true
        dialog.canChooseFiles=false
        dialog.allowsMultipleSelection=false
        dialog.canCreateDirectories=true
        dialog.prompt="Bu klasörü kullan"
        dialog.message="Telemetri için yerel bir klasör veya Finder’a bağlı bir SMB paylaşımı seç. Yörünge burada Yorunge-Telemetri klasörünü kullanacak. Eski kayıtlar taşınmaz."
        if dialog.runModal() == .OK,let url=dialog.url {store.selectFolder(url)}
    }
    private func export(_ report:PerformanceSummary) {
        let dialog=NSSavePanel()
        dialog.allowedContentTypes=[.commaSeparatedText]
        dialog.nameFieldStringValue="Yorunge-Performans.csv"
        dialog.message="Seçili dönemdeki \(report.rows.count) görev için içeriksiz ölçüm tablosunu kaydet."
        if dialog.runModal() == .OK,let url=dialog.url {
            do {try report.csv().write(to:url,options:.atomic)}
            catch {saveProblem=true}
        }
    }
    private var header:some View {
        HStack(spacing:12) {
            Image(systemName:"waveform.path.ecg").font(.system(size:21,weight:.medium))
                .frame(width:40,height:40).foregroundStyle(Color.sea).surface(.sea.opacity(0.09),12,edge:.sea.opacity(0.15))
            VStack(alignment:.leading,spacing:3) {
                Text("Ajan performansı").font(.system(size:21,weight:.semibold,design:.rounded))
                Text("Yerel telemetri merkezi").font(.system(size:12)).foregroundStyle(Color.faint)
            }
            Spacer()
            if !store.needsSetup && store.issue.isEmpty {
                Toggle(isOn:Binding(get:{store.enabled},set:{store.setEnabled($0)})) {
                    Text(store.enabled ? "Kayıt açık":"Kayıt duraklatıldı").fontWeight(.medium)
                        .foregroundStyle(store.enabled ? Color.sea:Color.peach)
                }.toggleStyle(.switch).controlSize(.small).disabled(store.busy)
                    .help("Kayıt duraklatılınca devam eden görev ve yeni görevler kaydedilmez.")
            }
            Button {details.toggle()} label:{
                Image(systemName:"info.circle").font(.system(size:16)).frame(width:30,height:30).foregroundStyle(Color.faint)
            }.buttonStyle(Action()).accessibilityLabel("Ölçümler ve gizlilik")
                .popover(isPresented:$details) {
                    VStack(alignment:.leading,spacing:12) {
                        Text("Ölçümler ve gizlilik").font(.headline)
                        Text("Her ölçüm, bir isteğin çalıştırıcıya tesliminden yanıtın bitişine kadardır. İlk metin, ekranda gösterilen ilk yanıt parçasına kadar geçen süredir. Hazırlık ve hafıza araması bu sürelere dahil değildir.")
                        Text("Çıktı hızı, token sayısı bildirilen görevlerde toplam çıktı tokenının toplam süreye bölümüdür. Araç ve onay sürelerini de içerir.")
                        Text("İşlem türü, süreler, sonuçlar, sayaçlar ve bitiş dakikası saklanır. Mesaj, kod, dosya yolu, komut, anahtar, model adı veya sunucu adresi ölçümlere eklenmez.")
                        Text("Ortak klasörde her kullanıcının ayrı dosyası vardır. Dosyalara kimin erişebileceğini klasör izinleri belirler. Klasör değiştirdiğinde eski kayıtlar yerinde kalır.")
                    }.font(.system(size:13)).lineSpacing(2).padding(18).frame(width:348)
                        .fixedSize(horizontal:false,vertical:true).background(Color.rail).preferredColorScheme(.dark)
                }
        }.padding(.bottom,18)
    }

    private func choice(_ title:String,_ icon:String,primary:Bool,_ action:@escaping ()->Void)->some View {
        Button(action:action) {
            Label(title,systemImage:icon).fontWeight(.semibold)
                .foregroundStyle(primary ? Color.ink:.bright).padding(.horizontal,17).frame(height:37)
                .surface(primary ? .clear:.field,11,edge:primary ? .clear:.rule)
        }.buttonStyle(Action(filled:primary)).disabled(store.busy)
    }
    private var setup:some View {
        VStack(spacing:17) {
            ZStack {
                Circle().stroke(Color.sea.opacity(0.09),lineWidth:1).frame(width:126,height:126)
                Circle().fill(Color.sea.opacity(0.07)).frame(width:97,height:97)
                Image(systemName:"folder.fill").font(.system(size:47)).foregroundStyle(Color.sea)
                Image(systemName:"waveform.path.ecg").font(.system(size:24,weight:.medium)).foregroundStyle(Color.ink).offset(y:4)
                Image(systemName:"externaldrive.connected.to.line.below")
                    .font(.system(size:17)).frame(width:39,height:39).foregroundStyle(Color.lilac)
                    .surface(.field,14,edge:Color.lilac.opacity(0.28)).offset(x:46,y:31)
            }.accessibilityHidden(true)
            Text("Ölçümler nerede saklansın?").font(.system(size:24,weight:.semibold,design:.rounded))
            Text("Görevlerin ne kadar sürdüğünü, hangi uzmanın yanıt verdiğini ve onayda geçen süreyi buradan izle. Bir konum seçtiğinde kayıt başlar.")
                .foregroundStyle(Color.faint).lineSpacing(3).frame(width:482)
            HStack(spacing:12) {
                choice("Klasör seç…","folder",primary:true,chooseFolder)
                choice("Bu Mac’te sakla","desktopcomputer",primary:false,store.useDefaultFolder)
            }.padding(.vertical,5)
            VStack(spacing:8) {
                Label("NAS için önce Finder’da SMB paylaşımına bağlan, sonra klasörünü seç.",systemImage:"externaldrive")
                Label("Mesajlar, dosya içerikleri ve komutlar kaydedilmez.",systemImage:"lock")
            }.font(.system(size:12)).foregroundStyle(Color.faint)
        }.multilineTextAlignment(.center).frame(maxWidth:.infinity,maxHeight:.infinity)
            .padding(.vertical,16)
            .background(RadialGradient(colors:[Color.sea.opacity(0.045),.clear],center:UnitPoint(x:0.5,y:0.23),startRadius:30,endRadius:275))
            .surface(.rail,18,edge:.rule)
    }

    private var filters:some View {
        HStack(spacing:14) {
            HStack(spacing:4) {
                ForEach(MetricPage.allCases,id:\.self){ item in
                    Button {page=item} label:{
                        Text(item.rawValue).font(.system(size:13,weight:page==item ? .semibold:.medium))
                            .foregroundStyle(page==item ? Color.sea:.faint)
                            .padding(.horizontal,11).frame(height:31)
                            .surface(page==item ? Color.sea.opacity(0.09):.clear,9)
                    }.buttonStyle(Action()).accessibilityAddTraits(page==item ? .isSelected:[])
                }
            }
            Spacer(minLength:1)
            Picker("Çalışma modu",selection:$route) {
                Text("Tüm modlar").tag(nil as PerformanceRoute?)
                ForEach(PerformanceRoute.allCases,id:\.self){ mode in
                    if store.samples.contains(where:{$0.route==mode}) || mode==route {
                        Text(mode.title).tag(Optional(mode))
                    }
                }
            }.labelsHidden().frame(width:158)
            Picker("Dönem",selection:$period) {
                ForEach(PerformancePeriod.allCases,id:\.self){Text($0.title).tag($0)}
            }.labelsHidden().pickerStyle(.segmented).frame(width:195)
        }.padding(.bottom,14)
    }
    private func message(_ icon:String,_ title:String,_ explanation:String)->some View {
        VStack(spacing:13) {
            Image(systemName:icon).font(.system(size:29)).foregroundStyle(Color.sea)
            Text(title).font(.system(size:17,weight:.semibold,design:.rounded))
            Text(explanation).foregroundStyle(Color.faint).multilineTextAlignment(.center)
                .lineSpacing(2).frame(maxWidth:434)
        }.frame(maxWidth:.infinity,minHeight:265).surface(.rail,14,edge:.rule)
    }
    @ViewBuilder private func content(_ report:PerformanceSummary)->some View {
        if report.rows.isEmpty {
            if !store.issue.isEmpty && store.samples.isEmpty {
                message("externaldrive.badge.exclamationmark","Kayıt durdu","Klasörü yeniden bağlayıp tekrar dene. Başka bir klasör seçmek için sol alttaki konum menüsünü kullan.")
            } else if !store.samples.isEmpty {
                message("line.3.horizontal.decrease.circle","Bu seçimde görev yok","Dönemi genişlet veya tüm çalışma modlarını seç.")
            } else if !store.enabled {
                message("pause.circle","Kayıt duraklatıldı","Ölçümleri başlatmak için yukarıdaki kayıt anahtarını aç.")
            } else {
                message("waveform.path.ecg","İlk görev bekleniyor","Yörünge’de yeni bir mesaj gönder. Görev çalışırken canlı durumunu, bittiğinde ölçümlerini burada göreceksin. Önceki sohbetler içe aktarılmaz.")
            }
        } else {
            switch page {
            case .overview: PerformanceOverview(report:report)
            case .agents:
                if report.helpers.counts.total==0 {
                    message("person.2","Uzman çağrısı yok","Bir CLI ajanı seçip Ekip menüsünden uzman ekleyebilirsin.")
                } else {PerformanceBreakdown(report:report,agents:true)}
            case .tools:
                if report.calls.total==0 {
                    message("wrench.and.screwdriver","Araç çağrısı yok","Seçili görevlerde ana ajana ait araç kullanımı bildirilmedi.")
                } else {PerformanceBreakdown(report:report,agents:false)}
            case .log:
                LazyVStack(spacing:8) {
                    ForEach(report.rows.reversed()){row in PerformanceRow(item:row)}
                }
            }
        }
    }
    private func storage(_ report:PerformanceSummary)->some View {
        HStack(spacing:12) {
            if store.needsSetup && store.issue.isEmpty && !store.busy {
                Label("Kayıt başlamadı",systemImage:"pause.circle")
            } else {
                Menu {
                    Button("Klasör seç…",action:chooseFolder)
                    Button("Bu Mac’te sakla",action:store.useDefaultFolder)
                    if !store.issue.isEmpty {Button("Yeniden bağlan",action:store.retry)}
                } label:{
                    Label(store.isCustom ? "Seçilen klasör":"Bu Mac",systemImage:"folder")
                }.fixedSize().disabled(store.busy).accessibilityLabel("Kayıt konumu")
                if let dir=store.directory {
                    Text(verbatim:dir.path).lineLimit(1).truncationMode(.middle).help(dir.path)
                }
            }
            Spacer(minLength:3)
            Text("\(store.samples.count) / \(PerformanceStore.limit) görev · 30 gün").monospacedDigit().fixedSize()
            if !store.needsSetup {
                Button {export(report)} label:{
                    Image(systemName:"square.and.arrow.up").frame(width:28,height:28)
                }.buttonStyle(Action()).disabled(report.rows.isEmpty || store.busy)
                    .help("Filtrelenmiş görevleri CSV olarak kaydet").accessibilityLabel("CSV kaydet")
                Button {clearing=true} label:{
                    Image(systemName:"trash").frame(width:28,height:28)
                }.buttonStyle(Action()).disabled(!store.canClear)
                    .help("Bu konumdaki ölçümlerimi temizle").accessibilityLabel("Ölçümlerimi temizle")
            }
        }.font(.system(size:11.5)).foregroundStyle(Color.faint).frame(height:38)
    }
    var body:some View {
        let report=PerformanceSummary(period.select(store.samples,route:route,now:max(now,store.samples.last?.date ?? now)))
        VStack(alignment:.leading,spacing:0) {
            header
            if !store.issue.isEmpty {
                HStack(spacing:14) {
                    Label(store.issue,systemImage:"exclamationmark.triangle").foregroundStyle(Color.peach)
                    Spacer()
                    Button("Yeniden dene",action:store.retry).disabled(store.busy)
                }.padding(13).surface(.peach.opacity(0.07),11).padding(.bottom,12)
            }
            if store.busy && store.samples.isEmpty {
                ProgressView("Klasör kontrol ediliyor…").frame(maxWidth:.infinity,maxHeight:.infinity)
            } else if store.needsSetup {
                setup
            } else {
                CurrentPerformance()
                filters
                ScrollView {
                    content(report).frame(maxWidth:.infinity,alignment:.topLeading)
                }.id(page).scrollIndicators(.automatic)
            }
            Divider().padding(.top,14)
            storage(report)
        }.font(.system(size:13)).foregroundStyle(Color.bright).tint(.sea)
            .padding(.horizontal,24).padding(.top,14).padding(.bottom,5)
            .frame(minWidth:840,minHeight:590).background(Color.ink.ignoresSafeArea())
            .onAppear {now=Date();store.prune()}
            .onChange(of:store.directory) { _,_ in route=nil;page = .overview;clearing=false }
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for:.seconds(60))
                    if Task.isCancelled {break}
                    now=Date();store.prune()
                }
            }
            .alert("Bu konumdaki ölçümlerin temizlensin mi?",isPresented:$clearing) {
                Button("Vazgeç",role:.cancel){}
                Button("Tüm ölçümlerimi temizle",role:.destructive){store.clear()}
            } message:{Text("Filtre dışındakiler dahil bu kullanıcıya ait tüm performans kayıtları silinir. Sohbetlerine ve diğer klasörlere dokunulmaz. Bu işlem geri alınamaz.")}
            .alert("CSV kaydedilemedi",isPresented:$saveProblem){Button("Tamam",role:.cancel){}}
    }
}
