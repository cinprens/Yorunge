import SwiftUI

// Inspecting a provider never changes where the open conversation is sent.
struct ConnectionSelection {
    var mode:Engine
    var address:String
    var localModel:String
    var cloudModel:String
    var catalog:Endpoint?
    var models:[String]
    @MainActor init(_ s:Studio) {
        mode = s.thread.mode
        address = s.thread.host
        catalog = try? Endpoint(address)
        models = s.localModels
        localModel = mode.usesLMStudio ? s.thread.model : (models.first ?? "")
        cloudModel = mode == .evren ? s.thread.model : (s.remoteModels.first ?? "")
    }
    var endpoint:Endpoint? {try? Endpoint(address)}
    var choices:[String] {catalog == endpoint ? models : []}
    var selectedModel:String {
        if mode == .evren {return cloudModel}
        return mode.usesLMStudio && catalog == endpoint ? localModel : ""
    }
    mutating func update(_ result:[String],from host:Endpoint) {
        guard host == endpoint else {return}
        models=result
        catalog=host
        if !result.contains(localModel) {localModel=result.first ?? ""}
    }
}

private extension Engine {
    var summary:String {
        switch self {
        case .unsloth: return "Yerel CLI ve ajanlar"
        case .local: return "Ajan ve salt okunur"
        case .evrenLocal: return "LM Studio · Plan"
        case .evren: return "EVREN API · Plan"
        }
    }
}

private struct TestButton:View {
    let service:String
    let action:@MainActor () async throws -> String
    @State private var request:UUID?
    @State private var result = ""
    @State private var failure = ""
    var body:some View {
        Button {
            result=""; failure=""; request=UUID()
        } label:{
            HStack(spacing:6) {
                if request != nil {ProgressView().controlSize(.mini)}
                else {Image(systemName:failure.isEmpty ? (result.isEmpty ? "waveform.path.ecg":"checkmark.circle.fill"):"exclamationmark.triangle")}
                Text(request != nil ? "Deneniyor…" : (result.isEmpty ? "Test et":result))
                    .monospacedDigit()
            }.fixedSize().padding(.horizontal,11).frame(height:31)
                .foregroundStyle(failure.isEmpty ? Color.sea:Color.peach)
                .surface((failure.isEmpty ? Color.sea:Color.peach).opacity(0.08),9)
        }.buttonStyle(Action()).disabled(request != nil)
            .accessibilityLabel(service + " bağlantısını test et")
            .accessibilityValue(request != nil ? "Deneniyor" : (failure.isEmpty ? result:failure))
            .help(service + " bağlantısını dene. Sohbet ve dosya içeriği gönderilmez.")
            .task(id:request) {
                guard let id=request else {return}
                let start = ProcessInfo.processInfo.systemUptime
                defer {if request == id {request=nil}}
                do {
                    let label = try await action()
                    guard !Task.isCancelled else {return}
                    let ms = Int(((ProcessInfo.processInfo.systemUptime-start)*1000).rounded())
                    result = label + " · \(ms) ms"
                } catch {
                    guard !Task.isCancelled else {return}
                    failure = (error as? Problem)?.errorDescription ?? "Sunucuya ulaşılamadı. Adresi ve portu kontrol et."
                }
            }
            .alert(service + " testi tamamlanamadı",isPresented:Binding(get:{!failure.isEmpty},set:{if !$0 {failure=""}})) {
                Button("Tamam",role:.cancel){}
            } message:{Text(failure)}
    }
}

