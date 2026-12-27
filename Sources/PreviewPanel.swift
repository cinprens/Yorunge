import AppKit
import SwiftUI

extension Studio {
    var previewScope:PreviewScope {PreviewScope(thread:thread.id,root:thread.root)}
}

struct PreviewToggle:View {
    @EnvironmentObject private var s:Studio
    @EnvironmentObject private var panel:PreviewSession
    var body:some View {
        Button {panel.toggle(s.previewScope)} label:{
            HStack(spacing:7) {
                Image(systemName:"rectangle.righthalf.inset.filled")
                Text("Önizle").fontWeight(.semibold)
            }.font(.system(size:13)).padding(.horizontal,11).frame(height:31)
                .foregroundStyle(panel.isOpen ? Color.ink:Color.sea)
                .surface(panel.isOpen ? Color.sea:.sea.opacity(0.07),10,edge:Color.sea.opacity(0.18))
        }.fixedSize().buttonStyle(Action()).keyboardShortcut("p",modifiers:[.command,.shift])
            .accessibilityLabel(panel.isOpen ? "Önizlemeyi kapat":"Önizle")
            .help("Sağda önizle · HTML ve Python  ⇧⌘P")
    }
}

/// Keep the conversation mounted across layout changes, including expansion.
/// The grabber uses a fixed coordinate space so that the divider never drifts.
struct PreviewSplit<Content:View>:View {
    @EnvironmentObject private var panel:PreviewSession
    @AppStorage("preview.widthFraction") private var fraction=0.46
    @State private var initial:CGFloat?
    @State private var hover=false
    let content:Content
    init(@ViewBuilder _ content:()->Content) {self.content=content()}

    private func constrained(_ width:CGFloat,in total:CGFloat)->CGFloat {
        max(350,min(total-504,width))
    }
    private func grip(_ width:CGFloat,_ total:CGFloat)->some View {
        ZStack {
            Color.clear
            Rectangle().fill(Color.rule).frame(width:1)
            Capsule().fill(hover || initial != nil ? Color.sea:Color.faint.opacity(0.45)).frame(width:3,height:35)
        }.frame(width:10).contentShape(Rectangle())
        .onHover {over in
            hover=over
            if over {NSCursor.resizeLeftRight.set()} else {NSCursor.arrow.set()}
        }
        .gesture(DragGesture(minimumDistance:1,coordinateSpace:.global).onChanged {v in
            if initial==nil {initial=width}
            fraction=Double(constrained((initial ?? width)-v.translation.width,in:total)/max(total,1))
        }.onEnded {_ in initial=nil})
        .onTapGesture(count:2){fraction=0.46}
        .accessibilityLabel("Önizleme genişliği")
        .accessibilityAdjustableAction {direction in
            fraction=Double(constrained(width+(direction == .increment ? 28:-28),in:total)/max(total,1))
        }.help("Genişliği ayarlamak için sürükle. Sıfırlamak için çift tıkla.")
    }
    var body:some View {
        GeometryReader {g in
            let total=g.size.width
            let full=panel.isOpen && panel.expanded
            let right=full ? total:constrained(total*CGFloat(fraction),in:total)
            let left=full ? 0:panel.isOpen ? max(0,total-right-10):total
            HStack(spacing:0) {
                content.frame(width:full ? total:left).frame(maxHeight:.infinity)
                    .frame(width:left,alignment:.leading).clipped()
                    .disabled(full).allowsHitTesting(!full).accessibilityHidden(full)
                if panel.isOpen {
                    grip(right,total).frame(width:full ? 0:10).clipped().accessibilityHidden(full)
                    PreviewPanel().frame(width:right)
                }
            }.frame(width:total,height:g.size.height)
        }
    }
}

private struct PreviewIcon:View {
    let icon:String
    let title:String
    var tint:Color = .faint
    let action:()->Void
    var body:some View {
        Button(action:action) {
            Image(systemName:icon).font(.system(size:13,weight:.medium))
                .frame(width:28,height:28).foregroundStyle(tint)
        }.buttonStyle(Action()).help(title).accessibilityLabel(title)
    }
}

private struct PreviewPanel:View {
    @EnvironmentObject var s:Studio
    @EnvironmentObject var panel:PreviewSession

