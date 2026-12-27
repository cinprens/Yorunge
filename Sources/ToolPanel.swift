import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ToolLink:View {
    @EnvironmentObject private var s:Studio
    @Environment(\.openWindow) private var openWindow
    var body:some View {
        Button {openWindow(id:"local-tools")} label:{
            HStack(spacing:9) {
                Image(systemName:"square.grid.2x2.fill").foregroundStyle(Color.sea).frame(width:17)
                Text("Araçlar").font(.system(size:13,weight:.medium))
                Spacer()
                Text("\(s.localTools.items.count)").monospacedDigit().foregroundStyle(Color.sea)
                    .font(.system(size:11,weight:.semibold)).padding(.horizontal,6).frame(height:18)
                    .surface(.sea.opacity(0.1),6)
                Image(systemName:"arrow.up.right").font(.system(size:10))
            }.padding(.horizontal,10).frame(height:34).surface(.sea.opacity(0.055),9,edge:.sea.opacity(0.14))
        }.buttonStyle(Action()).help("Yerel araçları aç  ⇧⌘U")
    }
}

private extension LocalTool {
    var group:String {factory != nil ? "Mutfaktan":category ?? "Temel ve özel"}
    var symbol:String {
        if factory != nil {return "hammer.fill"}
        if calculator {return "plus.forwardslash.minus"}
        switch path {
        case "MetinOlcer.html":return "text.word.spacing"
        case "oyun-drop.html","oyun-hedef.html","oyun-essence.html":return "dice"
        case "oyun-zelstar.html","oyun-vending.html","oyun-uretim.html":return "storefront"
        case "oyun-creta-idle.html","oyun-creta-koleksiyon.html":return "fish"
        case "oyun-stok.html":return "shippingbox"
        case "oyun-boss.html":return "alarm"
        case "oyun-parti.html":return "person.3"
        case "oyun-farm.html","oyun-xp.html":return "chart.line.uptrend.xyaxis"
        case "std-renk.html","std-kontrast.html":return "paintpalette"
        case "std-bellek.html","std-baglam.html","std-kv.html":return "memorychip"
        case "std-hiz.html","std-karsilastir.html":return "gauge.with.dots.needle.67percent"
        case "std-ses.html":return "waveform"
        case "std-aktarma.html":return "arrow.left.arrow.right"
        case "std-oran.html","std-kirp.html":return "crop"
        case "gun-kdv.html","gun-indirim.html","gun-yuzde.html","gun-degisim.html":return "percent"
        case "gun-sure.html":return "clock"
        case "gun-yas.html","gun-tarih-ekle.html","gun-tarih-farki.html":return "calendar"
        case "gun-yakit.html":return "fuelpump"
        case "gun-tarif.html":return "fork.knife"
        case "gun-sicaklik.html":return "thermometer.medium"
        case "yaz-json.html":return "curlybraces"
        case "yaz-csv-json.html","yaz-json-csv.html":return "tablecells"
        case "yaz-harf.html","yaz-siklik.html","yaz-slug.html","yaz-fark.html":return "textformat"
        default:break
        }
        switch category {
        case "Oyun":return "gamecontroller"
        case "Günlük":return "ruler"
        case "Yazılım ve metin":return "chevron.left.forwardslash.chevron.right"
        case "Stüdyo ve yapay zekâ":return "film"
        default:return "app.dashed"
        }
    }
    var color:Color {
        if factory != nil {return .lilac}
        switch category {
        case "Oyun":return .lilac
        case "Günlük":return .peach
        case "Yazılım ve metin":return Color(rgb:0x8ccaff)
        default:return .sea
        }
    }
    var summary:String {purpose.components(separatedBy:" Girdi").first ?? purpose}
}

private struct ToolStar:View {
    @EnvironmentObject private var s:Studio
    let tool:LocalTool
    var body:some View {
        let on=s.localTools.favorites.contains(tool.id)
        let label=on ? "Favorilerden çıkar":"Favorilere ekle"
        Button {s.localTools.toggleFavorite(tool.id)} label:{
            Image(systemName:on ? "star.fill":"star").frame(width:29,height:29)
                .foregroundStyle(on ? Color.peach:Color.faint)
        }.buttonStyle(Action()).accessibilityLabel(label).help(label)
    }
}

