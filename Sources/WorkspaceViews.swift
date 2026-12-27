import SwiftUI

struct PlanCard:View {
    let plan:AgentPlan
    let live:Bool
    @State private var open:Bool
    init(plan:AgentPlan,live:Bool) {
        self.plan=plan
        self.live=live
        _open=State(initialValue:live)
    }
    private var summary:String {
        if plan.completed==plan.steps.count {return "Plan tamamlandı"}
        if !live {return "Açık adımlar kaldı"}
        if let i=plan.activeIndex {return plan.steps[i]}
        return "Görev planı"
    }
    private func step(_ i:Int)->some View {
        let state=plan.statuses[i]
        let working=state == .working && live
        let finished=state == .completed
        let color:Color=working ? .lilac:finished ? .sea:.faint
        return HStack(spacing:9) {
            Image(systemName:finished ? "checkmark.circle.fill" : working ? "circle.inset.filled":"circle")
                .font(.system(size:13)).foregroundStyle(color).frame(width:16)
            Text(verbatim:plan.steps[i]).lineLimit(1).fontWeight(working ? .semibold:.regular)
                .foregroundStyle(working ? Color.bright:Color.faint).help(plan.steps[i])
            Spacer(minLength:0)
            if working {Text("Şimdi").font(.system(size:11,weight:.medium)).foregroundStyle(color)}
        }.frame(height:24).id(i)
            .accessibilityElement(children:.ignore)
            .accessibilityLabel((finished ? "Tamamlandı" : working ? "Çalışıyor" : "Açık") + " · " + plan.steps[i])
    }
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            Button {open.toggle()} label:{
                HStack(spacing:9) {
                    Image(systemName:"checklist").foregroundStyle(Color.sea)
                    Text(open ? "Görev planı" : summary).fontWeight(.semibold).lineLimit(1)
                    Spacer(minLength:3)
                    HStack(spacing:3) {
                        ForEach(plan.steps.indices,id:\.self) { i in
                            Capsule().fill(plan.statuses[i] == .completed ? Color.sea:
                                live && plan.statuses[i] == .working ? Color.lilac:Color.white.opacity(0.13))
                                .frame(width:12,height:4)
                        }
                    }
                    Text("\(plan.completed)/\(plan.steps.count)").monospacedDigit().foregroundStyle(Color.faint)
                    Image(systemName:open ? "chevron.up":"chevron.down").font(.system(size:10)).foregroundStyle(Color.faint)
                }.padding(.horizontal,12).frame(height:36)
            }.buttonStyle(Action()).help("Ajanın görev planı")
            if open {
                ScrollViewReader { reader in
                    ScrollView {
                        VStack(spacing:0) {ForEach(plan.steps.indices,id:\.self) {i in step(i)}}
                            .padding(.horizontal,12)
                    }.scrollBounceBehavior(.basedOnSize)
                        .frame(height:CGFloat(min(plan.steps.count,4)*24)).padding(.bottom,9)
                        .onChange(of:plan.activeIndex,initial:true){_,i in
                            if let i {reader.scrollTo(i,anchor:.center)}
                        }
                }
            }
        }.font(.system(size:12.5)).surface(.surface,12,edge:live ? .sea.opacity(0.16):.rule)
    }
}

