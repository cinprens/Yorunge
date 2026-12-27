import SwiftUI

struct KitchenLink:View {
    @Environment(\.openWindow) private var openWindow
    @ObservedObject var kitchen:ToolKitchen
    var body:some View {
        Button {openWindow(id:"tool-kitchen")} label:{
            HStack(spacing:9) {
                Image(systemName:"hammer.fill").foregroundStyle(Color.lilac).frame(width:17)
                Text("Araç Mutfağı").font(.system(size:13,weight:.medium))
                Spacer()
                if kitchen.busy {ProgressView().controlSize(.mini)}
                else if kitchen.automatic {Text("Oto").font(.system(size:11,weight:.medium)).foregroundStyle(Color.lilac)}
                Image(systemName:"arrow.up.right").font(.system(size:10))
            }.padding(.horizontal,10).frame(height:34).surface(.lilac.opacity(0.06),9,edge:.lilac.opacity(0.14))
        }.buttonStyle(Action()).help(kitchen.busy ? kitchen.phase:"Araç Mutfağı  ⇧⌘M")
    }
}

struct KitchenPanel:View {
    @ObservedObject var kitchen:ToolKitchen
    @EnvironmentObject private var s:Studio
    @Environment(\.openWindow) private var openWindow
    private enum Page {case chat, discovery, agent}
    @State private var page=Page.chat
    private var feed:Bool {page == .discovery}
    @State private var clear=false
    @State private var permission:KitchenTarget?
    @State private var allowed:KitchenTarget?
    @FocusState private var focused:Bool
    private var entries:[KitchenEntry] {feed ? kitchen.feed:kitchen.chat}
    private var tools:[LocalTool] {s.localTools.items.filter{$0.factory != nil}.reversed()}
    private var canSend:Bool {
        !kitchen.busy && !s.active && !kitchen.draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
    }
    private func present(_ item:LocalTool) {
        s.toolRequest=ToolRequest(.run(item,"",nil))
        openWindow(id:"local-tools")
    }
    private func send() {
        guard canSend else {return}
        if let destination=kitchen.target,!destination.onMac,destination != allowed,
           ToolRequest.match(kitchen.draft,tools:s.localTools)==nil {
            permission=destination
        } else {kitchen.send(approved:allowed)}
    }
    private func tab(_ label:String,_ icon:String,_ destination:Page)->some View {
        Button {page=destination} label:{
            HStack(spacing:10) {
                Image(systemName:icon).frame(width:17)
                Text(label).fontWeight(.medium)
                Spacer()
                if destination == .discovery && !kitchen.feed.isEmpty {
                    Text("\(kitchen.feed.count)").font(.caption).foregroundStyle(Color.faint)
                }
            }.padding(.horizontal,10).frame(height:36)
                .foregroundStyle(page==destination ? Color.lilac:Color.bright)
                .surface(page==destination ? .lilac.opacity(0.11):.clear,10)
        }.buttonStyle(Action())
    }
    private var rail:some View {
        VStack(alignment:.leading,spacing:11) {
            HStack(spacing:10) {
                Image(systemName:"hammer.fill").foregroundStyle(Color.lilac).font(.system(size:20))
                Text("Araç Mutfağı").font(.system(size:20,weight:.semibold,design:.rounded))
            }.padding(.horizontal,8).padding(.vertical,13)
            VStack(spacing:3) {
                tab("Keşif sohbeti","bubble.left.and.bubble.right",.chat)
                tab("Otomatik keşif","sparkles",.discovery)
                tab("Araç Ajanı","point.3.connected.trianglepath.dotted",.agent)
            }
            Divider()
            HStack {
                Text("ÜRETİLENLER").smallTitle()
                Spacer()
                Text("\(tools.count)").foregroundStyle(Color.faint).monospacedDigit()
            }.padding(.horizontal,8).padding(.top,5)
            ScrollView {
                LazyVStack(spacing:4) {
                    if tools.isEmpty {
                        Text("Denetimi geçen ilk aracın burada görünecek.")
                            .foregroundStyle(Color.faint).lineSpacing(2).frame(maxWidth:.infinity,alignment:.leading)
                            .padding(.horizontal,8).padding(.top,6)
                    }
                    ForEach(tools) {item in
                        Button {present(item)} label:{
                            HStack(spacing:8) {
                                Image(systemName:"checkmark.seal").foregroundStyle(Color.sea)
                                Text(verbatim:item.name).lineLimit(2)
                                Spacer(minLength:0)
                                Image(systemName:"arrow.up.right").font(.caption2).foregroundStyle(Color.faint)
                            }.padding(9)
                        }.buttonStyle(Action()).help(item.purpose)
                    }
                }
            }
            VStack(alignment:.leading,spacing:8) {
                Toggle("Otomatik keşif",isOn:Binding(get:{kitchen.automatic},set:{kitchen.setAutomatic($0)}))
                    .toggleStyle(.switch).controlSize(.small).tint(.sea)
                    .disabled(s.active || s.showConsent)
                Text(kitchen.automatic ? "İhtiyaçları bulur, boşta araçları denetler.":"Yalnızca burada yazdığında çalışır.")
                    .font(.system(size:11)).foregroundStyle(Color.faint).fixedSize(horizontal:false,vertical:true)
            }.padding(12).frame(maxWidth:.infinity,alignment:.leading).surface(.field,11,edge:.rule)
            Button {openWindow(id:"local-tools")} label:{
                Label("Araç kütüphanesi",systemImage:"square.grid.2x2.fill")
                    .frame(maxWidth:.infinity).frame(height:36).foregroundStyle(Color.sea).surface(.sea.opacity(0.08),10)
            }.buttonStyle(Action())
        }.padding(15).padding(.top,19).frame(width:228).background(Color.rail)
    }
    private var header:some View {
        HStack(spacing:12) {
            VStack(alignment:.leading,spacing:4) {
                Text(feed ? "Otomatik keşif":"Keşif sohbeti").font(.system(size:18,weight:.semibold,design:.rounded))
                Label(feed ? "Ana sohbetten ayrı etkinlik kaydı":"Yalnızca bu mutfağın geçmişi",systemImage:"lock.fill")
                    .foregroundStyle(Color.faint).font(.system(size:11))
            }
            Spacer(minLength:4)
            if !feed {
                Menu {
                    ForEach(kitchen.targets) {target in
                        Button(target.label+" · "+target.host) {kitchen.preferred=target;allowed=nil}
                    }
                } label:{
                    Label(kitchen.target.map{$0.model.components(separatedBy:"/").last ?? $0.model} ?? "Yerel model seç",systemImage:"cpu")
                        .lineLimit(1).truncationMode(.middle)
                }.menuStyle(.borderlessButton).fixedSize(horizontal:false,vertical:true)
                    .frame(maxWidth:240).padding(.horizontal,11).frame(height:32)
                    .foregroundStyle(Color.sea).surface(.sea.opacity(0.075),9)
                    .disabled(kitchen.busy || kitchen.targets.isEmpty)
                    .help(kitchen.target?.server ?? "Bağlantılar’dan yerel bir model seç")
                Button {clear=true} label:{
                    Image(systemName:"trash").foregroundStyle(Color.faint).frame(width:29,height:29)
                }.buttonStyle(Action()).disabled(kitchen.busy || kitchen.chat.isEmpty).help("Mutfak sohbetini temizle")
            }
        }.padding(.horizontal,23).padding(.vertical,15)
    }
    private func idea(_ symbol:String,_ title:String,_ detail:String,_ example:String,_ color:Color)->some View {
        Button {kitchen.draft=example;focused=true} label:{
            HStack(spacing:12) {
                Image(systemName:symbol).font(.system(size:16,weight:.semibold)).foregroundStyle(color)
                    .frame(width:38,height:38).surface(color.opacity(0.1),11)
                VStack(alignment:.leading,spacing:4) {
                    Text(title).fontWeight(.semibold)
                    Text(detail).foregroundStyle(Color.faint).font(.system(size:12)).fixedSize(horizontal:false,vertical:true)
                }
                Spacer()
                Image(systemName:"arrow.down.right").foregroundStyle(color)
            }.padding(13).surface(.rail,13,edge:.rule)
        }.buttonStyle(Action())
    }
    private var welcome:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Birlikte ne üretelim?").font(.system(size:26,weight:.semibold,design:.rounded))
            Text("Sık yaptığın bir işi anlat. Uygun araç varsa onu kullanalım. Eksikse yerel model yazsın, Mac’in sınasın.")
                .foregroundStyle(Color.faint).lineSpacing(3).fixedSize(horizontal:false,vertical:true).padding(.bottom,7)
            idea("gamecontroller","Oyun ekonomisi","Üretim ve satış için araç fikirleri keşfet.",
                 "Oyun ekonomisinde farklı üretim rotalarını kıyaslamak için hangi araçları geliştirebiliriz?",.lilac)
            idea("cube","Kutu hacmi","Ölçüleri gir, litre karşılığını bul.",
                 "En, boy ve yüksekliği santimetre olarak alıp kutunun hacmini litre cinsinden bulan bir araç üret.",.sea)
            idea("text.alignleft","Satır numaraları","Metindeki her satıra sıra numarası ekle.",
                 "Bir metnin her satırının başına sıra numarası ve nokta ekleyen bir araç yaz. Boş satırları koru.",.peach)
        }.frame(maxWidth:520).padding(.vertical,15).frame(maxWidth:.infinity)
    }
    private var explanation:some View {
        VStack(alignment:.leading,spacing:10) {
            Label(kitchen.automatic ? "Keşif açık":"Keşif kapalı",systemImage:"sparkles")
                .font(.system(size:16,weight:.semibold)).foregroundStyle(Color.lilac)
            Text("Görev bitince uygun anahtar sözcükler aynı yerel modele gider. Kayıtlı araçlar boşta sınanır. Önceki örnekler ve yeni denetimler geçmeden güncelleme kaydedilmez.")
                .foregroundStyle(Color.faint).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
            if let server=kitchen.discoveryTarget {
                Label(server.label+" · "+server.host,systemImage:"cpu").foregroundStyle(Color.sea).lineLimit(2)
            } else {
                Text("Keşif için ana pencerede yerel bir ajan seç.").foregroundStyle(Color.peach)
            }
        }.padding(18).frame(maxWidth:.infinity,alignment:.leading).surface(.lilac.opacity(0.055),14,edge:.lilac.opacity(0.15))
    }
    private func message(_ entry:KitchenEntry)->some View {
        VStack(alignment:entry.user ? .trailing:.leading,spacing:9) {
            HStack(spacing:6) {
                if !entry.user {Image(systemName:entry.failed ? "exclamationmark.circle":"hammer.fill")}
                Text(entry.user ? "Sen":entry.operation ?? (entry.failed ? "Kaydedilmedi":entry.automatic ? "Arka planda üretildi":"Araç Mutfağı"))
                    .fontWeight(.medium)
                Text(entry.date,style:.time).foregroundStyle(Color.faint)
            }.font(.system(size:11)).foregroundStyle(entry.failed ? Color.peach:entry.user ? Color.sea:Color.lilac)
            Text(verbatim:entry.body).lineSpacing(3).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                .font(.system(size:14))
            if let id=entry.toolID {
                if let item=s.localTools.items.first(where:{$0.id==id}) {
                    Button {present(item)} label:{
                        HStack(spacing:10) {
                            Image(systemName:"checkmark.seal.fill").foregroundStyle(Color.sea)
                            Text(verbatim:item.name).fontWeight(.semibold)
                            Spacer()
                            if let recipe=item.factory {Text(recipe.testLabel).foregroundStyle(recipe.audit?.issue==nil ? Color.sea:Color.peach).font(.caption)}
                            Image(systemName:"arrow.up.right").foregroundStyle(Color.sea)
                        }.padding(13).surface(.sea.opacity(0.07),11,edge:.sea.opacity(0.16))
                    }.buttonStyle(Action())
                } else {Text("Araç kütüphanede bulunmuyor.").foregroundStyle(Color.faint).font(.caption)}
            }
        }.padding(14).surface(entry.user ? Color.sea.opacity(0.09):.rail,13,edge:.rule)
            .padding(entry.user ? .leading:.trailing,35)
            .frame(maxWidth:.infinity,alignment:entry.user ? .trailing:.leading)
    }
    private var stream:some View {
        ScrollViewReader {reader in
            ScrollView {
                LazyVStack(alignment:.leading,spacing:15) {
                    if feed {explanation}
                    if entries.isEmpty {
                        if feed {Text("Denetimler, yeni araçlar ve güncellemeler burada görünecek.").foregroundStyle(Color.faint).padding(6)}
                        else {welcome}
                    }
                    ForEach(entries) {entry in message(entry)}
                    Color.clear.frame(height:1).id("end")
                }.padding(.horizontal,25).padding(.vertical,16)
            }.onChange(of:entries.last?.id,initial:true) {_,_ in
                if !entries.isEmpty {reader.scrollTo("end",anchor:.bottom)}
            }
        }.id(feed)
    }
    private var footer:some View {
        VStack(alignment:.leading,spacing:10) {
            if !kitchen.warning.isEmpty {Text(kitchen.warning).foregroundStyle(Color.peach)}
            if kitchen.busy {
                HStack(spacing:9) {
                    ProgressView().controlSize(.small)
                    Text(verbatim:kitchen.phase).lineLimit(2)
                    Spacer()
                    Button("Durdur"){kitchen.stop()}.buttonStyle(.plain).foregroundStyle(Color.peach)
                }.foregroundStyle(Color.lilac)
            } else if !kitchen.status.isEmpty {
                Text(verbatim:kitchen.status).lineLimit(2).foregroundStyle(Color.faint)
            }
            if !feed {
                HStack(alignment:.bottom,spacing:10) {
                    TextField("Bir araç fikri sor veya neyi otomatikleştireceğini anlat…",text:$kitchen.draft,axis:.vertical)
                        .lineLimit(1...6).focused($focused).textFieldStyle(.plain).font(.system(size:14))
                        .onSubmit {send()}.padding(.vertical,10)
                    Button {send()} label:{
                        Image(systemName:"arrow.up").fontWeight(.bold).frame(width:35,height:35)
                            .foregroundStyle(Color.ink).background(Color.sea,in:Circle())
                    }.buttonStyle(.plain).disabled(!canSend).opacity(canSend ? 1:0.35).help("Mutfak’a gönder")
                }.padding(.horizontal,14).padding(.vertical,10).surface(.field,16,edge:.lilac.opacity(0.28))
                if let target=kitchen.target {
                    Label((target.onMac ? "Bu Mac":target.host)+" · Korumalı çalıştırma · İnternet kapalı",systemImage:"lock.fill")
                        .foregroundStyle(Color.faint).font(.system(size:11))
                } else {
                    Text("Model için Yörünge → Ayarlar → Bağlantılar’dan LM Studio veya Unsloth seç.")
                        .foregroundStyle(Color.peach).font(.system(size:12))
                }
            }
        }.padding(.horizontal,24).padding(.bottom,20)
    }
    var body:some View {
        HStack(spacing:0) {
            rail
            Rectangle().fill(Color.rule).frame(width:1)
            if page == .agent {KitchenAgentView(agent:s.toolAgent)}
            else {VStack(spacing:0) {header;Divider();stream;footer}.padding(.top,20)}
        }.frame(minWidth:770,minHeight:585).background(Color.ink).foregroundStyle(Color.bright)
            .font(.system(size:13))
            .alert("Mutfak sohbeti temizlensin mi?",isPresented:$clear) {
                Button("Vazgeç",role:.cancel){}
                Button("Temizle",role:.destructive){kitchen.clearChat()}
            } message:{Text("Üretilen araçlar ve otomatik keşif kayıtları korunur.")}
            .alert("Yerel ağdaki modele gönderilsin mi?",isPresented:Binding(get:{permission != nil},set:{if !$0 {permission=nil}}),presenting:permission) {target in
                Button("Vazgeç",role:.cancel){}
                Button("Bu pencere için izin ver"){
                    guard kitchen.target==target else {return}
                    allowed=target
                    kitchen.send(approved:target)
                }
            } message:{target in
                Text("Bu mutfaktaki son mesajlar ve aday araçların adlarıyla açıklamaları \(target.server) adresindeki \(target.model) modeline gider. Ana sohbetler ve proje dosyaları dahil edilmez.")
            }
            .onDisappear{allowed=nil}
    }
}