private struct UnslothCLIs:View {
    @EnvironmentObject var s:Studio
    private func status(_ cli:ExternalCLI)->some View {
        let version=s.cliVersions[cli] ?? ""
        let label=version.isEmpty ? (s.checkingCLIs ? "Aranıyor…":"Bulunamadı"):version
        return HStack(spacing:10) {
            Image(systemName:cli.modeSymbol).font(.system(size:15,weight:.medium))
                .foregroundStyle(cli.modeTint).frame(width:32,height:32)
                .surface(cli.modeTint.opacity(0.09),9)
            VStack(alignment:.leading,spacing:4) {
                Text(cli.title).font(.system(size:12.5,weight:.semibold))
                Text(verbatim:label).font(.system(size:11.5)).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(version.isEmpty && !s.checkingCLIs ? Color.peach:.faint)
                    .help(label)
            }
            Spacer(minLength:0)
            if s.externalCLI==cli && !s.unslothChanged {
                Image(systemName:"checkmark.circle.fill").foregroundStyle(cli.modeTint)
                    .accessibilityLabel("Bu sohbetin çalışma modu")
            }
        }.padding(10).frame(maxWidth:.infinity,alignment:.leading)
            .surface(.rail,11,edge:.rule)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Text("YEREL CLI SEÇENEKLERİ").smallTitle()
                Spacer()
                CLIVersionRefresh()
            }
            HStack(spacing:10) {
                status(.codex)
                status(.claude)
            }
            Text("Mesaj kutusundaki çalışma modundan EVREN, Codex veya Claude Code ajanını seç. Her biri kendi oturumunda aynı Unsloth modelini ve Yörünge araçlarını kullanır. Ajan değiştirince dosya ve test onayı sıfırlanır. Güvenli terminal tercihin korunur.")
                .font(.system(size:12)).foregroundStyle(Color.faint).lineSpacing(2)
                .fixedSize(horizontal:false,vertical:true)
        }
    }
}

private struct PermissionRow:View {
    @EnvironmentObject var s:Studio
    @State private var showTrust=false
    @State private var revokeAll=false
    var body:some View {
        HStack(spacing:11) {
            Image(systemName:s.remembersUnsloth ? "checkmark.shield.fill":"shield")
                .font(.system(size:18)).foregroundStyle(s.remembersUnsloth ? Color.sea:Color.faint)
            VStack(alignment:.leading,spacing:4) {
                Text(s.remembersUnsloth ? "Gönderim izni hatırlanıyor":"Gönderim izni").fontWeight(.medium)
                if s.canRememberUnsloth {
                    Text(s.consentScope).lineLimit(1).truncationMode(.middle).help(s.consentScope)
                } else {
                    Text("Bu bağlantıyı seçtikten sonra izin verebilirsin.")
                }
            }.font(.system(size:12)).foregroundStyle(Color.faint)
            Spacer(minLength:0)
            if s.canRememberUnsloth {
                if s.remembersUnsloth {
                    Button("İzni unut"){s.forgetUnsloth(currentOnly:true)}
                } else {
                    Button("İzni hatırla…"){showTrust=true}
                }
            }
            if s.unslothGrants.count > (s.remembersUnsloth ? 1:0) {
                Menu {
                    Button("Tüm izinleri unut (\(s.unslothGrants.count))…",role:.destructive){revokeAll=true}
                } label:{Image(systemName:"ellipsis.circle").font(.system(size:16))}
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Diğer gönderim izinleri")
            }
        }.controlSize(.small)
            .alert("Unsloth izni hatırlansın mı?",isPresented:$showTrust) {
                Button("Vazgeç",role:.cancel){}
                Button("İzni hatırla"){s.rememberUnsloth()}
            } message:{Text(s.consentText)}
            .alert("Tüm Unsloth izinleri unutulsun mu?",isPresented:$revokeAll) {
                Button("Vazgeç",role:.cancel){}
                Button("Tüm izinleri unut",role:.destructive){s.forgetUnsloth()}
            } message:{Text("Her proje için bir sonraki gönderimde tekrar izin istenir. Anahtarın ve sohbetlerin korunur.")}
    }
}