    private var toolbar:some View {
        HStack(spacing:4) {
            Menu {
                if let scope=panel.scope {
                    if let page=panel.document,let root=page.root,!page.python,
                       panel.testingID==nil {
                        Button {s.offerTool(root:root,path:page.path)} label:{
                            Label("Araçlara ekle…",systemImage:"square.stack.3d.up.badge.plus")
                        }
                        Divider()
                    }
                    ForEach(panel.files,id:\.self) {path in
                        Button {panel.open(scope,path:path)} label:{
                            Label(path,systemImage:path==panel.document?.path && panel.document?.root != nil ? "checkmark":"doc")
                        }
                    }
                    if !panel.files.isEmpty {Divider()}
                    if scope.root != nil {
                        Button("Dosyaları yeniden tara"){panel.open(scope)}
                    }
                }
                Button("Proje klasörü seç…"){chooseFolder()}.disabled(s.active)
            } label:{
                HStack(spacing:7) {
                    Image(systemName:panel.document?.python == true ? "terminal":"macwindow").foregroundStyle(Color.sea)
                    Text(verbatim:panel.document?.path ?? "Önizleme").fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                }.padding(.horizontal,7).frame(height:29)
            }.menuStyle(.borderlessButton).menuIndicator(.visible).fixedSize(horizontal:false,vertical:true)
            .accessibilityLabel("Önizleme dosyası").accessibilityValue(panel.document?.path ?? "Dosya seç")
            .help(panel.document?.path ?? "Proje dosyaları")
            Spacer(minLength:4)
            PreviewIcon(icon:"arrow.clockwise",title:"Yenile  ⌥⌘R"){panel.reload()}
                .keyboardShortcut("r",modifiers:[.option,.command]).disabled(panel.loading)
            PreviewIcon(icon:panel.expanded ? "arrow.down.right.and.arrow.up.left":"arrow.up.left.and.arrow.down.right",
                        title:panel.expanded ? "Sohbete dön":"Önizlemeyi genişlet"){panel.expanded.toggle()}
            PreviewIcon(icon:"xmark",title:"Paneli kapat"){panel.close()}
        }.font(.system(size:13)).padding(.horizontal,9).frame(height:44)
    }

    private func chooseFolder() {
        let old=s.previewScope
        s.pickFolder()
        if old != s.previewScope {panel.open(s.previewScope)}
    }
    private var emptyPanel:some View {
        VStack(spacing:14) {
            Image(systemName:panel.error.isEmpty ? "rectangle.on.rectangle":"exclamationmark.triangle")
                .font(.system(size:28,weight:.light)).foregroundStyle(panel.error.isEmpty ? Color.sea:.peach)
                .frame(width:62,height:62).surface(Color.sea.opacity(0.06),18)
            Text(panel.error.isEmpty ? "Sağda önizle":"Önizleme açılamadı")
                .font(.system(size:19,weight:.semibold,design:.rounded))
            Text(!panel.error.isEmpty ? panel.error : s.thread.root==nil ?
                 "HTML veya Python dosyası olan bir proje seç. Sohbetteki kod bloklarını da burada açabilirsin." :
                 "Bu klasörde uygun bir HTML veya Python dosyası bulunamadı. Dosya oluşturduktan sonra listeyi yenile.")
                .foregroundStyle(Color.faint).font(.system(size:13)).lineSpacing(3)
                .fixedSize(horizontal:false,vertical:true)
            if s.thread.root == nil {
                Button {chooseFolder()} label:{
                    Label("Klasör seç",systemImage:"folder").padding(.horizontal,15).frame(height:34)
                        .foregroundStyle(Color.ink)
                }.buttonStyle(Action(filled:true)).disabled(s.active)
            } else {
                Button {panel.open(s.previewScope)} label:{
                    Label("Dosyaları tara",systemImage:"arrow.clockwise").padding(.horizontal,15).frame(height:34)
                        .foregroundStyle(Color.sea).surface(.sea.opacity(0.08),10)
                }.buttonStyle(Action())
            }
        }.multilineTextAlignment(.center).frame(maxWidth:285).padding(22)
            .frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    var body:some View {
        VStack(spacing:0) {
            toolbar.disabled(s.testing)
            Rectangle().fill(Color.rule).frame(height:1)
            if panel.changed {
                HStack {
                    Label("Projede değişiklik var",systemImage:"circle.fill").font(.caption)
                    Spacer()
                    Button("Yenile"){panel.reload()}.buttonStyle(.plain).fontWeight(.semibold)
                }.foregroundStyle(Color.peach).padding(.horizontal,15).padding(.vertical,9)
                    .background(Color.peach.opacity(0.06))
            }
            if panel.loading {
                ProgressView().controlSize(.small).frame(maxWidth:.infinity,maxHeight:.infinity)
            } else if let doc=panel.document {
                PreviewWorkspace(document:doc).id(doc.id)
            } else {emptyPanel}
        }.background(Color.rail)
            .overlay(alignment:.top){Rectangle().fill(Color.rule).frame(height:1)}
    }
}

private struct PreviewWorkspace:View {
    @EnvironmentObject private var s:Studio
    @EnvironmentObject private var panel:PreviewSession
    @StateObject private var python=PreviewPython()
    @State private var approval=false
    @State private var showCode:Bool
    @State private var mobile=false
    @State private var pickingArea=false
    @State private var stopped=false
    @State private var webReady=false
    @State private var webError:String?
    let document:PreviewDocument

