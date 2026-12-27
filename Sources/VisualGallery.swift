import SwiftUI

struct VisualMenu:View {
    @EnvironmentObject var s:Studio
    @State private var isOpen=false
    private var label:String {
        switch s.visualRequest {
        case .kind(.timeline):return "Zaman"
        case .kind(.flow):return "Akış"
        case .kind(let value):return value.title
        case .automatic:return "Grafik"
        case .choose:return "Görselleştir"
        case .text:return "Metin"
        }
    }
    private var icon:String {
        switch s.visualRequest {
        case .kind(let value):return value.icon
        case .text:return "text.alignleft"
        default:return "chart.xyaxis.line"
        }
    }
    private func option(_ title:String,_ icon:String,_ value:VisualRequest)->some View {
        let selected = s.visualRequest==value
        return Button {
            isOpen=false
            s.visualRequest=value
            DispatchQueue.main.async {s.composerFocus=UUID()}
        } label:{
            HStack(spacing:9) {
                Image(systemName:icon).frame(width:18)
                Text(title)
                Spacer(minLength:4)
                if selected {Image(systemName:"checkmark").font(.system(size:12,weight:.bold))}
            }.padding(.horizontal,10).frame(height:31)
                .foregroundStyle(selected ? Color.sea:Color.bright)
                .surface(selected ? .sea.opacity(0.09):.clear,8)
        }.buttonStyle(Action()).accessibilityAddTraits(selected ? .isSelected:[])
    }
    var body:some View {
        Button {isOpen.toggle()} label:{
            HStack(spacing:5) {
                Image(systemName:icon)
                ViewThatFits(in:.horizontal) {
                    Text(label).fixedSize()
                    Color.clear.frame(width:0)
                }
                Image(systemName:"chevron.down").font(.system(size:9))
            }.font(.system(size:12,weight:.medium)).foregroundStyle(Color.sea)
                .padding(.horizontal,8).frame(height:28)
                .surface(.sea.opacity(s.visualRequest == .automatic ? 0.06:0.15),8)
        }.buttonStyle(Action())
            .help("Sonraki yanıt için grafik veya şema seç. Normalde isteğine göre belirlenir.")
            .accessibilityLabel("Görselleştir").accessibilityValue(label)
            .popover(isPresented:$isOpen,arrowEdge:.bottom) {
                VStack(alignment:.leading,spacing:3) {
                    Text("SONRAKİ YANIT").smallTitle().padding(.horizontal,10).padding(.vertical,7)
                    option("İsteğe göre","sparkles",.automatic)
                    option("Türü model seçsin","chart.xyaxis.line",.choose)
                    Divider().padding(.vertical,3)
                    ForEach(VisualKind.allCases,id:\.self){value in option(value.title,value.icon,.kind(value))}
                    option("Yalnızca metin","text.alignleft",.text)
                    Divider().padding(.vertical,3)
                    Button {
                        isOpen=false
                        DispatchQueue.main.async {s.showVisuals=true}
                    } label:{
                        HStack(spacing:9) {
                            Image(systemName:"rectangle.stack").frame(width:18)
                            Text("Örnekleri incele")
                            Spacer()
                            Image(systemName:"chevron.right").font(.system(size:10))
                        }.padding(.horizontal,10).frame(height:31).foregroundStyle(Color.sea)
                    }.buttonStyle(Action())
                }.font(.system(size:13,weight:.medium)).padding(9).frame(width:221)
                    .background(Color.rail).preferredColorScheme(.dark)
            }
    }
}