struct ToolPanel:View {
    @EnvironmentObject private var s:Studio
    @Environment(\.openWindow) private var openWindow
    @State private var page=ToolRequest(.catalog(""))
    @State private var query=""
    @State private var group="Tüm araçlar"
    private var selected:UUID? {
        switch page.destination {
        case .run(let tool,_,_):return tool.id
        case .edit(let tool,_,_):return tool?.id
        default:return nil
        }
    }
    private var groups:[String] {
        var seen=Set<String>()
        return s.localTools.items.map(\.group).filter{seen.insert($0).inserted}
    }
    private func matches(_ item:LocalTool,group:String)->Bool {
        group=="Tüm araçlar" || item.group==group || (group=="Favoriler" && s.localTools.favorites.contains(item.id))
    }
    private var filtered:[LocalTool] {
        let keys=ChatProject.nameKey(query).split(whereSeparator:\.isWhitespace)
        return s.localTools.items.filter {tool in
            guard matches(tool,group:group) else {return false}
            if keys.isEmpty {return true}
            let text=ChatProject.nameKey(([tool.name,tool.summary,tool.group]+tool.aliases).joined(separator:" "))
            return keys.allSatisfy{text.contains($0)}
        }
    }
    private func show(_ destination:ToolRequest.Destination) {page=ToolRequest(destination)}
    private func edit(_ item:LocalTool) {show(.edit(item,item.root,item.path))}
    private func add() {show(.edit(nil,nil,""))}
    private func open(_ tool:LocalTool) {show(.run(tool,"",nil))}
    private func browse(_ label:String) {group=label;query="";show(.catalog(""))}
    @ViewBuilder private func actions(_ tool:LocalTool)->some View {
        Button(s.localTools.favorites.contains(tool.id) ? "Favorilerden çıkar":"Favorilere ekle") {s.localTools.toggleFavorite(tool.id)}
        if tool.bundled {
            Button("Aracı gizle") {
                s.localTools.remove(tool.id)
                if selected==tool.id {show(.catalog(""))}
            }.disabled(s.active)
        } else if tool.factory != nil {
            Button("Aracı ve testleri göster"){open(tool)}
        } else {Button("Düzenle"){edit(tool)}}
    }
    private func link(_ tool:LocalTool)->some View {
        let active=selected==tool.id
        return Button {open(tool)} label:{
            HStack(spacing:9) {
                Image(systemName:tool.symbol).foregroundStyle(tool.color).frame(width:19)
                Text(verbatim:tool.name).font(.system(size:12,weight:.medium)).lineLimit(2)
                Spacer(minLength:0)
                if s.localTools.favorites.contains(tool.id) {Image(systemName:"star.fill").font(.caption2).foregroundStyle(Color.peach)}
            }.padding(8).frame(maxWidth:.infinity,alignment:.leading)
                .surface(active ? Color.sea.opacity(0.1):.clear,9,edge:active ? Color.sea.opacity(0.15):.clear)
        }.buttonStyle(Action()).help(tool.summary).contextMenu {actions(tool)}
    }
    private func category(_ label:String,symbol:String,color:Color)->some View {
        let count=s.localTools.items.filter{matches($0,group:label)}.count
        return Button {browse(label)} label:{
            HStack(spacing:8) {
                Image(systemName:symbol).foregroundStyle(color).frame(width:18)
                Text(label).font(.system(size:12,weight:.medium)).lineLimit(1)
                Spacer(minLength:0)
                Text("\(count)").font(.system(size:11)).monospacedDigit().foregroundStyle(Color.faint)
            }.padding(.horizontal,9).frame(height:30).surface(group==label ? color.opacity(0.1):.clear,8)
        }.buttonStyle(Action())
    }
    private var rail:some View {
        VStack(alignment:.leading,spacing:12) {
            Button {browse("Tüm araçlar")} label:{
                HStack(spacing:9) {
                    Image(systemName:"square.grid.2x2.fill").font(.system(size:19)).foregroundStyle(Color.sea)
                    Text("Araçlar").font(.system(size:21,weight:.semibold,design:.rounded))
                    Spacer()
                    Image(systemName:"house").foregroundStyle(Color.faint)
                }.padding(.horizontal,7).frame(height:36)
            }.buttonStyle(Action()).help("Tüm araçlar")
            HStack(spacing:7) {
                Image(systemName:"magnifyingglass")
                TextField("Araç ara",text:$query).textFieldStyle(.plain)
                    .onSubmit {if let first=filtered.first {open(first)}}
                if !query.isEmpty {
                    Button {query=""} label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain)
                }
            }.padding(.horizontal,10).frame(height:34).foregroundStyle(Color.faint).surface(.field,9,edge:.rule)
            VStack(spacing:2) {
                category("Tüm araçlar",symbol:"square.grid.2x2",color:.sea)
                category("Favoriler",symbol:"star",color:.peach)
                ForEach(groups,id:\.self) {name in
                    if let first=s.localTools.items.first(where:{$0.group==name}) {
                        category(name,symbol:first.bundled || first.factory != nil ? first.symbol:"square.stack",color:first.color)
                    }
                }
            }
            Divider()
            ScrollViewReader {reader in
                ScrollView {
                    LazyVStack(spacing:3) {
                        ForEach(filtered) {tool in link(tool).id(tool.id)}
                        if filtered.isEmpty {Text("Araç bulunamadı.").foregroundStyle(Color.faint).padding(.top,12)}
                    }
                }.id(group+query).onChange(of:selected,initial:true) {_,id in
                    if let id {reader.scrollTo(id,anchor:.center)}
                }
            }
            if !s.localTools.hidden.isEmpty {
                Button("Gizlenenleri geri getir (\(s.localTools.hidden.count))"){s.localTools.restorePack()}
                    .buttonStyle(.plain).foregroundStyle(Color.faint).disabled(s.active)
            }
            Button {openWindow(id:"tool-kitchen")} label:{
                Label("Araç Mutfağı",systemImage:"hammer.fill").frame(maxWidth:.infinity).frame(height:32)
                    .foregroundStyle(Color.lilac).surface(.lilac.opacity(0.08),9)
            }.buttonStyle(Action())
            Button {add()} label:{
                Label("Araç ekle",systemImage:"plus").frame(maxWidth:.infinity).frame(height:38)
                    .foregroundStyle(Color.ink).fontWeight(.semibold)
            }.buttonStyle(Action(filled:true)).disabled(s.active).help("Bu Mac’teki bir HTML uygulamasını kaydet")
        }.padding(14).padding(.top,26).frame(width:230).background(Color.rail)
    }
    private func card(_ tool:LocalTool)->some View {
        Button {open(tool)} label:{
            VStack(alignment:.leading,spacing:8) {
                HStack(spacing:7) {
                    Image(systemName:tool.symbol).font(.system(size:15,weight:.medium)).foregroundStyle(tool.color)
                        .frame(width:32,height:32).surface(tool.color.opacity(0.11),9)
                    Text(verbatim:tool.name).font(.system(size:13,weight:.semibold)).lineLimit(2)
                    Spacer(minLength:22)
                }
                Text(verbatim:tool.summary.isEmpty ? "Bu Mac’teki HTML uygulamanı aç.":tool.summary)
                    .font(.system(size:12)).foregroundStyle(Color.faint).lineSpacing(2).lineLimit(3)
                    .frame(maxWidth:.infinity,alignment:.leading)
            }.padding(13).frame(maxWidth:.infinity,minHeight:118,alignment:.topLeading)
                .surface(.rail,13,edge:.rule)
        }.buttonStyle(Action()).overlay(alignment:.topTrailing){ToolStar(tool:tool).padding(6)}
            .help(tool.summary).contextMenu {actions(tool)}
    }
    private func home(_ notice:String)->some View {
        let tools=filtered
        let sections=groups.compactMap {name -> (String,[LocalTool])? in
            let items=tools.filter{$0.group==name}
            return items.isEmpty ? nil:(name,items)
        }
        return ScrollView {
            LazyVStack(alignment:.leading,spacing:15) {
                if !notice.isEmpty {Label(notice,systemImage:"info.circle").foregroundStyle(Color.peach)}
                HStack(spacing:10) {
                    Text(group).font(.system(size:26,weight:.bold,design:.rounded))
                    Text("\(tools.count)").monospacedDigit().foregroundStyle(Color.faint)
                    Spacer()
                    Label("Çevrimdışı",systemImage:"lock.fill").font(.system(size:11,weight:.medium))
                        .foregroundStyle(Color.sea).padding(.horizontal,10).frame(height:26).surface(.sea.opacity(0.08),8)
                }
                if tools.isEmpty {
                    Text(group=="Favoriler" && query.isEmpty ? "Sık kullandığın araçları yıldızla. Burada bir arada bulursun.":"Eşleşen araç yok. Başka bir ad veya kategori dene.")
                        .foregroundStyle(Color.faint)
                } else if query.isEmpty && group=="Tüm araçlar" {
                    Text("Sohbette neye ihtiyacın olduğunu anlat. Sayısal araçları şu örneklerdeki gibi modelsiz de açabilirsin.")
                        .foregroundStyle(Color.faint).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:195),spacing:10)],spacing:10) {
                        ForEach(["Drop 0,05 2000","Model belleği 35 4,5","KDV 1500 20"],id:\.self) {phrase in
                            if let example=ToolRequest.match(phrase,tools:s.localTools),case .run(let target,_,_)=example.destination,target.bundled {
                                Button {page=example} label:{
                                    HStack {
                                        Image(systemName:"bolt.fill")
                                        Text(phrase).fontWeight(.medium)
                                        Spacer()
                                        Image(systemName:"arrow.up.right")
                                    }.foregroundStyle(target.color).padding(.horizontal,11).frame(height:37)
                                        .surface(target.color.opacity(0.08),10,edge:target.color.opacity(0.18))
                                }.buttonStyle(Action()).help("Model kullanmadan dene")
                            }
                        }
                    }
                }
                ForEach(sections,id:\.0) {section in
                    if group != section.0 {Text(section.0.uppercased(with:Locale(identifier:"tr_TR"))).smallTitle().padding(.top,7)}
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:204),spacing:10)],spacing:10) {
                        ForEach(section.1) {tool in card(tool)}
                        if section.0=="Temel ve özel" && query.isEmpty && group != "Favoriler" {
                            Button {add()} label:{
                                VStack(alignment:.leading,spacing:10) {
                                    Label("Kendi aracını ekle",systemImage:"plus.circle").fontWeight(.semibold).foregroundStyle(Color.sea)
                                    Text("HTML dosyanı seç ve ajanın ne zaman açacağını yaz.")
                                        .foregroundStyle(Color.faint).font(.system(size:12)).lineSpacing(2)
                                }.padding(14).frame(maxWidth:.infinity,minHeight:118,alignment:.leading)
                                    .overlay(RoundedRectangle(cornerRadius:13).strokeBorder(Color.sea.opacity(0.28),style:StrokeStyle(lineWidth:1,dash:[5,4])))
                            }.buttonStyle(Action()).disabled(s.active)
                        }
                    }
                }
            }.padding(24)
        }.id(query)
    }

    @ViewBuilder private var detail:some View {
        switch page.destination {
        case .catalog(let warning):home(warning)
        case .run(let tool,let input,let calculation):
            if tool.factory != nil {
                if let current=s.localTools.items.first(where:{$0.id==tool.id}),let recipe=current.factory {
                    FactoryToolView(tool:current,recipe:recipe,input:input) {
                        if s.kitchen.remove(current) {s.toolRequest=nil;browse("Tüm araçlar")}
                    }.environmentObject(s.kitchen)
                } else {home("Bu araç artık kayıtlı değil.")}
            } else {
                ToolRunner(tool:tool,input:input,calculation:calculation,project:s.calculatorProject,
                           edit:{edit(tool)},reload:{show(page.destination)})
            }
        case .edit(let item,let root,let path):
            ToolEditor(item:item,root:root,path:path,finish:{ tool in
                query=""
                if let tool {open(tool)} else {show(.catalog(""))}
            })
        }
    }
    var body:some View {
        HStack(spacing:0) {
            rail
            Rectangle().fill(Color.rule).frame(width:1)
            detail.id(page.id).frame(maxWidth:.infinity,maxHeight:.infinity).padding(.top,22)
        }.foregroundStyle(Color.bright).font(.system(size:13))
            .frame(minWidth:744,minHeight:580).background(Color.ink)
            .onChange(of:s.toolRequest?.id,initial:true) {_,_ in
                if let next=s.toolRequest {group="Tüm araçlar";query="";page=next}
            }
            .onDisappear {s.toolRequest=nil;show(.catalog(""))}
    }
}