    init(document:PreviewDocument) {
        self.document=document
        _showCode=State(initialValue:document.python)
    }
    private var currentTrial:Trial? {
        guard let id=document.testID,let trial=s.trial,trial.id==id else {return nil}
        return trial
    }
    private var running:Bool {document.python ? python.running:!stopped && webError==nil}
    private var state:String {
        if document.python {
            if python.running {return "Çalışıyor"}
            if python.output.isEmpty {return "Onay gerekli"}
            if python.failed {return "Hata"}
            return python.output == "Durduruldu." ? "Durduruldu":"Tamamlandı"
        }
        return stopped ? "Durduruldu":webError != nil ? "Hata":webReady ? "Çalışıyor":"Yükleniyor"
    }
    private func segment(_ code:Bool,_ title:String,_ icon:String)->some View {
        Button {showCode=code} label:{
            HStack(spacing:5) {
                Image(systemName:icon)
                Text(title)
            }.font(.system(size:12,weight:.medium)).frame(height:26).padding(.horizontal,9)
                .foregroundStyle(showCode==code ? Color.sea:.faint)
                .surface(showCode==code ? Color.sea.opacity(0.1):Color.clear,7)
        }.buttonStyle(.plain).accessibilityAddTraits(showCode==code ? .isSelected:[])
    }
    private var controls:some View {
        HStack(spacing:5) {
            HStack(spacing:0) {
                segment(false,document.python ? "Çıktı":"Önizleme",document.python ? "terminal":"play")
                segment(true,"Kod","chevron.left.forwardslash.chevron.right")
            }.padding(3).surface(.ink,10,edge:.rule)
            Spacer(minLength:0)
            if !document.python,document.root != nil,s.nativeAgentMode,!s.testing {
                Menu {
                    if s.canPlayTest {
                        Button {panel.expanded=false;s.draftPlayTest(path:document.path,fix:true)} label:{
                            Label("Oyna, düzelt ve tekrar dene",systemImage:"gamecontroller")
                        }
                        Button {panel.expanded=false;s.draftPlayTest(path:document.path,fix:false)} label:{
                            Label("Yalnızca oyna ve denetle",systemImage:"eye")
                        }
                        Button {pickingArea=true} label:{
                            Label("Alan işaretle",systemImage:"rectangle.dashed")
                        }.disabled(showCode || !running || !webReady)
                        Divider()
                    }
                    Button {panel.expanded=false;s.draftWebTest(path:document.path)} label:{
                        Label("Metin ve düğme testi",systemImage:"checklist")
                    }
                } label:{
                    ViewThatFits(in:.horizontal) {
                        Label("Qwen ile test",systemImage:"gamecontroller").fixedSize()
                        Image(systemName:"gamecontroller").frame(width:17)
                    }.font(.system(size:12,weight:.medium)).padding(.horizontal,8).frame(height:28)
                        .foregroundStyle(Color.lilac).surface(.lilac.opacity(0.085),8,edge:.lilac.opacity(0.12))
                }.menuStyle(.borderlessButton).fixedSize(horizontal:false,vertical:true)
                    .disabled(s.active || !s.thread.draft.isEmpty || !s.draftImages.isEmpty || s.importingImages || pickingArea)
                    .accessibilityLabel("Qwen ile test et")
                    .help(!s.thread.draft.isEmpty ? "Önce taslağını gönder veya temizle.":"Denemek istediğin testi taslağa ekle")
            }
            if showCode {
                PreviewIcon(icon:"doc.on.doc",title:"Kodu kopyala"){clip(document.source)}
            } else if !document.python {
                PreviewIcon(icon:mobile ? "desktopcomputer":"iphone",title:mobile ? "Tam genişlik":"Telefon genişliği",
                            tint:mobile ? .sea:.faint){mobile.toggle()}
            }
            if running {
                PreviewIcon(icon:"stop.fill",title:"Önizlemeyi durdur",tint:.peach){
                    if document.python {python.stop()} else {stopped=true;webReady=false}
                }
            } else {
                Button {
                    if document.python {approval=true}
                    else {webError=nil;stopped=false;showCode=false}
                } label:{
                    Label("Çalıştır",systemImage:"play.fill").font(.system(size:12,weight:.semibold))
                        .foregroundStyle(Color.ink).frame(height:29).padding(.horizontal,10)
                }.buttonStyle(Action(filled:true)).disabled(document.python && s.active)
                    .help(document.python && s.active ? "Sohbet görevi tamamlanınca çalıştırabilirsin.":"Çalıştır")
            }
        }.padding(.horizontal,13).frame(height:53)
    }
    private var web:some View {
        GeometryReader {g in
            if stopped || webError != nil {
                VStack(spacing:12){
                    Image(systemName:stopped ? "stop.circle":"exclamationmark.triangle").font(.title)
                    Text(webError ?? "Önizleme durduruldu.").font(.callout).multilineTextAlignment(.center)
                }.foregroundStyle(Color.faint).padding(20).frame(width:g.size.width,height:g.size.height)
            } else {
                let activeID=currentTrial?.passed==nil ? currentTrial?.id:nil
                PreviewWeb(root:document.root,path:document.path,html:document.data,
                    test:activeID == nil ? nil:currentTrial?.test,standalone:document.standalone,
                    onStep:{number in if let activeID {s.testStep(activeID,number:number)}},
                    onFrames:{images in if let activeID {s.testFrames(activeID,images)}},
                    onResult:{ok,message in if let activeID {s.finishTest(activeID,ok:ok,reason:message)}}) {reason in
                    webReady=reason==nil
                    webError=reason
                }.frame(width:mobile ? min(375,max(1,g.size.width-14)):g.size.width,
                        height:mobile ? min(760,max(1,g.size.height-14)):g.size.height)
                    .clipShape(RoundedRectangle(cornerRadius:mobile ? 19:0))
                    .overlay(RoundedRectangle(cornerRadius:mobile ? 19:0).strokeBorder(Color.faint.opacity(mobile ? 0.35:0)))
                    .overlay {
                        if pickingArea && !s.active && !showCode {
                            TestRegion { area in
                                pickingArea=false
                                panel.expanded=false
                                s.draftPlayTest(path:document.path,fix:false,region:area)
                            }
                        }
                    }
                    .frame(width:g.size.width,height:g.size.height)
                    .overlay {if !webReady {ProgressView().frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.ink)}}
            }
        }
    }
    private var output:some View {
        VStack(alignment:.leading,spacing:14) {
            Label(PreviewPython.command,systemImage:"terminal").foregroundStyle(Color.sea)
            if python.running {
                HStack {ProgressView().controlSize(.small);Text("Program çalışıyor…")}
            } else {
                ScrollView {
                    Text(verbatim:python.output.isEmpty ? "Çalıştır’a basınca kodu inceleyip onaylayabilirsin." : python.output)
                        .textSelection(.enabled).lineSpacing(3).frame(maxWidth:.infinity,alignment:.leading)
                        .foregroundStyle(python.failed ? Color.peach:.bright)
                }
            }
            Spacer(minLength:0)
        }.font(.system(size:13,design:.monospaced)).padding(16).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
    var body:some View {
        VStack(spacing:0) {
            if pickingArea && !s.active {
                HStack {
                    Label("İncelenecek alanı sürükleyerek seç",systemImage:"rectangle.dashed").foregroundStyle(Color.sea)
                    Spacer()
                    Button("Vazgeç"){pickingArea=false}.keyboardShortcut(.cancelAction)
                }.font(.system(size:12)).padding(.horizontal,13).frame(height:53)
            } else {controls.disabled(s.testing)}
            if let trial=currentTrial {TrialBanner(trial:trial)}
            ZStack {
                Group {if document.python {output} else {web}}
                    .opacity(showCode ? 0:1).allowsHitTesting(!showCode && !s.testing).accessibilityHidden(showCode || s.testing)
                if showCode {PreviewCode(text:document.source).background(Color.ink)}
            }.background(Color.ink).clipShape(RoundedRectangle(cornerRadius:12))
                .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(Color.rule)).padding(.horizontal,12)
            HStack(spacing:6) {
                Circle().fill(running ? Color.sea:Color.peach).frame(width:6,height:6)
                Text(state)
                Spacer()
                Label(document.python ? "Geçici kopya":"Çevrimdışı",systemImage:"lock.shield")
                    .help(document.python ? "Yalnızca bu kodun bir kopyası çalışır.":"Yerel web önizlemesi. Harici bağlantılar kapalı.")
            }.font(.system(size:11.5,weight:.medium)).foregroundStyle(Color.faint).padding(.horizontal,17).frame(height:36)
        }.onDisappear{python.stop()}.onChange(of:s.active){_,active in if active {pickingArea=false}}
        .sheet(isPresented:$approval) {
            VStack(alignment:.leading,spacing:14) {
                Label("Python programını çalıştır",systemImage:"terminal").font(.title2).fontWeight(.semibold)
                Text(verbatim:document.path).font(.system(size:13,design:.monospaced)).foregroundStyle(Color.faint)
                PreviewCode(text:document.source).frame(height:255).background(Color.ink).clipShape(RoundedRectangle(cornerRadius:10))
                Text(PreviewPython.command).font(.system(size:13,weight:.medium,design:.monospaced)).foregroundStyle(Color.sea)
                Text("Yalnızca yukarıdaki kod, ayrı bir geçici klasörde çalışır. Ağ ve etkileşimli giriş kapalıdır. Süre sınırı 60 saniyedir. Çıktı modele gönderilmez.")
                    .font(.callout).foregroundStyle(Color.faint).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
                HStack {
                    Spacer()
                    Button("Vazgeç"){approval=false}.keyboardShortcut(.cancelAction)
                    Button {
                        approval=false
                        guard panel.document?.id==document.id,panel.scope==s.previewScope,!s.active else {return}
                        showCode=false
                        python.runApproved(document.data)
                    } label:{
                        Label("Bir kez çalıştır",systemImage:"play.fill").padding(.horizontal,15).frame(height:34)
                            .foregroundStyle(Color.ink)
                    }.buttonStyle(Action(filled:true))
                }
            }.padding(22).frame(width:560).foregroundStyle(Color.bright).background(Color.rail)
        }
    }
}