struct RunActions:View {
    @EnvironmentObject var s:Studio
    @EnvironmentObject var panel:PreviewSession
    let item:Activity
    var body:some View {
        if item.status=="done",let path=item.relativePath,s.thread.root != nil {
            HStack(spacing:7) {
                if PreviewFiles.isEntry(path) {
                    Button {panel.open(s.previewScope,path:path)} label:{
                        Label("Sağda önizle",systemImage:"play.fill")
                            .foregroundStyle(Color.sea).padding(.horizontal,11).frame(height:30)
                            .surface(.sea.opacity(0.07),9,edge:.sea.opacity(0.12))
                    }.buttonStyle(Action()).disabled(s.testing).help(path)
                }
                if let id=item.undoID, s.undoStore.contains(id) {
                    Button {s.offerUndo(id)} label:{
                        Label("Geri al",systemImage:"arrow.uturn.backward")
                            .foregroundStyle(s.active ? Color.faint:Color.bright)
                            .padding(.horizontal,11).frame(height:30).surface(.white.opacity(0.035),9,edge:.rule)
                    }.buttonStyle(Action()).disabled(s.active)
                        .help(s.active ? "Görev bitince bu değişikliği geri alabilirsin." : "Bu değişikliği incele ve geri al · "+path)
                }
            }.font(.system(size:12,weight:.medium)).frame(maxWidth:.infinity,alignment:.leading)
        }
    }
}

struct RevertPanel:View {
    @EnvironmentObject var s:Studio
    let item:UndoReview
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Label("Değişikliği geri al",systemImage:"arrow.uturn.backward.circle")
                .font(.system(size:20,weight:.semibold,design:.rounded))
            Text(verbatim:item.root.path).font(.system(size:12,design:.monospaced)).foregroundStyle(Color.faint)
            Text(verbatim:item.info.path).font(.system(size:14,weight:.semibold,design:.monospaced))
            ScrollView {ChangeDiff(preview:item.info.preview)}
                .frame(height:245).surface(.ink,12,edge:.rule)
            Text(item.info.created ? "Bu adımda oluşturulan dosya silinecek. Klasörleri ve diğer dosyaları koruyacağız." :
                 "Bu dosyayı değişiklikten hemen önceki içeriğine döndüreceğiz. Diğer dosyalar korunacak.")
                .foregroundStyle(item.info.created ? Color.peach:Color.faint).fixedSize(horizontal:false,vertical:true)
            HStack {
                Spacer()
                Button("Vazgeç"){s.undoReview=nil}.keyboardShortcut(.cancelAction)
                Button {s.revert(item)} label:{
                    Text(item.info.created ? "Dosyayı sil ve geri al":"Önceki içeriği yükle")
                        .fontWeight(.semibold).foregroundStyle(Color.ink).padding(.horizontal,15).frame(height:35)
                        .surface(item.info.created ? Color.peach:.sea,10)
                }.buttonStyle(Action())
            }
        }.font(.system(size:13)).padding(22).frame(width:590).background(Color.rail).foregroundStyle(Color.bright)
    }
}

struct TestConsentPanel:View {
    @EnvironmentObject var s:Studio
    let item:TestInvitation