private struct ToolRunner:View {
    let tool:LocalTool
    let input:String
    let calculation:LocalCalculation?
    let project:URL?
    let edit:()->Void
    let reload:()->Void
    @State private var loading=true
    @State private var page:ToolPage?
    @State private var warning=""
    @State private var native=false

    private var keys:String? {
        guard tool.calculator,let calculation,calculation.rawResult != nil else {return nil}
        let formula=calculation.expression
        if formula.range(of:#"^[0-9]+(?:\.[0-9]+)?[+*/-][0-9]+(?:\.[0-9]+)?$"#,options:.regularExpression) != nil {
            return formula+"="
        }
        return calculation.rawResult
    }
    private var header:some View {
        HStack(spacing:12) {
            Image(systemName:tool.symbol).foregroundStyle(tool.color).font(.title2)
                .frame(width:40,height:40).surface(tool.color.opacity(0.09),12)
            VStack(alignment:.leading,spacing:4) {
                Text(verbatim:tool.name).font(.system(size:17,weight:.semibold,design:.rounded)).lineLimit(1)
                Label(tool.category.map{$0+" · Çevrimdışı"} ?? page?.path ?? (loading ? "Yükleniyor…":"Bu Mac’te"),systemImage:"lock.fill")
                    .foregroundStyle(Color.faint).font(.system(size:11)).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if tool.calculator,page != nil {
                Button(native ? "Uygulamam":"Yerleşik") {native.toggle()}.buttonStyle(.plain).foregroundStyle(Color.sea)
            }
            Button(action:reload){Image(systemName:"arrow.clockwise").frame(width:30,height:30)}
                .buttonStyle(Action()).help("Yenile")
            ToolStar(tool:tool)
            if !tool.bundled {
                Button(action:edit){Image(systemName:"slider.horizontal.3").frame(width:30,height:30)}
                    .buttonStyle(Action()).help("Araç ayarları")
            }
        }.padding(.horizontal,20).padding(.vertical,14)
    }
    var body:some View {
        VStack(spacing:0) {
            header
            Divider()
            if !warning.isEmpty {
                Label(warning,systemImage:"info.circle").foregroundStyle(Color.peach).padding(12)
            }
            if tool.calculator,!input.isEmpty,calculation==nil {
                Text("İşlemi okuyamadım. Tuşlarla yeniden girebilirsin.").foregroundStyle(Color.peach).padding(10)
            }
            if loading {Spacer();ProgressView();Spacer()}
            else if let page,!native {
                if !input.isEmpty {
                    HStack(spacing:8) {
                        Image(systemName:"bolt.fill").foregroundStyle(Color.sea)
                        Text(verbatim:input).foregroundStyle(Color.faint).lineLimit(2).textSelection(.enabled)
                        if let calc=calculation {
                            Text(verbatim:calc.result.map{"= "+$0} ?? (calc.error ?? "")).fontWeight(.semibold).textSelection(.enabled)
                        }
                        Spacer()
                        Button {clip(calculation?.result ?? input)} label:{Image(systemName:"doc.on.doc").frame(width:28,height:28)}
                            .buttonStyle(Action()).help("Kopyala")
                    }.padding(.horizontal,18).padding(.vertical,6).background(Color.rail)
                }
                PreviewWeb(root:page.root,path:page.path,html:page.data,standalone:tool.bundled,toolInput:input,calculatorKeys:keys) {message in
                    if let message {warning=message;self.page=nil}
                }
            } else if tool.calculator {
                ToolCalculator(calculation:calculation).frame(maxWidth:500,maxHeight:610)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                Spacer()
                Image(systemName:"doc.badge.ellipsis").font(.largeTitle).foregroundStyle(Color.peach)
                Text("Uygulama dosyasını kontrol et").font(.headline).padding(.vertical)
                if !tool.bundled {Button("Dosyayı değiştir",action:edit).foregroundStyle(Color.sea)}
                Spacer()
            }
        }.task {
            let read=Task.detached(priority:.userInitiated) {try ToolPage.load(tool,calculatorProject:project)}
            do {
                let loaded=try await read.value
                guard !Task.isCancelled else {return}
                page=loaded
            } catch {
                guard !Task.isCancelled else {return}
                warning=tool.bundled ? "Paket dosyası okunamadı. Yörünge’yi yeniden açmayı dene." : tool.calculator ? "HTML uygulamasına ulaşılamadı. Yerleşik hesap makinesi açıldı.":"HTML dosyası yüklenemedi. Ayarlardan dosyayı tekrar seç."
            }
            loading=false
        }
    }
}

private struct ToolEditor:View {
    @EnvironmentObject private var s:Studio
    let item:LocalTool?
    let finish:(LocalTool?)->Void
    @State private var root:URL?
    @State private var path:String
    @State private var name:String
    @State private var aliases:String
    @State private var purpose:String
    @State private var issue=""
    @State private var confirming=false