/// AppKit's plain text view keeps selection and copying usable on large files.
private struct PreviewCode:NSViewRepresentable {
    let text:String
    func makeNSView(context:Context)->NSScrollView {
        let view=NSTextView.scrollableTextView()
        let editor=view.documentView as! NSTextView
        editor.isEditable=false
        editor.isRichText=false
        editor.isSelectable=true
        editor.isAutomaticLinkDetectionEnabled=false
        editor.textContainerInset=NSSize(width:10,height:13)
        editor.font=NSFont.monospacedSystemFont(ofSize:12.5,weight:.regular)
        editor.textColor=NSColor(Color.bright)
        editor.backgroundColor=NSColor(Color.ink)
        editor.string=text
        return view
    }
    func updateNSView(_ view:NSScrollView,context:Context){}
}

private struct TestRegion:View {
    let chosen:(String)->Void
    @State private var bounds=CGRect.zero
    var body:some View {
        GeometryReader { proxy in
            ZStack(alignment:.topLeading) {
                Color.black.opacity(0.22)
                if bounds.width>2 && bounds.height>2 {
                    RoundedRectangle(cornerRadius:6).fill(Color.sea.opacity(0.15))
                        .overlay {RoundedRectangle(cornerRadius:6).strokeBorder(Color.sea,lineWidth:2)}
                        .frame(width:bounds.width,height:bounds.height)
                        .position(x:bounds.midX,y:bounds.midY)
                }
            }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:2)
                .onChanged { value in
                    let a=value.startLocation,b=value.location
                    let area=CGRect(x:min(a.x,b.x),y:min(a.y,b.y),width:abs(a.x-b.x),height:abs(a.y-b.y))
                    bounds=area.intersection(CGRect(origin:.zero,size:proxy.size))
                }.onEnded { _ in
                    guard bounds.width>4,bounds.height>4,proxy.size.width>0,proxy.size.height>0 else {return}
                    func x(_ v:CGFloat)->Int {Int((1000*v/proxy.size.width).rounded())}
                    func y(_ v:CGFloat)->Int {Int((1000*v/proxy.size.height).rounded())}
                    chosen("Seçtiğim bölgenin sol üstü (\(x(bounds.minX)), \(y(bounds.minY))), sağ altı (\(x(bounds.maxX)), \(y(bounds.maxY))). Her iki eksen 0–1000 ölçeğinde, başlangıç sol üst köşe.")
                })
        }
    }
}
