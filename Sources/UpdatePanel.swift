import SwiftUI

struct UpdatePanel:View {
    @EnvironmentObject var s:Studio
    @State private var showRestore=false
    private var state:CLIUpdates {s.updates}
    private var locked:Bool {state.busy || s.active || s.settingUpUnsloth}
    private var heading:String {
        if let task=state.running {return task.progress}
        if state.unverified {return "Uyum testi gerekli"}
        if state.installed?.present == false {return "CLI bulunamadı"}
        if state.pending {return "Yeni sürüm hazır"}
        if !state.issue.isEmpty {return "İşlem tamamlanamadı"}
        if state.latest.isEmpty {return "Sürüm denetimi"}
        return state.current == state.latest ? "Güncel" : "Daha yeni sürüm yok"
    }
    private var when:String {
        guard let date=state.lastCheck else {return "Henüz denetlenmedi"}
        let value=date.formatted(.dateTime.locale(Locale(identifier:"tr_TR")).day().month(.abbreviated).hour().minute())
        return "Son denetim · " + value
    }
    private func run(_ action:CLIAction) {
        Task {await s.updateCLI(action)}
    }
    private func command(_ name:String,icon:String,primary:Bool=false,action:CLIAction)->some View {
        Button {run(action)} label:{
            Label(name,systemImage:icon)
                .font(.system(size:12.5,weight:.semibold)).fixedSize()
                .foregroundStyle(primary ? Color.ink:Color.bright)
                .padding(.horizontal,13).frame(height:34)
                .surface(primary ? .clear:.white.opacity(0.045),10,edge:primary ? .clear:.rule)
        }.buttonStyle(Action(filled:primary)).disabled(locked).opacity(locked ? 0.5:1)
    }
    private func version(_ name:String,_ value:String)->some View {
        VStack(alignment:.leading,spacing:6) {
            Text(name).font(.system(size:12)).foregroundStyle(Color.faint)
            Text(value.isEmpty ? "—":value).font(.system(size:14,weight:.medium,design:.monospaced))
                .lineLimit(1).truncationMode(.middle).help(value)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private var release:some View {
        VStack(alignment:.leading,spacing:17) {
            HStack(spacing:12) {
                Image(systemName:"terminal").font(.system(size:23,weight:.medium))
                    .frame(width:45,height:45).foregroundStyle(Color.sea).surface(.sea.opacity(0.085),13)
                VStack(alignment:.leading,spacing:4) {
                    Text("EVREN CLI").font(.system(size:17,weight:.semibold,design:.rounded))
                    Text("macOS · Apple Silicon").font(.system(size:12)).foregroundStyle(Color.faint)
                }
                Spacer(minLength:4)
                HStack(spacing:6) {
                    if state.busy {ProgressView().controlSize(.mini)}
                    else if !state.issue.isEmpty || state.unverified {Image(systemName:"exclamationmark.triangle")}
                    else if state.pending {Image(systemName:"arrow.down.circle.fill")}
                    else if !state.latest.isEmpty {Image(systemName:"checkmark.circle.fill")}
                    Text(heading).font(.system(size:12,weight:.medium)).lineLimit(2)
                }.padding(.horizontal,10).frame(minHeight:28)
                    .foregroundStyle(state.issue.isEmpty && !state.unverified ? Color.sea:Color.peach)
                    .surface(.white.opacity(0.04),10)
            }
            Rectangle().fill(Color.rule).frame(height:1)
            HStack(spacing:20) {
                version("Kurulu sürüm",state.current)
                Rectangle().fill(Color.rule).frame(width:1,height:32)
                version("Son yayımlanan",state.latest)
            }
            HStack(spacing:8) {
                Text(when).font(.system(size:11.5)).foregroundStyle(Color.faint)
                Spacer(minLength:2)
                command(state.pending ? "Denetle":"Şimdi denetle",icon:"arrow.clockwise",primary:!state.pending,action:.check)
                if state.pending {
                    command("Güncelle",icon:"arrow.down.to.line",primary:true,action:.install)
                }
            }
        }.padding(18).surface(.surface,15,edge:.rule)
    }
    private var preferences:some View {
        VStack(alignment:.leading,spacing:15) {
            Label("Yalnızca elle denetim",systemImage:"hand.raised").fontWeight(.medium)
            Text("Arka planda güncelleme aranmaz. Şimdi denetle, Güncelle ve tanınmayan bir sürüm için Doğrula ve bağla işlemleri GitHub’a bağlanır.")
                .foregroundStyle(Color.faint).font(.system(size:12)).lineSpacing(2).fixedSize(horizontal:false,vertical:true)
            Divider()
            HStack(spacing:14) {
                VStack(alignment:.leading,spacing:5) {
                    Text("Yörünge uyumluluğu").fontWeight(.medium)
                    Text(state.unverified ?
                         "Elle kurulan CLI, son GitHub paketiyle eşleşirse yerel testten sonra bağlanır." :
                         "Model seçimini, planı, yanıt akışını, yardımcı ajanı ve MCP çağrısını geçici bir sunucuda sınar. Sohbetlerini ve anahtarlarını kullanmaz.")
                        .foregroundStyle(Color.faint).font(.system(size:12)).lineSpacing(2).fixedSize(horizontal:false,vertical:true)
                }
                Spacer(minLength:0)
                command(state.unverified ? "Doğrula ve bağla":"Uyumu test et",icon:"checkmark.shield",action:.verify)
                    .disabled(state.installed?.present != true)
            }
            if !state.previous.isEmpty {
                Divider()
                HStack {
                    Text("Önceki sürüm · " + state.previous).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength:2)
                    Button("Geri dön…"){showRestore=true}.disabled(locked)
                }
            }
        }.padding(17).surface(.surface,15,edge:.rule)
    }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:15) {
                release
                if !state.issue.isEmpty || !state.success.isEmpty {
                    Label(state.issue.isEmpty ? state.success:state.issue,systemImage:state.issue.isEmpty ? "checkmark.circle":"exclamationmark.triangle")
                        .font(.system(size:12.5)).foregroundStyle(state.issue.isEmpty ? Color.sea:Color.peach)
                        .fixedSize(horizontal:false,vertical:true)
                }
                preferences
                HStack(alignment:.top,spacing:9) {
                    Image(systemName:"arrow.uturn.backward.circle")
                    Text("Yeni sürüm testleri geçerse kurulur. Son kontrol başarısız olursa önceki sürüme otomatik dönülür.")
                        .fixedSize(horizontal:false,vertical:true).lineSpacing(2)
                }.font(.system(size:12)).foregroundStyle(Color.faint).padding(.horizontal,4)
            }.padding(.horizontal,24).padding(.bottom,18)
        }
        .alert("EVREN CLI \(state.previous) sürümüne dönülsün mü?",isPresented:$showRestore) {
            Button("Vazgeç",role:.cancel){}
            Button("Geri dön"){run(.restore)}
        } message:{Text("Yörünge ve Terminal aynı CLI sürümünü kullanır. Sohbetler, modeller ve gönderim izinleri korunur.")}
    }
}
