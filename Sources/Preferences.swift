import SwiftUI

private extension SettingsPage {
    var symbol:String {
        switch self {
        case .connections: return "point.3.connected.trianglepath.dotted"
        case .profile: return "person.crop.circle"
        case .shortcuts: return "keyboard"
        case .updates: return "arrow.triangle.2.circlepath"
        }
    }
}

struct Config:View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var s:Studio
    @State private var page:SettingsPage
    @State private var edit:PersonalProfile
    @State private var connection:ConnectionSelection
    @State private var discard = false

    init(s:Studio,page:SettingsPage) {
        self.s = s
        _page = State(initialValue:page)
        _edit = State(initialValue:s.profile)
        _connection = State(initialValue:ConnectionSelection(s))
    }
    private var editing:Bool {edit != s.profile}
    private func close() {
        guard !s.updates.blocking else {return}
        if editing {discard=true} else {dismiss()}
    }
    private var rail:some View {
        VStack(alignment:.leading,spacing:5) {
            HStack(spacing:8) {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:35,height:35)
                Text("Ayarlar").font(.system(size:20,weight:.semibold,design:.rounded))
            }.padding(.leading,5).padding(.top,20).padding(.bottom,24)
            ForEach(SettingsPage.allCases) { item in
                let selected = page == item
                Button {page=item} label:{
                    HStack(spacing:10) {
                        Image(systemName:item.symbol).font(.system(size:15)).frame(width:20)
                        Text(item.rawValue).font(.system(size:13.5,weight:selected ? .semibold:.medium))
                        Spacer(minLength:0)
                        if item == .updates && s.updates.pending {
                            Circle().fill(Color.sea).frame(width:7,height:7).help("Yeni EVREN CLI sürümü var")
                        }
                        if item == .profile && editing {
                            Circle().fill(Color.peach).frame(width:6,height:6).help("Kaydedilmemiş değişiklikler")
                        }
                    }.padding(.horizontal,11).frame(height:39)
                        .foregroundStyle(selected ? Color.sea:Color.faint)
                        .surface(selected ? .sea.opacity(0.09):.clear,11)
                }.buttonStyle(Action()).accessibilityAddTraits(selected ? .isSelected:[]).disabled(s.updates.blocking)
            }
            Spacer()
            Orbit().equatable().frame(height:94).clipped().accessibilityHidden(true)
                .mask(LinearGradient(colors:[.clear,.white,.white,.clear],startPoint:.leading,endPoint:.trailing))
            VStack(alignment:.leading,spacing:6) {
                Text("Yörünge " + (Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? ""))
                    .fontWeight(.medium)
                Text(s.updates.unverified ? "CLI uyum testi gerekli" : (s.version.isEmpty ? "EVREN CLI bulunamadı" : "EVREN CLI · " + s.version))
                    .lineLimit(1).minimumScaleFactor(0.86)
            }.font(.system(size:11.5)).foregroundStyle(Color.faint).padding(.leading,11).padding(.bottom,22)
        }.padding(.horizontal,13).frame(width:204).background(Color.rail)
    }
    var body:some View {
        HStack(spacing:0) {
            rail
            Rectangle().fill(Color.rule).frame(width:1)
            VStack(alignment:.leading,spacing:0) {
                HStack {
                    Text(page.rawValue).font(.system(size:24,weight:.semibold,design:.rounded)).tracking(-0.4)
                    Spacer()
                    Button {close()} label:{
                        Image(systemName:"xmark").font(.system(size:12,weight:.semibold))
                            .frame(width:30,height:30).foregroundStyle(Color.faint).surface(.white.opacity(0.045),10)
                    }.buttonStyle(Action()).keyboardShortcut(.cancelAction).accessibilityLabel("Ayarları kapat").disabled(s.updates.blocking)
                }.padding(.horizontal,24).frame(height:73)
                switch page {
                case .connections:
                    ConnectionsPanel(draft:$connection) {
                        if editing {page = .profile} else {dismiss()}
                    }
                case .profile:
                    ProfilePanel(edit:$edit)
                case .shortcuts:
                    ScrollView {ShortcutPanel().padding(.bottom,20)}
                case .updates:
                    UpdatePanel()
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        }.frame(width:828,height:590).background(Color.ink).foregroundStyle(Color.bright)
            .tint(Color.sea).preferredColorScheme(.dark)
            .interactiveDismissDisabled(editing || s.updates.blocking)
            .alert("Profil değişiklikleri silinsin mi?",isPresented:$discard) {
                Button("Düzenlemeye dön",role:.cancel){page = .profile}
                Button("Kaydetmeden kapat",role:.destructive){dismiss()}
            } message:{Text("Adın, notların veya hafıza ayarlarında kaydedilmemiş değişiklikler var.")}
    }
}

private struct ShortcutPanel:View {
    private func row(_ name:String,_ keys:[String])->some View {
        HStack(spacing:5) {
            Text(name).font(.system(size:13.5))
            Spacer()
            ForEach(keys,id:\.self) { k in
                Text(k).font(.system(size:13,weight:.medium,design:.rounded))
                    .frame(minWidth:25,minHeight:25).surface(.white.opacity(0.06),6,edge:.rule)
            }
        }.frame(height:31)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text("SOHBET").smallTitle()
            VStack(spacing:6) {
                row("Yeni sohbet",["⌘","N"])
                row("Yeni proje",["⇧","⌘","N"])
                row("Proje klasörü seç",["⌘","O"])
                row("Mesaj gönder",["↩"])
                row("Yeni satır",["⇧","↩"])
                row("Yanıtı durdur",["Esc"])
            }.padding(14).surface(.surface,14,edge:.rule)
            Text("GEZİNME").smallTitle().padding(.top,5)
            VStack(spacing:6) {
                row("Sohbetlerde ara",["⌘","F"])
                row("Anlam araması",["⇧","⌘","F"])
                row("Proje Beyni ve Kanıt Denetçisi",["⇧","⌘","B"])
                row("Zaman Makinesi",["⇧","⌘","T"])
                row("Araçlar",["⇧","⌘","U"])
                row("Araç Mutfağı",["⇧","⌘","M"])
                row("Beceri kütüphanesi",["⇧","⌘","K"])
                row("Kenar çubuğunu göster veya gizle",["⌃","⌘","S"])
                row("Bağlantıları yenile",["⌘","R"])
                row("Ajan performansı",["⇧","⌘","L"])
                row("Ayarları aç",["⌘",","])
            }.padding(14).surface(.surface,14,edge:.rule)
        }.padding(.horizontal,24)
    }
}