    var body:some View {
        let visual=item.test.visual
        ManualReviewSheet(id:item.id,title:visual ? "Oynayıp görüntüleri göndereyim mi?":"Bu sayfayı test edeyim mi?",icon:visual ? "gamecontroller":"checkmark.rectangle.stack",
            root:item.root,path:item.test.path,
            fallback:"Sayfanın beklendiği gibi çalışıp çalışmadığını \(item.test.steps.count) adımda kontrol edeceğim.",
            approveTitle:visual ? "Oyna ve görüntüleri gönder":"Testi başlat",approveIcon:"play.fill",
            decide:{s.answerTest(item,allow:$0)}) {
            if visual {
                VStack(alignment:.leading,spacing:7) {
                    Label("Yalnızca sağdaki HTML önizlemesi",systemImage:"rectangle.righthalf.inset.filled")
                        .fontWeight(.semibold).foregroundStyle(Color.lilac)
                    Text("Sayfayı yeniden açıp aşağıdaki hamleleri deneyeceğim. Panelde görünen proje içeriği dahil, ilk ve son kareyi Qwen’e ve Muşmula’nın aynı modeldeki ayrı denetimine göndereceğim. Kareler sohbet arşivine yazılmaz.")
                    if let target=s.thread.unsloth {
                        Text(verbatim:target.address + (target.address.hasPrefix("http://") ? " · Şifresiz HTTP":""))
                            .font(.system(size:12,design:.monospaced)).foregroundStyle(Color.peach)
                    }
                }.fixedSize(horizontal:false,vertical:true).padding(12).surface(.lilac.opacity(0.06),10,edge:.lilac.opacity(0.18))
            } else {
            Text("Sağdaki sayfayı baştan açacağım. Sayfadaki ilerlemen sıfırlanacak. Sadece listedeki adımları deneyeceğim. Ajana sonucu ve kaç adımın geçtiğini bildireceğim.")
                .lineSpacing(2).fixedSize(horizontal:false,vertical:true).foregroundStyle(Color.faint)
            }
            Label("Sayfa çevrimdışı çalışır. Hamleler en fazla 35 saniye sürer.",systemImage:"lock")
                .foregroundStyle(Color.sea).fixedSize(horizontal:false,vertical:true)
            VStack(alignment:.leading,spacing:8) {
                Text("Test adımları").fontWeight(.semibold)
                VStack(alignment:.leading,spacing:10) {
                    ForEach(item.test.steps.indices,id:\.self) {i in
                        HStack(alignment:.firstTextBaseline,spacing:10) {
                            Text("\(i+1)").font(.system(size:12,weight:.semibold,design:.rounded))
                                .foregroundStyle(Color.lilac).frame(width:23,height:23).surface(.lilac.opacity(0.1),7)
                            Text(verbatim:item.test.steps[i].title).fixedSize(horizontal:false,vertical:true)
                                .textSelection(.enabled)
                        }
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(14).surface(.ink,12,edge:.rule)
            }
        }
    }
}

struct TrialBanner:View {
    @EnvironmentObject var s:Studio
    @EnvironmentObject var panel:PreviewSession
    let trial:Trial
    private var confirmed:Bool {trial.passed==true && (!trial.test.visual || trial.visualVerdict == .verified)}
    private var color:Color {trial.passed==nil ? .lilac:confirmed ? .sea:.peach}
    private var status:String {
        if trial.reviewing {return "Muşmula inceliyor"}
        if trial.passed==nil {return trial.test.visual ? "Qwen oynuyor":"Test çalışıyor"}
        if trial.test.visual {
            if trial.visualVerdict == .repair {return "Düzeltme gerekiyor"}
            return confirmed ? "Hamle doğrulandı":"Sonuç belirsiz"
        }
        return confirmed ? "Test geçti":"Test başarısız"
    }
    private var detail:String {
        if trial.reviewing {return "İlk ve son kare karşılaştırılıyor."}
        if trial.passed != nil {return trial.verdict}
        if trial.step>0 {return trial.test.steps[trial.step-1].title}
        return "Sayfa yükleniyor…"
    }
    var body:some View {
        HStack(spacing:10) {
            Image(systemName:trial.passed==nil ? (trial.reviewing ? "eye.circle":"play.circle") : confirmed ? "checkmark.circle.fill":"exclamationmark.circle.fill")
                .foregroundStyle(color).font(.system(size:17))
            VStack(alignment:.leading,spacing:4) {
                HStack {
                    Text(status).fontWeight(.semibold).foregroundStyle(color)
                    Text("\(trial.passed == nil ? trial.step : trial.count)/\(trial.test.steps.count)")
                        .monospacedDigit().foregroundStyle(Color.faint)
                }
                Text(verbatim:detail).foregroundStyle(Color.bright).lineLimit(2).help(detail)
            }
            Spacer(minLength:0)
            Button {
                let active=trial.passed==nil
                s.dismissTrial(trial.id)
                if active {panel.close()}
            } label:{
                Image(systemName:trial.passed==nil ? "stop.fill":"xmark")
                    .foregroundStyle(trial.passed==nil ? Color.peach:Color.faint).frame(width:26,height:26)
            }.buttonStyle(Action()).accessibilityLabel(trial.passed==nil ? "Testi durdur":"Test sonucunu gizle")
        }.font(.system(size:12)).padding(10).surface(color.opacity(0.06),10,edge:color.opacity(0.16))
            .padding(.horizontal,12).padding(.bottom,9)
    }
}

struct VisualCheckCard:View {
    let report:PlayReport
    let evidence:PlayEvidence?
    private static let mascot=Bundle.main.url(forResource:"Musmula",withExtension:"png").flatMap(NSImage.init(contentsOf:))
    @State private var selected:Int?
    private var info:(title:String,icon:String,tint:Color,detail:String) {
        switch report.status {
        case .verified:return ("Etkileşim doğrulandı","checkmark.seal.fill",.sea,"Test edilen hamlenin sonucu iki görüntüde doğrulandı.")
        case .repair:return ("Düzeltme gerekiyor","wrench.and.screwdriver.fill",.peach,"Test bir sorun gösterdi. Sonraki sürümü tekrar denetle.")
        case .uncertain:return ("Kanıt yetersiz","questionmark.circle.fill",.peach,"Görsel sonuç kesinleşmedi. Daha belirgin bir etkileşim dene.")
        case .changed:return ("Yeniden test gerekli","arrow.clockwise.circle.fill",.peach,"Son sürümün tüm değişiklikleri görsel olarak doğrulanmadı.")
        case .missing:return ("Test tamamlanmadı","pause.circle.fill",.peach,"Sonuç alınamadı. Görevin tamamlandığı doğrulanmadı.")
        }
    }
    private var pictures:[Data] {evidence?.frames ?? []}
    @ViewBuilder private func frame(_ i:Int)->some View {
        if pictures.indices.contains(i),let picture=NSImage(data:pictures[i]) {
            Button {selected=i} label:{
                VStack(spacing:4) {
                    Image(nsImage:picture).resizable().scaledToFit().frame(maxWidth:.infinity).frame(height:122)
                        .padding(4).surface(.ink,8,edge:.rule)
                    Text(i==0 ? "Önce":"Sonra").font(.system(size:11,weight:.medium)).foregroundStyle(Color.faint)
                }
            }.buttonStyle(.plain).help("Görüntüyü büyüt")
            .popover(isPresented:Binding(get:{selected==i},set:{if !$0 {selected=nil}})){
                VStack(spacing:8) {
                    Text(i==0 ? "Test öncesi":"Test sonrası").font(.headline)
                    Image(nsImage:picture).resizable().scaledToFit().frame(maxWidth:560,maxHeight:410)
                }.padding(14).background(Color.rail).foregroundStyle(Color.bright)
            }
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            HStack(spacing:10) {
                if let avatar=Self.mascot {
                    Image(nsImage:avatar).resizable().interpolation(.high).scaledToFit().frame(width:54,height:54)
                }
                VStack(alignment:.leading,spacing:3) {
                    Text("MUŞMULA  ·  GÖRSEL TEST").font(.system(size:10,weight:.bold)).tracking(0.9).foregroundStyle(Color.faint)
                    Label(info.title,systemImage:info.icon).font(.system(size:14,weight:.semibold)).foregroundStyle(info.tint)
                }
                Spacer()
                if report.round>0 {Text("\(report.round)/3").font(.system(size:12,weight:.medium,design:.rounded))
                    .foregroundStyle(info.tint).padding(.horizontal,9).padding(.vertical,5).surface(info.tint.opacity(0.10),8)}
            }
            Text(verbatim:evidence?.feedback ?? info.detail).textSelection(.enabled).lineSpacing(2)
                .font(.system(size:13)).foregroundStyle(Color.bright).fixedSize(horizontal:false,vertical:true)
            if pictures.count==2 {
                HStack(spacing:9) {
                    frame(0)
                    Image(systemName:"arrow.right").foregroundStyle(Color.faint)
                    frame(1)
                }
            }
        }.padding(13).surface(info.tint.opacity(0.055),13,edge:info.tint.opacity(0.24))
    }
}
