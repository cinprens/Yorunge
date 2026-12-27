import SwiftUI
import AppKit

struct TimePanel:View {
    @EnvironmentObject private var s:Studio
    @Environment(\.dismiss) private var dismiss
    @State private var data:TimeVault.ViewData?
    @State private var vault:TimeVault?
    @State private var selected:UUID?
    @State private var title=""
    @State private var busy=false
    @State private var message=""
    @State private var failure=false
    @State private var copy:URL?
    @State private var removeAdded=false
    @State private var preview:TimeVault.Change?
    @State private var confirmation:Decision?
    private enum Decision:String,Identifiable {
        case restore="Bu sürüme dönülsün mü?"
        case delete="Seçili sürüm kaldırılsın mı?"
        case clear="Bu projenin sürüm geçmişi temizlensin mi?"
        var id:String {rawValue}
    }
    private var row:TimeVault.Revision? {
        data?.archive.revisions.first{$0.id==selected} ?? data?.archive.revisions.first
    }
    private var automatic:Bool {data?.archive.automatic==true}
    private var locked:Bool {busy || s.active || s.skillBusy || s.thread.root != vault?.root}
    private func perform(_ success:String="",restore:Bool=false,latest:Bool=false,
                         _ action:@escaping @Sendable (TimeVault) throws -> URL?={_ in nil}) {
        guard !busy,!s.active,let root=s.thread.root,let directory=s.timeDirectory else {return}
        let current=vault
        busy=true
        message=""
        copy=nil
        failure=false
        removeAdded=false
        Task {
            defer {busy=false}
            do {
                let result=try await Task.detached(priority:.userInitiated) {
                    let store=try current ?? TimeVault(root:root,directory:directory)
                    guard store.root==root.standardizedFileURL else {throw Problem("Proje değişti. Pencereyi yeniden aç.")}
                    let output=try action(store)
                    return (store,try store.read(),output)
                }.value
                guard s.thread.root==root else {return}
                vault=result.0
                data=result.1
                copy=result.2
                if latest {selected=nil;title=""}
                message=success
            } catch {
                failure=true
                message=error.localizedDescription
                data=nil
                vault=nil
            }
            if restore {s.invalidateAfterRestore(root)}
        }
    }
    private func save() {
        let name=title,first=data?.archive.revisions.isEmpty==true
        perform("Sürüm bu Mac’te saklandı.",latest:true) {store in
            try store.checkpoint(.manual,title:name,automatic:first ? true:nil)
            return nil
        }
    }
    private func branch(_ id:UUID) {
        let picker=NSOpenPanel()
        picker.canChooseDirectories=true
        picker.canChooseFiles=false
        picker.canCreateDirectories=true
        picker.prompt="Burada oluştur"
        picker.message="Proje dışında bir klasör seç. Kaydedilen metin dosyaları yeni bir alt klasöre yazılacak."
        guard picker.runModal() == .OK,let parent=picker.url,!locked,row?.id==id else {return}
        perform("Bağımsız metin kopyası hazır.") {try $0.branch(id,into:parent)}
    }
    private var header:some View {
        HStack(spacing:12) {
            Image(systemName:"clock.arrow.circlepath").font(.system(size:22)).foregroundStyle(Color.sea)
                .frame(width:42,height:42).surface(.sea.opacity(0.09),12,edge:.sea.opacity(0.15))
            VStack(alignment:.leading,spacing:4) {
                Text("Zaman Makinesi").font(.system(size:21,weight:.semibold,design:.rounded))
                Text(verbatim:s.thread.root?.path ?? "Klasör seçilmedi").lineLimit(1).truncationMode(.middle)
                    .font(.system(size:12)).foregroundStyle(Color.faint)
            }
            Spacer()
            if busy {ProgressView().controlSize(.small)}
            if data?.archive.revisions.isEmpty==false || automatic {
                Toggle("Otomatik kayıt",isOn:Binding(get:{automatic},set:{value in
                    perform(value ? "Otomatik kayıt açık.":"Otomatik kayıt kapalı.",latest:true) {
                        try $0.configure(value)
                        return nil
                    }
                })).toggleStyle(.switch).controlSize(.small).disabled(locked)
                    .help("İzin verilen ilk işlemden önce ve görev bitince farklı sürümleri kaydet.")
            }
            if s.thread.root != nil {
                Button {perform()} label:{Image(systemName:"arrow.clockwise").frame(width:28,height:28)}
                    .buttonStyle(Action()).disabled(busy).help("Diskten yenile").accessibilityLabel("Diskten yenile")
            }
            Button {dismiss()} label:{Image(systemName:"xmark").frame(width:28,height:28)}
                .buttonStyle(Action()).keyboardShortcut(.cancelAction).disabled(busy).accessibilityLabel("Kapat")
        }
    }
    private var newRevision:some View {
        HStack(spacing:10) {
            TextField("Sürüm adı, örneğin İlk çalışan menü",text:$title)
                .textFieldStyle(.plain).padding(.horizontal,12).frame(height:36).surface(.field,10,edge:.rule)
                .onSubmit{if !locked {save()}}
            Button(action:save) {
                Label("Sürüm kaydet",systemImage:"plus").fontWeight(.semibold).foregroundStyle(Color.ink)
                    .padding(.horizontal,14).frame(height:36)
            }.buttonStyle(Action(filled:true))
        }.disabled(locked)
    }
    private var intro:some View {
        VStack(spacing:15) {
            Image(systemName:"clock.badge.checkmark").font(.system(size:38)).foregroundStyle(Color.sea)
                .frame(width:76,height:76).surface(.sea.opacity(0.075),24,edge:.sea.opacity(0.14))
            Text("Çalışan hâlini sakla").font(.system(size:22,weight:.semibold,design:.rounded))
            Text("Bir sürüme dönebilir veya o sürümden ayrı bir çalışma kopyası oluşturabilirsin. İlk kayıt bu klasörde otomatik kaydı da açar. İstediğinde kapatabilirsin.")
                .multilineTextAlignment(.center).foregroundStyle(Color.faint).lineSpacing(4)
            newRevision.padding(.top,6)
        }.frame(maxWidth:480).frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    private func timeline(_ rows:[TimeVault.Revision])->some View {
        VStack(alignment:.leading,spacing:7) {
            Text("SÜRÜMLER  ·  \(rows.count) / 40").smallTitle().foregroundStyle(Color.faint)
            ScrollView {
                LazyVStack(spacing:7) {
                    ForEach(rows) {entry in
                        let active=entry.id==row?.id
                        let tint:Color=entry.kind == .manual ? .sea : entry.kind == .stopped ? .peach:.lilac
                        Button {selected=entry.id;removeAdded=false} label:{
                            VStack(alignment:.leading,spacing:6) {
                                HStack {
                                    Circle().fill(tint).frame(width:7,height:7)
                                    Text(entry.kind.label).foregroundStyle(tint)
                                    Spacer()
                                    Text(entry.date,format:.dateTime.hour().minute().locale(Locale(identifier:"tr_TR")))
                                        .monospacedDigit().foregroundStyle(Color.faint)
                                }.font(.system(size:11,weight:.medium))
                                Text(verbatim:entry.title).fontWeight(.semibold).lineLimit(2)
                                HStack {
                                    Text(entry.date,format:.dateTime.day().month(.abbreviated).year().locale(Locale(identifier:"tr_TR")))
                                    Spacer()
                                    Text("\(entry.files.count) dosya")
                                }.font(.system(size:11)).foregroundStyle(Color.faint)
                            }.padding(12).frame(maxWidth:.infinity,alignment:.leading)
                                .surface(active ? .sea.opacity(0.08):.surface,11,edge:active ? .sea.opacity(0.5):.rule)
                        }.buttonStyle(.plain).multilineTextAlignment(.leading)
                    }
                }.padding(.trailing,8)
            }
        }.frame(width:248)
    }
    private func changes(_ entry:TimeVault.Revision,_ list:[TimeVault.Change])->some View {
        let deleted=list.filter{$0.new==nil}.count
        let count=list.count-(removeAdded ? 0:deleted)
        return VStack(alignment:.leading,spacing:11) {
            HStack {
                Text(verbatim:entry.title).font(.system(size:18,weight:.semibold,design:.rounded)).lineLimit(2)
                Spacer()
                Button {confirmation = .delete} label:{Image(systemName:"trash").foregroundStyle(Color.peach).frame(width:30,height:30)}
                    .buttonStyle(Action()).help("Sürümü kaldır").accessibilityLabel("Sürümü kaldır")
            }
            Text("Geri dönüşte \(count) dosya değişecek. Farkı görmek için dosyayı seç.").foregroundStyle(Color.faint)
            if list.isEmpty {
                Label("Geri yüklenecek fark yok",systemImage:"checkmark.circle").foregroundStyle(Color.sea)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing:6) {
                        ForEach(list) {change in
                            Button {preview=change} label:{
                                HStack(spacing:8) {
                                    Text(change.new==nil && !removeAdded ? "Koru":change.label)
                                        .font(.system(size:11,weight:.semibold))
                                        .foregroundStyle(change.new==nil ? Color.peach:.sea).frame(width:52,alignment:.leading)
                                    Text(verbatim:change.path).lineLimit(1).truncationMode(.middle).help(change.path)
                                    Spacer()
                                    Image(systemName:"chevron.right").font(.caption).foregroundStyle(Color.faint)
                                }.padding(10).surface(.surface,9,edge:.rule)
                            }.buttonStyle(Action())
                        }
                    }.padding(.trailing,8)
                }
            }
            if deleted>0 {
                Toggle("Sürümde bulunmayan \(deleted) kayıtlı dosyayı kaldır",isOn:$removeAdded)
                    .toggleStyle(.checkbox).foregroundStyle(Color.peach)
            }
            Text("Bu sürümde olmayan dosyalar varsayılan olarak korunur. Ayrı kopya yalnızca bu sürümdeki metinleri içerir.")
                .font(.system(size:12)).foregroundStyle(Color.faint).fixedSize(horizontal:false,vertical:true)
            HStack {
                Button {branch(entry.id)} label:{
                    Label("Ayrı kopya oluştur",systemImage:"arrow.triangle.branch").padding(.horizontal,10).frame(height:35).surface(.field,10)
                }.buttonStyle(Action()).disabled(entry.files.isEmpty)
                Spacer()
                Button {confirmation = .restore} label:{
                    Label("Bu sürüme dön",systemImage:"clock.arrow.circlepath").fontWeight(.semibold)
                        .foregroundStyle(Color.ink).padding(.horizontal,13).frame(height:35)
                }.buttonStyle(Action(filled:true)).disabled(count==0).opacity(count==0 ? 0.45:1)
            }
        }
    }
    private func content(_ view:TimeVault.ViewData)->some View {
        VStack(alignment:.leading,spacing:14) {
            if let row {
                newRevision
                HStack(alignment:.top,spacing:16) {
                    timeline(view.archive.revisions)
                    Divider()
                    changes(row,view.changes(row))
                }
            } else {intro}
            Divider()
            Text("Yazılabilir UTF-8 metinleri · Dosya başına 256 KiB. Görseller, gizli ve hassas yollar, bağlantılar ve derleme klasörleri kapsama girmez. Eski otomatik sürümler yer açmak için kaldırılabilir.")
                .font(.system(size:11.5)).lineSpacing(2).foregroundStyle(Color.faint).fixedSize(horizontal:false,vertical:true)
            HStack(spacing:8) {
                Label("Bu Mac’te şifreli",systemImage:"lock.shield").foregroundStyle(Color.sea)
                Text("·  \(view.current.files.count) dosya  ·  \(view.current.skipped) öğe atlandı")
                Text("·  "+ByteCountFormatter.string(fromByteCount:Int64(view.archive.bytes),countStyle:.file)+" / 32 MiB")
                Spacer()
                if row != nil {
                    Button("Geçmişi temizle"){confirmation = .clear}.buttonStyle(.plain).foregroundStyle(Color.peach)
                }
            }.font(.system(size:11.5)).foregroundStyle(Color.faint)
        }.disabled(locked)
    }
    private func decision(_ item:Decision)->Alert {
        let buttons=Alert.Button.cancel(Text("Vazgeç"))
        let title=Text(item.rawValue)
        if item == .restore,let row,let data {
            let remove=removeAdded
            let files=data.changes(row)
            let count=remove ? files.filter{$0.new==nil}.count:0
            let text="\(files.filter{$0.new != nil}.count) dosya yazılacak, \(count) dosya kaldırılacak. Önce mevcut metinler kaydedilecek. Bu klasörün tek dosyalık geri alma geçmişi sıfırlanacak."
            return Alert(title:title,message:Text(text),primaryButton:.destructive(Text("Kaydet ve dön")) {
                guard !locked else {return}
                perform("Sürüme dönüldü. Önceki hâli geçmişte saklandı.",restore:true,latest:true) {
                    try $0.restore(row.id,reviewed:data,removeAdded:remove)
                    return nil
                }
            },secondaryButton:buttons)
        }
        let id=item == .clear ? nil:row?.id
        let detail=item == .clear ? "Tüm kayıtlar kaldırılacak ve otomatik kayıt kapanacak." : "Bu kayıt kalıcı olarak kaldırılacak."
        return Alert(title:title,message:Text(detail+" Proje dosyalarına dokunulmaz."),primaryButton:.destructive(Text("Kaldır")){
            guard !locked,item == .clear || id != nil else {return}
            perform("Geçmiş güncellendi.",latest:true){try $0.forget(id);return nil}
        },secondaryButton:buttons)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:15) {
            header
            if !message.isEmpty {
                HStack {
                    Text(verbatim:message).foregroundStyle(failure ? Color.peach:.sea).lineLimit(3).help(message)
                    Spacer()
                    if let copy {
                        Button("Finder’da göster"){NSWorkspace.shared.activateFileViewerSelecting([copy])}
                        Button("Kopyayı aç"){s.folder(copy);dismiss()}
                    }
                }.font(.system(size:12))
            }
            if let data {content(data)}
            else if s.thread.root==nil {
                VStack(spacing:15) {
                    Text("Sürümler için bir proje klasörü seç.").font(.headline)
                    Button("Klasör seç"){s.pickFolder()}
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                VStack(spacing:14) {
                    if busy {ProgressView("Sürümler hazırlanıyor…")}
                    else {Button("Yeniden dene"){perform()}}
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }.padding(22).frame(width:808,height:590).foregroundStyle(Color.bright).font(.system(size:13))
            .tint(.sea).background(Color.ink).preferredColorScheme(.dark)
            .interactiveDismissDisabled(busy)
            .onChange(of:s.thread.root,initial:true){_,_ in
                selected=nil;data=nil;vault=nil;title="";copy=nil
                perform()
            }
            .alert(item:$confirmation,content:decision)
            .sheet(item:$preview){item in
                VStack(alignment:.leading,spacing:14) {
                    HStack {
                        Text(verbatim:item.path).font(.headline).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Kapat"){preview=nil}.keyboardShortcut(.cancelAction)
                    }
                    Text("− Güncel dosya     + Seçilen sürüm").foregroundStyle(Color.sea)
                    ScrollView([.horizontal,.vertical]) {
                        Text(verbatim:item.preview).font(.system(size:12,design:.monospaced)).textSelection(.enabled)
                    }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                }.padding(20).frame(width:730,height:480).background(Color.ink).foregroundStyle(Color.bright)
            }
    }
}