    init(item:LocalTool?,root:URL?,path:String,finish:@escaping (LocalTool?)->Void) {
        self.item=item
        self.finish=finish
        _root=State(initialValue:root)
        _path=State(initialValue:path)
        _name=State(initialValue:item?.name ?? Self.suggest(root,path))
        _aliases=State(initialValue:item?.aliases.joined(separator:", ") ?? "")
        _purpose=State(initialValue:item?.purpose ?? "")
    }
    private static func suggest(_ root:URL?,_ path:String)->String {
        let base=(path as NSString).lastPathComponent as NSString
        let stem=base.deletingPathExtension
        return stem.lowercased()=="index" ? (root?.lastPathComponent ?? ""):stem.replacingOccurrences(of:"_",with:" ")
    }
    private func choose() {
        let panel=NSOpenPanel()
        panel.allowedContentTypes=[.html]
        panel.canChooseDirectories=false
        panel.allowsMultipleSelection=false
        panel.resolvesAliases=false
        panel.directoryURL=root ?? s.thread.root
        panel.prompt="Aracı seç"
        guard panel.runModal() == .OK,let file=panel.url else {return}
        root=file.deletingLastPathComponent()
        path=file.lastPathComponent
        if name.isEmpty {name=Self.suggest(root,path)}
        issue=""
    }
    private func save() {
        guard !s.active,let root else {return}
        do {
            let saved=try s.localTools.save(id:item?.id,name:name,aliases:aliases.components(separatedBy:","),
                                            root:root,path:path,purpose:purpose)
            finish(saved)
        } catch {issue=error.localizedDescription}
    }
    private func field(_ title:String,_ hint:String,_ text:Binding<String>)->some View {
        VStack(alignment:.leading,spacing:7) {
            Text(title).fontWeight(.medium)
            TextField(hint,text:text).textFieldStyle(.plain).padding(.horizontal,12)
                .frame(height:37).surface(.field,10,edge:.rule)
        }
    }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:17) {
                Text(item==nil ? "Araç ekle":"Araç ayarları").font(.system(size:23,weight:.semibold,design:.rounded))
                Text("HTML uygulaması bu Mac’te, ağ erişimi kapalı olarak çalışır. Dosya yerinde kalır. Değişiklikleri açtığında görürsün.")
                    .foregroundStyle(Color.faint).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
                Button {choose()} label:{
                    HStack {
                        Image(systemName:"doc.badge.plus")
                        Text(path.isEmpty ? "HTML dosyası seç":path).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Image(systemName:"folder")
                    }.foregroundStyle(Color.sea).padding(12).surface(.sea.opacity(0.07),10,edge:.sea.opacity(0.18))
                }.buttonStyle(Action()).help(root?.appendingPathComponent(path).path ?? "Dosya seç")
                field("Araç adı","Örn. KDV Hesaplayıcı",$name)
                field("Ajan ne zaman kullansın?","KDV ekler veya çıkarır. Tutar ve oranı boşlukla ayır.",$purpose)
                field("Diğer adlar · isteğe bağlı","Virgülle ayır",$aliases)
                Text("Model araç adını ve açıklamasını görür. Uygulaman, seçilen girdiyi window.yorungeInput ile okuyabilir. Özel bilgileri açıklamaya yazma.")
                    .lineSpacing(3).foregroundStyle(Color.faint).fixedSize(horizontal:false,vertical:true)
                if !issue.isEmpty {Text(issue).foregroundStyle(Color.peach).fixedSize(horizontal:false,vertical:true)}
                if s.active {Text("Görev bitince araçları değiştirebilirsin.").foregroundStyle(Color.peach)}
                HStack {
                    if let item,item.root != nil {
                        Button(item.calculator ? "Sıfırla":"Kaldır"){confirming=true}
                            .buttonStyle(.plain).foregroundStyle(Color.peach).disabled(s.active)
                    }
                    Spacer()
                    Button("Vazgeç"){finish(nil)}.buttonStyle(.plain).padding(.trailing,8)
                    Button {save()} label:{
                        Text("Kaydet ve aç").fontWeight(.semibold).foregroundStyle(Color.ink)
                            .padding(.horizontal,15).frame(height:35)
                    }.buttonStyle(Action(filled:true)).disabled(s.active || root==nil || name.isEmpty)
                        .opacity(s.active || root==nil || name.isEmpty ? 0.5:1)
                }.padding(.top,5)
            }.frame(maxWidth:530,alignment:.leading).padding(28).frame(maxWidth:.infinity)
        }.alert("Araç kaydı kaldırılsın mı?",isPresented:$confirming) {
            Button("Vazgeç",role:.cancel){}
            Button("Kaldır",role:.destructive) {
                guard !s.active,let item else {return}
                s.localTools.remove(item.id)
                finish(nil)
            }
        } message:{Text("HTML dosyası bilgisayarında kalır.")}
    }
}