private struct ProfilePanel:View {
    @EnvironmentObject var s:Studio
    @Environment(\.dismiss) private var dismiss
    @Binding var edit:PersonalProfile
    @State private var clear=false
    @State private var disableHistory=false
    @State private var reset=false
    @State private var savedError=""
    private func apply() {
        edit.name = String(edit.name.trimmingCharacters(in:.whitespacesAndNewlines).prefix(40))
        edit.instructions = String(edit.instructions.trimmingCharacters(in:.whitespacesAndNewlines).prefix(1500))
        if !edit.rememberChats {edit.autoRecall=false}
        s.profile = edit
        s.flush()
        savedError = s.storageIssue
        if savedError.isEmpty {dismiss()}
    }
    private func setting(_ title:String,_ description:String,_ value:Binding<Bool>) -> some View {
        HStack(spacing:18) {
            VStack(alignment:.leading,spacing:5) {
                Text(title).font(.system(size:14,weight:.medium))
                Text(description).font(.system(size:12)).foregroundStyle(Color.dim)
                    .lineSpacing(2).fixedSize(horizontal:false,vertical:true)
            }
            Spacer()
            Toggle(title,isOn:value).labelsHidden().toggleStyle(.switch).tint(.sea)
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    VStack(alignment:.leading,spacing:9) {
                        Text("Sana nasıl hitap edeyim?").fontWeight(.medium)
                        HStack(spacing:12) {
                            Portrait(name:edit.name,size:38)
                            TextField("Adın veya takma adın", text:$edit.name)
                                .textFieldStyle(.plain).font(.system(size:15)).padding(11).surface(.ink,10,edge:.rule)
                                .onChange(of:edit.name){_,v in if v.count>40 {edit.name = String(v.prefix(40))}}
                        }
                        HStack {
                            Text("Kişisel notlar").fontWeight(.medium)
                            Spacer()
                            Text("\(edit.instructions.count) / 1500").font(.caption.monospacedDigit()).foregroundStyle(Color.dim)
                        }.padding(.top,5)
                        ZStack(alignment:.topLeading) {
                            if edit.instructions.isEmpty {
                                Text("Örneğin, Türkçe ve kısa yanıt ver. Kod örneklerini Swift ile yaz.")
                                    .foregroundStyle(Color.dim).padding(.horizontal,5).allowsHitTesting(false)
                            }
                            TextEditor(text:$edit.instructions).scrollContentBackground(.hidden)
                                .accessibilityLabel("Kişisel notlar").onChange(of:edit.instructions){_,v in
                                    if v.count>1500 {edit.instructions = String(v.prefix(1500))}
                                }
                        }.font(.system(size:14)).frame(height:52).padding(10).surface(.ink,10,edge:.rule)
                    }
                    VStack(alignment:.leading,spacing:10) {
                        setting("Qwen hafızası","Her mesajda adını ve aynı proje, model ve sunucudaki ilgili eski konuşmaları Qwen’e ekler. Arama bu Mac’te yapılır.",$edit.autoRecall)
                            .disabled(!edit.rememberChats)
                        Divider()
                        setting("Profilimi yerel modelle paylaş","Adını ve kişisel notlarını LM Studio ve Unsloth isteklerine ekler. Yerel ağdaki sunucu bu bilgileri görür.",$edit.shareWithModel)
                        Divider()
                        setting("Sohbetleri hatırla","Projeler, sohbetler, taslaklar ve görev notları bu Mac’te ek şifreleme olmadan saklanır. Kapatırsan Qwen hafızası, beceri öğrenme ve kullanma durur.",$edit.rememberChats)
                            .onChange(of:edit.rememberChats){_,enabled in if !enabled {edit.autoRecall=false}}
                    }.padding(15).surface(.surface,14,edge:.rule)
                    if !savedError.isEmpty || !s.storageIssue.isEmpty {
                        Text(s.storageIssue.isEmpty ? savedError:s.storageIssue).foregroundStyle(Color.peach).fixedSize(horizontal:false,vertical:true)
                    }
                }.padding(.horizontal,24).padding(.bottom,16)
            }
            Rectangle().fill(Color.rule).frame(height:1)
            HStack(spacing:10) {
                Menu {
                    Button("Profilimi sıfırla…"){reset=true}
                    Button(s.libraryBlocked ? "Okunamayan arşivi sıfırla…" : "Tüm sohbetleri sil…",role:.destructive){clear=true}
                } label:{Label("Verileri yönet",systemImage:"externaldrive")}.fixedSize().menuStyle(.borderlessButton)
                Spacer()
                Button {dismiss()} label:{Text("Vazgeç").padding(.horizontal,15).frame(height:35)}.buttonStyle(Action())
                Button {
                    if s.profile.rememberChats && !edit.rememberChats {disableHistory=true}
                    else {apply()}
                } label:{
                    Text("Kaydet").fontWeight(.semibold).foregroundStyle(Color.ink).padding(.horizontal,22).frame(height:35)
                }.buttonStyle(Action(filled:true)).keyboardShortcut(.defaultAction).disabled(s.libraryBlocked)
            }.padding(.horizontal,24).frame(height:64)
        }
            .alert("Adın ve notların silinsin mi?",isPresented:$reset){
                Button("Vazgeç",role:.cancel){}
                Button("Profili sıfırla",role:.destructive){
                    edit = PersonalProfile(rememberChats:s.profile.rememberChats)
                    apply()
                }
            } message:{Text("Kayıtlı sohbetlerin korunur.")}
            .alert("Sohbet hafızası kapatılsın mı?",isPresented:$disableHistory) {
                Button("Vazgeç",role:.cancel){}
                Button("Kapat ve diskten sil",role:.destructive){apply()}
            } message:{Text("Projeler, kayıtlı sohbetler ve taslaklar bu Mac’ten silinir. Klasörlerin ve profilin korunur. Açık konuşmalara uygulamadan çıkana kadar erişebilirsin. Beceriler saklanır. Silmek için Beceri kütüphanesinde (⇧⌘K) sağ alttaki çöp kutusunu kullan.")}
            .alert("Tüm sohbetler silinsin mi?",isPresented:$clear) {
                Button("Vazgeç",role:.cancel){}
                Button("Tümünü sil",role:.destructive){s.clearChats();savedError=s.storageIssue;if savedError.isEmpty {dismiss()}}
            } message:{
                Text((s.libraryBlocked ? "Okunamayan arşiv ve içindeki profil dahil tüm konuşmalar silinecek. Geri alınamaz." :
                        "Projeler, tüm konuşmalar ve taslaklar silinecek. Klasörlerin ve profilin korunur. Bu işlem geri alınamaz.") +
                        " Beceriler saklanır. Silmek için Beceri kütüphanesinde (⇧⌘K) sağ alttaki çöp kutusunu kullan.")
            }
    }
}