struct KitchenAgentView:View {
    @ObservedObject var agent:ToolAgent
    @EnvironmentObject private var s:Studio
    @Environment(\.openWindow) private var openWindow
    @State private var query=""
    @State private var work:Task<Void,Never>?
    @State private var preview:ToolRequest?
    private var prompt:String {query.trimmingCharacters(in:.whitespacesAndNewlines)}
    private var disabled:Bool {work != nil || s.active || s.kitchen.busy || prompt.isEmpty || prompt.utf8.count>1024}
    private var results:[LocalTool] {
        agent.candidates.compactMap {id in s.localTools.items.first{$0.id==id}}
    }
    private func check() {
        guard !disabled else {return}
        let text=prompt,tools=s.localTools
        preview=nil
        if let exact=ToolRequest.match(text,tools:tools),case .run=exact.destination {
            preview=exact
            agent.record(exact,reason:"Doğrudan eşleşme")
            return
        }
        work=Task {
            defer {work=nil}
            let ranking=await agent.rank(text,tools:tools)
            guard !Task.isCancelled,tools.items==s.localTools.items,text==prompt else {return}
            if let request=ToolAgent.direct(text,ranking:ranking,tools:tools) {
                preview=request
                agent.record(request,reason:"BGE-M3 ve komut kalıbı")
            }
        }
    }
    private func open(_ item:LocalTool) {
        if let preview,case .run(let selected,_,_)=preview.destination,selected==item {
            s.toolRequest=preview
        } else {s.toolRequest=ToolRequest(.run(item,"",nil))}
        openWindow(id:"local-tools")
    }
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack {
                VStack(alignment:.leading,spacing:4) {
                    Text("Araç Ajanı").font(.system(size:18,weight:.semibold,design:.rounded))
                    Label("Eşleştirme bu Mac’te yapılır",systemImage:"lock.fill").foregroundStyle(Color.faint).font(.system(size:11))
                }
                Spacer()
                Toggle("BGE-M3",isOn:Binding(get:{agent.enabled},set:{agent.setEnabled($0);preview=nil}))
                    .toggleStyle(.switch).controlSize(.small).tint(.sea)
                    .disabled(work != nil || s.active || s.kitchen.busy)
            }.padding(.horizontal,23).padding(.top,35).padding(.bottom,15)
            Divider()
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    Text("Hangi aracı seçer?").font(.system(size:24,weight:.semibold,design:.rounded))
                    Text(agent.enabled
                         ? "Önce ad ve komut kalıplarına bakar. Gerekirse LM Studio’daki BGE-M3 ile anlamı karşılaştırır. Bu denemede sohbet modeli çalışmaz."
                         : "Adları ve Türkçe komut kalıplarını dener. Farklı ifadelerle de araç bulmak için BGE-M3’ü aç.")
                        .lineSpacing(3).foregroundStyle(Color.faint).fixedSize(horizontal:false,vertical:true)
                    HStack(spacing:10) {
                        TextField("Örneğin, 24 fps ile 13 saniye kaç kare?",text:$query,axis:.vertical)
                            .lineLimit(1...3).textFieldStyle(.plain).onSubmit {check()}
                            .onChange(of:query) {_,_ in preview=nil}
                        if work != nil {ProgressView().controlSize(.small)}
                        Button("Dene") {check()}.buttonStyle(.plain).fontWeight(.semibold)
                            .padding(.horizontal,15).frame(height:31).foregroundStyle(Color.ink)
                            .background(Color.sea,in:Capsule()).disabled(disabled).opacity(disabled ? 0.55:1)
                    }.padding(12).surface(.field,13,edge:.lilac.opacity(0.3))
                    if prompt.utf8.count>1024 {Text("Deneme için en fazla 1 KiB yaz.").foregroundStyle(Color.peach)}
                    HStack {
                        Text("SON EŞLEŞME").smallTitle()
                        Spacer()
                        Text("\(s.localTools.items.count) araç").foregroundStyle(Color.faint)
                        if agent.enabled && agent.indexed>0 {
                            Text("·  \(agent.indexed) dizinlendi").foregroundStyle(Color.sea)
                        }
                    }.padding(.top,8)
                    Label(agent.status,systemImage:"point.3.connected.trianglepath.dotted")
                        .foregroundStyle(Color.lilac).fixedSize(horizontal:false,vertical:true)
                    ForEach(results) {tool in
                        Button {open(tool)} label:{
                            HStack(spacing:12) {
                                Image(systemName:tool.factory==nil ? "square.grid.2x2":"hammer.fill")
                                    .foregroundStyle(Color.sea).frame(width:35,height:35).surface(.sea.opacity(0.09),10)
                                VStack(alignment:.leading,spacing:4) {
                                    Text(verbatim:tool.name).fontWeight(.semibold)
                                    Text(verbatim:tool.purpose.components(separatedBy:" Girdi ").first ?? "")
                                        .font(.system(size:12)).foregroundStyle(Color.faint).lineLimit(2)
                                }
                                Spacer()
                                Image(systemName:"arrow.up.right").foregroundStyle(Color.sea)
                            }.padding(13).surface(.rail,12,edge:.rule)
                        }.buttonStyle(Action()).help("Araçlarda aç")
                    }
                    Text("Ana sohbette istek ve girdiler netse araç hemen açılır. Seçim belirsizse adaylar sohbet modeline sunulur.")
                        .font(.system(size:12)).foregroundStyle(Color.faint).fixedSize(horizontal:false,vertical:true)
                }.frame(maxWidth:590,alignment:.leading).padding(25).frame(maxWidth:.infinity)
            }
        }.onDisappear {work?.cancel();work=nil}
    }
}