private extension VisualKind {
    var example:(prompt:String,json:String) {
        switch self {
        case .line:
            return ("Son altı ayda Atlas ekibi 12, 21, 17, 32, 29, 42 görev, Mira ekibi 8, 14, 20, 18, 25, 33 görev bitirdi. Ocak–Haziran değerlerini çizgi grafiğinde karşılaştır.",
                    #"{"type":"line","title":"Aylık tamamlanan görevler","unit":"görev","labels":["Ocak","Şubat","Mart","Nisan","Mayıs","Haziran"],"series":[{"name":"Atlas","values":[12,21,17,32,29,42]},{"name":"Mira","values":[8,14,20,18,25,33]}]}"#)
        case .bar:
            return ("Günlük siparişleri sütun grafiğiyle göster. Pazartesiden pazara sırasıyla 48, 64, 42, 81, 74, 116, 92.",
                    #"{"type":"bar","title":"Haftanın siparişleri","unit":"adet","labels":["Pzt","Sal","Çar","Per","Cum","Cmt","Paz"],"series":[{"name":"Sipariş","values":[48,64,42,81,74,116,92]}]}"#)
        case .donut:
            return ("12 saatlik projeyi halka grafiğinde göster. Tasarım 3, geliştirme 6, test 2, belge 1 saat.",
                    #"{"type":"donut","title":"Proje süresinin dağılımı","unit":"saat","labels":["Tasarım","Geliştirme","Test","Belge"],"series":[{"name":"Süre","values":[3,6,2,1]}]}"#)
        case .flow:
            return ("Bir kod değişikliğini akış şemasıyla göster. Öneriyi incele, onay verilirse uygula ve test et, reddedilirse iptal et. Sadece şemayı hazırla.",
                    #"{"type":"flow","title":"Kod değişikliği nasıl onaylanır?","nodes":["Öneri hazırla","Kullanıcı incelemesi","Uygula ve test et","İptal et"],"edges":[[0,1],[1,2],[1,3]],"edgeLabels":["","Onay","Ret"]}"#)
        case .timeline:
            return ("Zaman çizelgesi hazırla. 3 Mayıs fikir, 7 Mayıs prototip, 12 Mayıs ilk testler, 18 Mayıs yayın.",
                    #"{"type":"timeline","title":"Fikirden ilk sürüme","events":[{"date":"3 Mayıs","label":"Fikir","detail":"İlk sürümün kapsamını belirle."},{"date":"7 Mayıs","label":"Prototip","detail":"Temel ekranları ve gezinmeyi hazırla."},{"date":"12 Mayıs","label":"İlk testler","detail":"Örnek görevlerle sorunları belirle."},{"date":"18 Mayıs","label":"Yayın","detail":"İlk sürümü kullanıcılarla paylaş."}]}"#)
        case .table:
            return ("Bu işleri tabloda göster. Atlas tasarımı bitirdi, Mira geliştirmeye devam ediyor, Deniz test için bekliyor.",
                    #"{"type":"table","title":"Proje görevleri","columns":["İş","Sorumlu","Durum"],"rows":[["Tasarım","Atlas","Tamamlandı"],["Geliştirme","Mira","Devam ediyor"],["Test","Deniz","Bekliyor"]]}"#)
        }
    }
}

struct VisualGallery:View {
    @EnvironmentObject var s:Studio
    @Environment(\.dismiss) private var dismiss
    @State private var selection:VisualKind = .line
    @State private var copied=false
    private var hasDraft:Bool {!s.thread.draft.isEmpty}
    private var sidebar:some View {
        VStack(alignment:.leading,spacing:6) {
            Text("ÖRNEKLER").smallTitle().padding(.horizontal,10).padding(.vertical,13)
            ForEach([VisualKind.line,.bar,.donut,.flow,.timeline,.table],id:\.self){ kind in
                let current=selection==kind
                Button {selection=kind;copied=false} label:{
                    HStack(spacing:8) {
                        Image(systemName:kind.icon).frame(width:17)
                        Text(kind.title).font(.system(size:13.5,weight:.medium)).lineLimit(1).minimumScaleFactor(0.9).layoutPriority(1)
                        Spacer(minLength:0)
                    }.padding(.horizontal,11).frame(height:37)
                        .foregroundStyle(current ? Color.sea:Color.faint).surface(current ? .sea.opacity(0.09):.clear,10)
                }.buttonStyle(Action()).accessibilityAddTraits(current ? .isSelected:[])
            }
            Spacer()
            Orbit().equatable().frame(height:84).clipped().accessibilityHidden(true)
            Text("Örnek veriler bu Mac’te çizilir.").font(.system(size:12)).foregroundStyle(Color.faint)
                .lineSpacing(2).fixedSize(horizontal:false,vertical:true).padding(.horizontal,10).padding(.bottom,17)
        }.padding(.horizontal,13).frame(width:191).background(Color.rail)
    }
    var body:some View {
        HStack(spacing:0) {
            sidebar
            Rectangle().fill(Color.rule).frame(width:1)
            VStack(alignment:.leading,spacing:0) {
                HStack {
                    Text("Grafikler ve şemalar").font(.system(size:21,weight:.semibold,design:.rounded))
                    Spacer()
                    Button {dismiss()} label:{
                        Image(systemName:"xmark").font(.system(size:12,weight:.semibold))
                            .frame(width:30,height:30).foregroundStyle(Color.faint).surface(.white.opacity(0.045),10)
                    }.buttonStyle(Action()).keyboardShortcut(.cancelAction).accessibilityLabel("Kapat")
                }.padding(.horizontal,20).frame(height:63)
                ScrollView {
                    if let spec=VisualSpec.parse(selection.example.json) {
                        VisualCard(spec:spec).id(selection).padding(.horizontal,20).padding(.bottom,14)
                    }
                }.id(selection)
                Rectangle().fill(Color.rule).frame(height:1)
                HStack(spacing:20) {
                    VStack(alignment:.leading,spacing:5) {
                        Text("Örnek istek").font(.system(size:12.5,weight:.semibold))
                        Text(selection.example.prompt).font(.system(size:12)).foregroundStyle(Color.faint)
                            .lineSpacing(1).fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
                    }
                    Spacer(minLength:0)
                    Button {
                        if hasDraft {clip(selection.example.prompt);copied=true}
                        else {
                            s.thread.draft=selection.example.prompt
                            s.visualRequest = .kind(selection)
                            dismiss()
                            DispatchQueue.main.async {s.composerFocus=UUID()}
                        }
                    } label:{
                        Label(hasDraft ? (copied ? "Kopyalandı":"İsteği kopyala"):"Sohbette dene",
                              systemImage:hasDraft ? "doc.on.doc":"arrow.up.right")
                            .fixedSize().font(.system(size:12,weight:.semibold)).foregroundStyle(Color.ink)
                            .padding(.horizontal,12).frame(height:34)
                    }.buttonStyle(Action(filled:true)).help(hasDraft ? "Açık taslağın korunur.":"İsteği taslağa ekle. Gönderme kararı sende.")
                }.padding(.horizontal,21).padding(.vertical,15)
            }
        }.frame(width:840,height:610).foregroundStyle(Color.bright).background(Color.ink).preferredColorScheme(.dark)
    }
}
