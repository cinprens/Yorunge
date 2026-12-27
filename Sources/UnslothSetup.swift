import AppKit

/// A single, persistent window. Nothing dismisses it between consent, model
/// discovery and saving. Only a verified Keychain write counts as success.
@MainActor
private final class Setup: NSObject, NSApplicationDelegate, NSWindowDelegate, NSTextFieldDelegate {
    let suggested:UnslothAddress?
    private let prior = try? UnslothProfile.load()
    private var panel:NSWindow!
    private let host=NSTextField(), secret=NSSecureTextField()
    private let consent=NSButton(checkboxWithTitle:"",target:nil,action:nil)
    private let notice=NSTextField(wrappingLabelWithString:"")
    private let status=NSTextField(wrappingLabelWithString:"")
    private let picker=NSPopUpButton(frame:.zero,pullsDown:false)
    private let spinner=NSProgressIndicator()
    private let primary=NSButton(title:"Modelleri getir",target:nil,action:nil)
    private let cancel=NSButton(title:"Vazgeç",target:nil,action:nil)
    private var lookup:Task<Void,Never>?
    private var fetched:UnslothAddress?
    private var models=[String]()
    private var closing=false
    private(set) var saved=false
    init(suggested:UnslothAddress?) {self.suggested=suggested}

    func applicationDidFinishLaunching(_ notification:Notification) {
        let menu=NSMenu()
        let appItem=NSMenuItem()
        appItem.submenu=NSMenu()
        appItem.submenu?.addItem(withTitle:"Kurulumu kapat",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        menu.addItem(appItem)
        let edit=NSMenu(title:"Düzen")
        edit.addItem(withTitle:"Yapıştır",action:#selector(NSText.paste(_:)),keyEquivalent:"v")
        edit.addItem(withTitle:"Tümünü seç",action:#selector(NSText.selectAll(_:)),keyEquivalent:"a")
        let editItem=NSMenuItem()
        editItem.submenu=edit
        menu.addItem(editItem)
        NSApp.mainMenu=menu

        let size=NSSize(width:544,height:478)
        panel=NSWindow(contentRect:NSRect(origin:.zero,size:size),
                       styleMask:[.titled,.closable,.miniaturizable],backing:.buffered,defer:false)
        panel.isReleasedWhenClosed=false
        panel.delegate=self
        panel.title="Yörünge · Unsloth Studio"
        let view=panel.contentView!
        func place(_ v:NSView,_ top:CGFloat,_ height:CGFloat,_ x:CGFloat=24,_ width:CGFloat=496) {
            v.frame=NSRect(x:x,y:size.height-top-height,width:width,height:height)
            view.addSubview(v)
        }
        func label(_ text:String,_ top:CGFloat,_ font:CGFloat=13) {
            let f=NSTextField(labelWithString:text)
            f.font = .systemFont(ofSize:font,weight:.semibold)
            place(f,top,font+6)
        }
        label("Unsloth bağlantısı",19,21)
        let blurb=NSTextField(labelWithString:"Seçtiğin model ve anahtar bu Mac’in Anahtar Zinciri’ne kaydedilir.")
        blurb.textColor = .secondaryLabelColor
        place(blurb,50,20)
        label("Sunucu adresi",85)
        label("Unsloth API anahtarı",151)
        for (field,title,top) in [(host,"Sunucu adresi",107),(secret,"Unsloth API anahtarı",173)] {
            field.delegate=self
            field.setAccessibilityLabel(title)
            field.controlSize = .large
            field.font = .monospacedSystemFont(ofSize:13,weight:.regular)
            field.lineBreakMode = .byTruncatingHead
            field.cell?.isScrollable=true
            field.usesSingleLineMode=true
            place(field,CGFloat(top),30)
        }
        host.stringValue=suggested?.address ?? prior?.address ?? ""
        host.placeholderString="http://192.168.1.50:8888/v1"
        secret.placeholderString="Tam anahtarı yapıştır"
        notice.font = .systemFont(ofSize:12)
        place(notice,215,36)
        consent.title="Bu adrese şifrelenmeden gönderilmesini onaylıyorum"
        consent.target=self
        consent.action=#selector(consentChanged)
        place(consent,255,22)
        label("Sohbet modeli",292)
        picker.setAccessibilityLabel("Sohbet modeli")
        picker.controlSize = .large
        place(picker,313,32,21,502)
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped=false
        place(spinner,364,16,25,16)
        status.font = .systemFont(ofSize:13)
        place(status,358,54)
        for b in [cancel,primary] {
            b.controlSize = .large
            b.bezelStyle = .rounded
            b.target=self
        }
        primary.action=#selector(nextStep)
        primary.keyEquivalent="\r"
        cancel.action=#selector(closePanel)
        cancel.keyEquivalent="\u{1b}"
        place(cancel,416,38,230,118)
        place(primary,416,38,352,172)
        host.nextKeyView=secret
        secret.nextKeyView=consent
        consent.nextKeyView=picker
        picker.nextKeyView=primary
        panel.initialFirstResponder=host.stringValue.isEmpty ? host:secret
        reset()
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
    }

    private func message(_ text:String, _ color:NSColor = .secondaryLabelColor) {
        status.textColor=color
        status.stringValue=text
        status.setAccessibilityValue(text)
    }
    private func reset() {
        fetched=nil
        models=[]
        picker.removeAllItems()
        picker.addItem(withTitle:"Önce modelleri getir")
        picker.isEnabled=false
        primary.title="Modelleri getir"
        let lan=(try? UnslothAddress(host.stringValue))?.insecureLAN==true
        consent.isHidden = !lan
        notice.textColor = lan ? .systemOrange : .secondaryLabelColor
        notice.stringValue = lan
            ? "HTTP bağlantısı şifresizdir. Ağ trafiğini görebilen kişiler anahtarı ve sohbet içeriğini okuyabilir."
            : "127.0.0.1 bu Mac’i gösterir. Başka bir bilgisayar için o cihazın ağ adresini kullan."
        message("")
    }
    func controlTextDidChange(_ obj:Notification) {
        guard lookup==nil, !saved else {return}
        if (obj.object as? NSTextField) === host {consent.state = .off}
        reset()
    }
    @objc private func consentChanged() {
        if consent.state != .on {reset()} else {message("")}
    }
    private func busy(_ value:Bool) {
        for control in [host,secret,consent,primary] as [NSControl] {control.isEnabled = !value}
        if value {
            spinner.startAnimation(nil)
            status.frame.origin.x=50
            status.frame.size.width=470
        } else {
            spinner.stopAnimation(nil)
            status.frame.origin.x=24
            status.frame.size.width=496
        }
    }
    @objc private func nextStep() {
        if saved {closePanel();return}
        guard !closing,lookup==nil else {return}
        panel.makeFirstResponder(nil)
        do {
            let server=try UnslothAddress(host.stringValue)
            let key=secret.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
            let api=try UnslothAPI(server:server,key:key)
            if server.insecureLAN && (consent.isHidden || consent.state != .on) {
                message("Bu sunucuya istek göndermek için HTTP onay kutusunu işaretle.",.systemOrange)
                return
            }
            if let fetched, fetched.address==server.address,
               let model=picker.titleOfSelectedItem, models.contains(model) {
                try UnslothProfile.save(server:server,model:model,key:key)
                let readBack=try UnslothProfile.load()
                guard readBack.model==model && readBack.address==server.address else {
                    throw Problem("Kayıt doğrulanamadı. Anahtar Zinciri erişimini kontrol et.")
                }
                saved=true
                secret.stringValue=""
                secret.placeholderString="Anahtar Zinciri’ne kaydedildi"
                host.isEnabled=false
                secret.isEnabled=false
                consent.isEnabled=false
                picker.isEnabled=false
                cancel.isHidden=true
                primary.title="Tamam"
                message("Bağlantı kaydedildi. EVREN CLI artık seçtiğin modeli kullanabilir.",.systemGreen)
                return
            }
            busy(true)
            primary.title="Bağlanıyor…"
            message("Model listesi alınıyor…")
            lookup=Task { [weak self] in
                do {
                    let ids=try await api.models()
                    guard let self, !self.closing, !Task.isCancelled else {return}
                    self.lookup=nil
                    self.busy(false)
                    self.fetched=server
                    self.models=ids
                    self.picker.removeAllItems()
                    self.picker.addItems(withTitles:ids)
                    if let prior=self.prior,prior.address==server.address,ids.contains(prior.model) {
                        self.picker.selectItem(withTitle:prior.model)
                    }
                    self.picker.isEnabled=true
                    self.primary.title="Kaydet"
                    self.message("Sunucuya bağlanıldı. Model seçimini kontrol edip Kaydet’e bas.",.systemGreen)
                } catch {
                    guard let self, !self.closing, !Task.isCancelled else {return}
                    self.lookup=nil
                    self.busy(false)
                    self.primary.title="Tekrar dene"
                    self.showError(error)
                }
            }
        } catch {showError(error)}
    }
    private func showError(_ error:Error) {
        message((error as? Problem)?.errorDescription ?? "Bağlantı tamamlanamadı. Adresi ve sunucuyu kontrol et.",.systemRed)
    }
    @objc private func closePanel() {panel.close()}
    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
        closePanel()
        return .terminateCancel
    }
    func windowWillClose(_ notification:Notification) {
        closing=true
        lookup?.cancel()
        secret.stringValue=""
        NSApp.stop(nil)
    }
}

@MainActor
func runUnslothSetup(suggested:UnslothAddress?) -> Bool {
    let app=NSApplication.shared
    let controller=Setup(suggested:suggested)
    app.setActivationPolicy(.regular)
    app.delegate=controller
    app.run()
    return controller.saved
}