struct ConnectionsPanel:View {
    @EnvironmentObject var s:Studio
    @Binding var draft:ConnectionSelection
    var finish:()->Void
    @State private var error = ""
    @State private var checkingCLI = false
    @State private var copied = ""
    private var changed:Bool {
        if s.thread.mode != draft.mode {return true}
        if draft.mode == .unsloth {return s.unslothChanged}
        if draft.mode.usesLMStudio && draft.endpoint != (try? Endpoint(s.thread.host)) {return true}
        return !draft.selectedModel.isEmpty && draft.selectedModel != s.thread.model
    }
    private func use() {
        do {
            if changed {
                try s.applyConnection(draft.mode,address:draft.address,model:draft.selectedModel)
            }
            finish()
        } catch {self.error = error.localizedDescription}
    }
    private func card(_ mode:Engine) -> some View {
        let selected = mode == draft.mode
        let current = mode == s.thread.mode && !(mode == .unsloth && s.unslothChanged)
        return Button {draft.mode=mode;error=""} label:{
            HStack(spacing:11) {
                Image(systemName:mode.symbol).font(.system(size:16,weight:.medium))
                    .frame(width:33,height:33).foregroundStyle(selected ? Color.sea:Color.faint)
                    .surface(selected ? .sea.opacity(0.11):.white.opacity(0.045),10)
                VStack(alignment:.leading,spacing:4) {
                    Text(mode == .unsloth ? "Unsloth":mode.rawValue).font(.system(size:13.5,weight:.semibold))
                        .foregroundStyle(selected ? Color.sea:Color.bright)
                    Text(mode.summary).font(.system(size:11.5)).foregroundStyle(Color.faint)
                }.lineLimit(1)
                Spacer(minLength:2)
                if current {
                    Image(systemName:"checkmark.circle.fill").foregroundStyle(Color.sea).font(.system(size:15))
                        .accessibilityHidden(true)
                }
            }.padding(.horizontal,13).frame(maxWidth:.infinity).frame(height:61)
                .surface(selected ? .sea.opacity(0.07):.surface,13,edge:selected ? .sea.opacity(0.55):.rule)
        }.buttonStyle(Action()).accessibilityAddTraits(selected ? .isSelected:[])
            .accessibilityValue(current ? "Bu sohbetin bağlantısı":"")
    }
    private func command(_ command:String)->some View {
        Button {
            clip(command); copied=command
            DispatchQueue.main.asyncAfter(deadline:.now()+1.6){if copied==command {copied=""}}
        } label:{
            HStack(spacing:8) {
                Text(command).font(.system(size:12,design:.monospaced))
                Image(systemName:copied == command ? "checkmark":"doc.on.doc").font(.caption)
            }.padding(.horizontal,10).frame(height:30).surface(.ink,8,edge:.rule)
        }.buttonStyle(Action()).help("Terminal komutunu kopyala")
    }
    private var unsloth:some View {
        VStack(alignment:.leading,spacing:13) {
            HStack(spacing:9) {
                Label("Unsloth Studio",systemImage:"server.rack").font(.system(size:14,weight:.semibold))
                Spacer(minLength:4)
                if let target = s.unslothProfile, !s.settingUpUnsloth {
                    TestButton(service:"Unsloth") {
                        try await s.verifyUnsloth(target)
                        return "Model listede"
                    }.id([target.address,target.model])
                }
                Button {s.setupUnsloth()} label:{
                    Label(s.settingUpUnsloth ? "Kurulum…" : (s.unslothProfile == nil ? "Unsloth’u bağla" : "Düzenle"),systemImage:"key")
                        .fixedSize().padding(.horizontal,10).frame(height:31).surface(.white.opacity(0.055),9,edge:.rule)
                }.buttonStyle(Action()).disabled(s.settingUpUnsloth)
                    .help("Adresi, modeli ve Anahtar Zinciri’ndeki anahtarı ayrı pencerede düzenle")
            }
            if let target = s.unslothProfile {
                VStack(alignment:.leading,spacing:7) {
                    HStack(spacing:8) {
                        Text(target.address).font(.system(size:12,design:.monospaced)).textSelection(.enabled)
                        if target.address.hasPrefix("http:") {
                            Label("Şifresiz HTTP",systemImage:"lock.open").foregroundStyle(Color.peach)
                                .help("Test ve sohbet sırasında anahtar, sohbet sırasında da içerik şifresiz iletilir.")
                        }
                    }.font(.system(size:11.5))
                    Text(target.model).lineLimit(1).truncationMode(.middle).help(target.model).textSelection(.enabled)
                }.foregroundStyle(Color.faint)
            } else if s.unslothIssue.isEmpty {
                Text("Sunucu adresini ve anahtarını açılan pencerede girip modelini seç. Anahtarın macOS Anahtar Zinciri’nde saklanır.").foregroundStyle(Color.faint)
            }
            if !s.unslothIssue.isEmpty {Text(s.unslothIssue).foregroundStyle(Color.peach)}
            if s.unslothChanged {Text("Kayıtlı hedef değişti. Eski sohbet önceki sunucusuna bağlı kalır.").foregroundStyle(Color.peach)}
            UnslothCLIs()
            if s.unslothProfile != nil {
                Divider()
                PermissionRow()
            }
        }
    }
    @ViewBuilder private func modelPicker(_ models:[String],selection:Binding<String>) -> some View {
        if !models.isEmpty {
            HStack {
                Text("Sohbet modeli").foregroundStyle(Color.faint)
                Spacer()
                Menu {
                    ForEach(models,id:\.self){item in
                        Button {selection.wrappedValue=item} label:{
                            if item == selection.wrappedValue {Label(item,systemImage:"checkmark")} else {Text(item)}
                        }
                    }
                } label:{
                    Text(models.contains(selection.wrappedValue) ? selection.wrappedValue:"Model seç")
                        .lineLimit(1).truncationMode(.middle)
                }.frame(maxWidth:350,alignment:.trailing)
            }
        }
    }
    private var studio:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Label("LM Studio",systemImage:"desktopcomputer").font(.system(size:14,weight:.semibold))
                Spacer()
                TestButton(service:"LM Studio") {
                    let host = try Endpoint(draft.address)
                    let models = try await host.models()
                    try Task.checkCancellation()
                    draft.update(models,from:host)
                    guard !models.isEmpty else {throw Problem("Sunucu yanıt verdi. LM Studio’da bir sohbet modeli yükle.")}
                    return "\(models.count) model"
                }.id(draft.address)
            }
            HStack(spacing:8) {
                TextField("127.0.0.1:1234",text:$draft.address)
                    .textFieldStyle(.plain).font(.system(size:13,design:.monospaced))
                    .padding(10).surface(.ink,9,edge:.rule).accessibilityLabel("LM Studio sunucu adresi")
                    .onChange(of:draft.address){_,_ in error=""}
                Button("Bu Mac"){draft.address="127.0.0.1:1234"}
            }
            modelPicker(draft.choices,selection:$draft.localModel)
            if draft.endpoint == (try? Endpoint(s.thread.host)) && !s.checkIssue.isEmpty && draft.choices.isEmpty {
                Text(s.checkIssue).font(.system(size:12)).foregroundStyle(Color.peach)
            }
            if draft.endpoint?.onThisMac == false {
                Label("HTTP şifresiz. Yalnızca güvendiğin bir ağ ve sunucu kullan.",systemImage:"lock.open")
                    .foregroundStyle(Color.peach).font(.system(size:12))
            } else if draft.choices.isEmpty {
                Text("Sohbet modellerini listelemek için sunucu adresini girip Test et düğmesine bas.").foregroundStyle(Color.faint)
            }
            if draft.mode == .evrenLocal {
                Divider()
                HStack {
                    Text("Onaylı işlemler için Terminal komutu").foregroundStyle(Color.faint)
                    Spacer()
                    command("evren-yerel")
                }
            }
        }
    }
    private var cloud:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Label("EVREN API",systemImage:"cloud").font(.system(size:14,weight:.semibold))
                Spacer()
                Button(checkingCLI ? "Denetleniyor…":"İnternetten model listesini al") {
                    checkingCLI=true
                    Task {
                        await s.checkCLI(discoverCloud:true)
                        if !s.remoteModels.contains(draft.cloudModel) {draft.cloudModel=s.remoteModels.first ?? ""}
                        checkingCLI=false
                    }
                }.disabled(checkingCLI)
            }
            HStack {
                Text(s.key ? "API anahtarı kayıtlı." : "Bulut hesabı ve modeller yalnızca isteğinle denetlenir.")
                Spacer()
                command("evren login")
            }
            modelPicker(s.remoteModels,selection:$draft.cloudModel)
            Text("İletiler ve okunan dosyalar EVREN sunucularına gönderilebilir. API kredisi kullanılır. Qwen hafızası paylaşılmaz.")
                .foregroundStyle(Color.faint).fixedSize(horizontal:false,vertical:true)
        }
    }
    private var memory:some View {
        HStack(spacing:12) {
            Image(systemName:"brain.head.profile").font(.system(size:18)).foregroundStyle(Color.lilac)
                .frame(width:35,height:35).surface(.lilac.opacity(0.08),10)
            VStack(alignment:.leading,spacing:5) {
                Text("BGE-M3 · Yerel hafıza").font(.system(size:13.5,weight:.semibold))
                Text("Bu Mac · 127.0.0.1:1234").font(.system(size:12)).foregroundStyle(Color.faint)
            }
            Spacer(minLength:4)
            TestButton(service:"BGE-M3") {
                _ = try await EmbeddingClient().embed(["Yörünge bağlantı denemesi"])
                return "\(EmbeddingClient.dimensions) boyut"
            }
        }.padding(15).surface(.lilac.opacity(0.046),14,edge:.lilac.opacity(0.14))
            .help("Anlam araması ve Qwen hafızası için kullanılır. Test yalnızca sabit bir örnek metin gönderir.")
    }
    private var footer:some View {
        HStack(spacing:12) {
            if !error.isEmpty {
                Text(error).foregroundStyle(Color.peach)
            } else if changed {
                Text("Yeni sohbet açılır. Mevcut sohbetin ve taslağın korunur.").foregroundStyle(Color.faint)
            } else {
                HStack(spacing:6) {
                    Circle().fill(Color.sea).frame(width:6,height:6)
                    Text("Seçili").foregroundStyle(Color.faint)
                    Text(s.connectionLabel).fontWeight(.medium)
                }
            }
            Spacer(minLength:0)
            if changed {
                Button("Vazgeç"){finish()}.buttonStyle(Action()).fixedSize().padding(.horizontal,4)
            }
            Button {use()} label:{
                Text(changed ? "Bağlantıyı kullan":"Bitti").font(.system(size:13,weight:.semibold))
                    .fixedSize().foregroundStyle(Color.ink).padding(.horizontal,21).frame(height:35)
            }.buttonStyle(Action(filled:true)).keyboardShortcut(.defaultAction)
                .disabled(changed && (s.settingUpUnsloth || s.active))
        }.font(.system(size:12)).frame(height:64).padding(.horizontal,24)
    }
    var body:some View {
        VStack(spacing:0) {
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    VStack(spacing:10) {
                        HStack(spacing:10) {card(.unsloth);card(.local)}
                        HStack(spacing:10) {card(.evrenLocal);card(.evren)}
                    }
                    VStack(alignment:.leading,spacing:10) {
                        switch draft.mode {
                        case .unsloth: unsloth
                        case .local,.evrenLocal: studio
                        case .evren: cloud
                        }
                        if draft.mode == .unsloth && s.version.isEmpty {
                            Text("EVREN modları için doğrulanmış EVREN CLI gerekir. Mesaj kutusunda başka bir CLI seçebilir veya Yörünge · Ajan ile doğrudan bağlanabilirsin.").foregroundStyle(Color.peach)
                        } else if draft.mode != .local && s.version.isEmpty {
                            Text(s.updates.unverified ? "Güncellemeler bölümünden CLI uyumluluğunu doğrula." : "EVREN CLI bulunamadı. Kurulumdan sonra bağlantıları yenile.").foregroundStyle(Color.peach)
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading)
                        .padding(16).surface(.surface,14,edge:.rule)
                    memory
                }.padding(.horizontal,24).padding(.bottom,12)
            }
            Rectangle().fill(Color.rule).frame(height:1)
            footer
        }.onChange(of:s.unslothProfile){_,_ in error=""}
    }
}
