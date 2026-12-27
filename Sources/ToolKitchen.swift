import Foundation
import Combine

/// Dedicated model destination. The kitchen never inherits a CLI, project,
/// profile, retrieval context, main-chat history or tool permission.
struct KitchenTarget:Hashable,Identifiable {
    let model:String
    let server:String
    let unsloth:Bool
    var id:String {SemanticText.key((unsloth ? "u":"l")+"|"+server+"|"+model)}
    var host:String {URLComponents(string:server)?.host ?? ""}
    var onMac:Bool {host=="127.0.0.1"}
    var label:String {(unsloth ? "Unsloth":"LM Studio")+" · "+model}
    init?(model:String,server:String,unsloth:Bool) {
        guard !model.isEmpty,model.utf8.count<=180,!model.hasPrefix("-"),
              model.rangeOfCharacter(from:.controlCharacters)==nil else {return nil}
        self.model=model
        self.unsloth=unsloth
        if unsloth {
            guard let url=URLComponents(string:server),let scheme=url.scheme,["http","https"].contains(scheme),
                  let host=url.host,let port=url.port,server=="\(scheme)://\(host):\(port)/v1",
                  let endpoint=try? Endpoint("\(host):\(port)"),endpoint.url.host==host else {return nil}
            self.server=server
        } else {
            guard let endpoint=try? Endpoint(server) else {return nil}
            self.server=endpoint.url.absoluteString
        }
    }
}

struct KitchenEntry:Identifiable,Codable,Equatable {
    var id=UUID()
    var date=Date()
    var body:String
    var user=false
    var toolID:UUID?
    var failed=false
    var automatic=false
    var target:String?
    var operation:String?
    var hintKey:String?
}

@MainActor final class ToolKitchen:ObservableObject {
    static var desktop:URL {
        FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("Yörünge/AracMutfagi",isDirectory:true)
    }
    private static let preference="local.yorunge.kitchen.automatic.v1"
    private weak var studio:Studio?
    private let store:CheckedDataFile?
    private let history:CheckedDataFile?
    private let defaults:UserDefaults?
    private var child:Child?
    private var work:Task<Void,Never>?
    private var deadline:Task<Void,Never>?
    private var ticket:UUID?
    private var diskProblem=false
    private var chatProblem=false
    private var recent=[String]()
    private var idle:Task<Void,Never>?
    private var checked=Set<UUID>()
    private var repairAttempts=Set<UUID>()
    private var suspended=false
    private var current:Job?
    private struct Job {
        let automatic:Bool
        let target:KitchenTarget
        let prompt:String
        let catalog:ToolCatalog
        let messages:[[String:String]]
        var repair=false
        var revising:FactoryRecipe?
        var original:FactoryRecipe?
        var began=false
        var result:String?
        var error:String?
        var draft:FactoryDraft?
        var selection:ToolRequest?
        var text:String?
    }

    @Published private(set) var automatic:Bool
    @Published private(set) var recipes=[FactoryRecipe]()
    @Published private(set) var log=[KitchenEntry]()
    @Published private(set) var phase=""
    @Published private(set) var background=false
    @Published private(set) var warning=""
    @Published private(set) var status=""
    @Published var draft=""
    @Published var preferred:KitchenTarget?
    var busy:Bool {!phase.isEmpty}
    var chat:[KitchenEntry] {log.filter{!$0.automatic}}
    var feed:[KitchenEntry] {log.filter{$0.automatic}}

    init(directory:URL?,defaults:UserDefaults?) {
        self.defaults=defaults
        automatic=directory != nil && (defaults?.object(forKey:Self.preference) as? Bool ?? true)
        store=directory.map{CheckedDataFile(directory:$0,name:"tools.json",maxBytes:32*1024*1024,localOnly:true)}
        history=directory.map{CheckedDataFile(directory:$0,name:"kitchen.json",maxBytes:8*1024*1024,localOnly:true)}
        do {
            if let bytes=try store?.load() {
                let saved=try JSONDecoder().decode([FactoryRecipe].self,from:bytes)
                for item in saved {try item.validate()}
                recipes=saved
            }
        } catch {lockStore()}
        do {
            if let bytes=try history?.load() {
                log=try JSONDecoder().decode([KitchenEntry].self,from:bytes)
            }
        } catch {
            chatProblem=true
            warning="Mutfak geçmişi okunamadı. Eski dosya korunuyor."
        }
    }
    func connect(_ owner:Studio) {
        studio=owner
        if owner.localTools.items.filter({$0.factory != nil}).count != recipes.count {lockStore()}
        scheduleMaintenance()
    }
    private func lockStore() {
        diskProblem=true
        automatic=false
        warning="Araç kaydı doğrulanamadı. Önceki araç dosyası korunuyor, yeni araç kaydı durduruldu."
    }
    var targets:[KitchenTarget] {
        guard let studio else {return []}
        var list=[KitchenTarget]()
        if !studio.settingUpUnsloth,let target=studio.unslothProfile,
           let local=KitchenTarget(model:target.model,server:target.address,unsloth:true) {list.append(local)}
        if studio.serverUp {
            list += studio.localModels.compactMap{KitchenTarget(model:$0,server:studio.thread.host,unsloth:false)}
        }
        return list
    }
    private var activeTarget:KitchenTarget? {
        guard let studio,studio.agentMode else {return nil}
        return targets.first{$0.unsloth==studio.isUnsloth && $0.model==studio.thread.model}
    }
    var target:KitchenTarget? {
        if let preferred {return targets.contains(preferred) ? preferred:nil}
        return activeTarget ?? targets.first
    }
    var discoveryTarget:KitchenTarget? {activeTarget}
    func setAutomatic(_ value:Bool) {
        guard !diskProblem else {return}
        if !value && background {stop()}
        automatic=value
        defaults?.set(value,forKey:Self.preference)
        scheduleMaintenance()
        studio?.objectWillChange.send()
    }

    private func saveHistory() {
        guard let history,!chatProblem else {return}
        guard let data=try? JSONEncoder().encode(log),history.save(data) else {
            chatProblem=true
            warning="Mutfak geçmişi diske kaydedilemedi. Önceki kayıt korunuyor."
            return
        }
    }
    private func append(_ entry:KitchenEntry) {
        log.append(entry)
        if log.count>240 {log.removeFirst(log.count-240)}
        saveHistory()
    }
    func clearChat() {
        guard !busy else {return}
        log.removeAll{!$0.automatic}
        draft=""
        saveHistory()
    }
    private func commit(_ next:[FactoryRecipe]) throws {
        guard !diskProblem,let store,let data=try? JSONEncoder().encode(next),store.save(data) else {
            throw Problem("Yerel araç dosyasına yazılamadı. Önceki kayıt korundu.")
        }
        recipes=next
    }
    private func update(_ item:FactoryRecipe,previous:FactoryRecipe) throws -> LocalTool {
        guard let studio,let i=recipes.firstIndex(of:previous) else {throw Problem("Kayıt değişti. Güncelleme iptal edildi.")}
        var next=studio.localTools,saved=recipes
        let tool=try next.updateFactory(item,replacing:previous)
        saved[i]=item
        try commit(saved)
        studio.localTools=next
        return tool
    }

    // A finite, low-priority pass over outdated local recipes. It has no
    // model destination. Foreground work can interrupt it between any tests.
    private func scheduleMaintenance() {
        idle?.cancel()
        guard automatic,!suspended,!diskProblem,!busy else {return}
        let next=recipes.first(where:{!checked.contains($0.id) && ToolMaintenance.due($0)})
        let broken=recipes.first(where:{$0.audit?.issue != nil && !repairAttempts.contains($0.id)})
        guard next != nil || broken != nil && activeTarget != nil && studio?.needsConsent==false else {return}
        idle=Task { [weak self] in
            do {try await Task.sleep(for:.seconds(4))} catch {return}
            guard let self,let studio=self.studio,!self.busy,self.automatic else {return}
            if studio.active || studio.showConsent {
                self.scheduleMaintenance()
            } else if let next {self.inspect(next,automatically:true)}
            else if let broken,studio.ready,!studio.needsConsent,let target=self.activeTarget,self.recipes.contains(broken) {
                // Do not send the stored source, tests or real user values.
                let hint="Mevcut yerel araç bağımsız denetimi geçemedi. Sınır değerlerini ve girdi denetimini iyileştir."
                let menu=ToolMaintenance.catalog(ToolCatalog(entries:[studio.localTools.calculator]),
                    revising:broken,tools:studio.localTools)
                self.repairAttempts.insert(broken.id)
                self.launch(Job(automatic:true,target:target,prompt:hint,catalog:menu,
                    messages:[["role":"user","content":hint]],revising:broken))
            }
        }
    }
    func inspect(_ item:FactoryRecipe,automatically:Bool=false) {
        guard let studio,!studio.active,!busy,!diskProblem,recipes.contains(item) else {return}
        idle?.cancel()
        let id=UUID()
        ticket=id
        phase=item.name+" · Yerel denetim"
        background=automatically
        status=""
        work=Task(priority:.utility) { [weak self] in
            var verified:FactoryRecipe
            do {verified=try await ToolMaintenance.check(item)}
            catch {
                guard !Task.isCancelled else {return}
                verified=item
                verified.audit = .init(passed:0,repaired:false,issue:"Denetim başarısız. Önceki sürüm korundu.")
            }
            guard let self,self.ticket==id,!Task.isCancelled else {return}
            guard !studio.active else {self.finish();return}
            self.checked.insert(item.id)
            do {
                _=try self.update(verified,previous:item)
                let repaired=verified.code != item.code,failed=verified.audit?.issue != nil
                self.status=item.name+" · "+(verified.audit?.issue ?? verified.testLabel)
                self.append(KitchenEntry(body:self.status,toolID:item.id,failed:failed,automatic:true,
                    operation:repaired ? "Yerel düzeltme":"Yerel denetim"))
            } catch {self.status=error.localizedDescription}
            self.finish()
        }
    }
    func shutdown() {
        suspended=true
        idle?.cancel()
        stop()
    }
    func remove(_ item:LocalTool)->Bool {
        guard let studio,!studio.active,!busy,item.factory != nil,studio.localTools.items.contains(item) else {return false}
        do {
            try commit(recipes.filter{$0.id != item.id})
            studio.localTools.remove(item.id)
            return true
        } catch {warning=error.localizedDescription;return false}
    }

    /// Extract at most a handful of task words from a completed, consented
    /// user request. Never use generated answers, paths or pasted documents.
    static func hint(for prompt:String)->String? {
        guard (12...2048).contains(prompt.utf8.count),SkillReviewer.safe(prompt),
              !prompt.contains(where:\.isNewline),
              prompt.range(of:#"[\\/@=\x60{}<>\"“”]|[a-zA-Z0-9_-]+\.[a-zA-Z]{2,9}\b"#,options:.regularExpression)==nil else {return nil}
        let folded=ChatProject.nameKey(prompt)
        guard folded.range(of:#"\b(?:gizli|ozel|parola\w*|sifre\w*|kimlik\w*|adres\w*|hesabim\w*|internet\w*|web|arama|indir|yukle|terminal|kodumu|onay\w*|yapma|uretme|istemiyorum|gonderme|ekleme|duzeltme|degistirme|guncelleme|gelistirme)\b"#,options:.regularExpression)==nil,
              ToolMaintenance.requested(prompt) || folded.range(of:#"(?:hesap|olc|cevir|donustur|karsilastir|kiyas|ayikla|temizle|ayir|birlestir|grup|bolustur|duzenle|siral|sayac|sirala|filtre|analiz|tahmin|uygula|planla|maliyet|verim|oran|olasilik|ihtimal|istatistik|sure|fark|toplam|zaman|tekrar|arac|formul|kac |ne kadar|convert|calculate|compare|extract|format|count|split|merge)"#,options:.regularExpression) != nil else {return nil}
        let skip:Set<String>=["abi","aga","bana","ben","biz","bizim","su","bunu","icin","olan","lazim","bir","veya","daha","kadar","olur","benim","sana","yapar","misin","gibi","gerek","hadi","sence","bunu","yap","istiyorum","lutfen","olacak","bul","ver","var","merhaba","tamam","kendi","her","simdi","ama","ayni","yine"]
        var seen=Set<String>(),words=[String]()
        for token in prompt.split(whereSeparator:{!$0.isLetter && !$0.isNumber}) {
            guard (3...24).contains(token.count),token.allSatisfy(\.isLetter) else {continue}
            let key=ChatProject.nameKey(String(token))
            guard !skip.contains(key),seen.insert(key).inserted else {continue}
            if token.first?.isUppercase==true && !["json","csv","fps","ram","vram","gguf","usd","eur","kdv","dps","zeny","kutu","film","yakit","toplam","video","sure","metin","stok","kar","maliyet","fiyat","oran","vergi","indirim","dosya","oyun"].contains(key) {continue}
            words.append(token.lowercased(with:Locale(identifier:"tr_TR")))
            if words.count==16 {break}
        }
        guard words.count>=2 else {return nil}
        return words.joined(separator:" · ")
    }

    func observe(_ prompt:String,ranked:[UUID]=[]) {
        scheduleMaintenance()
        guard automatic,!busy,let studio,!studio.active,!studio.needsConsent,
              let target=activeTarget,let hint=Self.hint(for:prompt) else {return}
        let key=ToolIdentity.hintKey(hint),registry=studio.localTools.registered
        guard !recent.contains(key),!recipes.contains(where:{$0.origins?.contains(key)==true}),
              !feed.contains(where:{$0.hintKey==key && Date().timeIntervalSince($0.date)<86400}) else {return}
        let named=ToolMaintenance.named(prompt,in:registry)
        let known=ToolIdentity.matches(prompt,items:registry) ?? ToolIdentity.matches(hint,items:registry)
        let revising=ToolMaintenance.requested(prompt) ? (named ?? known)?.factory:nil
        if revising==nil,let match=known ?? named {
            status=match.name+" zaten kayıtlı. Yeni araç üretilmedi."
            return
        }
        background=true
        phase="Keşif sırası bekleniyor"
        let id=UUID()
        ticket=id
        work=Task { [weak self] in
            do {try await Task.sleep(for:.milliseconds(1500))} catch {return}
            guard let self,self.ticket==id else {return}
            guard self.automatic,!studio.active,!studio.needsConsent,self.activeTarget==target else {self.finish();return}
            guard revising.map(self.recipes.contains) ?? true else {self.finish();return}
            let menu=ToolAgent.catalog(hint,tools:studio.localTools,ranked:ranked)
            self.launch(Job(automatic:true,target:target,prompt:hint,
                catalog:ToolMaintenance.catalog(menu,revising:revising,tools:studio.localTools),
                messages:[["role":"user","content":hint]],revising:revising))
        }
    }

    func prioritizeMain() {if background {stop()}}
    func send(approved:KitchenTarget?=nil) {
        if background {stop()}
        guard let studio,!busy else {return}
        let text=draft.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty else {return}
        guard text.utf8.count<=8192 else {status="İleti en fazla 8 KiB olabilir.";return}
        if let request=ToolRequest.match(text,tools:studio.localTools) {
            studio.toolAgent.record(request,reason:"Doğrudan eşleşme")
            studio.toolRequest=request
            draft=""
            status="Yerel araç açıldı."
            return
        }
        let existing=ToolIdentity.matches(text,items:studio.localTools.items)
        let revising=ToolMaintenance.requested(text) ? (ToolMaintenance.named(text,in:studio.localTools.items) ?? existing)?.factory:nil
        if revising==nil,let item=existing,!text.contains(where:\.isNumber) {
            draft=""
            status=item.name+" zaten kayıtlı. Yeni araç üretilmedi."
            studio.toolRequest=ToolRequest(.run(item,"",nil))
            return
        }
        guard let destination=target else {status="Yerel bir model seç.";return}
        guard destination.onMac || approved==destination else {status="Bu özel ağ bağlantısını doğrula.";return}
        guard !studio.active else {status="Ana görev bitince tekrar gönder.";return}
        let messages=chat.suffix(12).filter{$0.target==destination.id && !$0.failed}.map{
            ["role":$0.user ? "user":"assistant","content":$0.body]
        } + [["role":"user","content":text]]
        append(KitchenEntry(body:text,user:true,target:destination.id))
        draft=""
        let id=UUID(),tools=studio.localTools
        ticket=id
        phase="Araç Ajanı eşleştiriyor"
        work=Task { [weak self] in
            let ranking=await studio.toolAgent.rank(text,tools:tools)
            guard let self,self.ticket==id,!Task.isCancelled else {return}
            guard self.target==destination,!studio.active,studio.localTools.items==tools.items else {
                self.status="Bağlantı veya katalog değişti. İstek gönderilmedi.";self.finish();return
            }
            if let request=ToolAgent.direct(text,ranking:ranking,tools:tools),case .run(let item,_,_)=request.destination {
                studio.toolAgent.record(request,reason:"BGE-M3 ve komut kalıbı")
                studio.toolRequest=request
                self.append(KitchenEntry(body:"Yerel araç açıldı.",toolID:item.id,target:destination.id))
                self.finish()
                return
            }
            let menu=ToolAgent.catalog(text,tools:tools,ranked:ranking.ids)
            self.launch(Job(automatic:false,target:destination,prompt:text,
                catalog:ToolMaintenance.catalog(menu,revising:revising,tools:tools),messages:messages,revising:revising))
        }
    }

    private func launch(_ job:Job) {
        guard let exe=Bundle.main.url(forAuxiliaryExecutable:"yorunge-local"),
              (try? exe.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink)==false else {
            current=job;fail("Yerel model yardımcısı bulunamadı.");return
        }
        let id=UUID()
        ticket=id
        current=job
        background=job.automatic
        phase=job.repair ? "Düzeltme deneniyor":job.revising != nil ? "Mevcut araç geliştiriliyor":job.automatic ? "Araç ihtiyacı araştırılıyor":"Mutfak düşünüyor"
        status=""
        let worker=Child(executable:exe,args:["--interactive"],dir:URL(fileURLWithPath:"/",isDirectory:true))
        worker.process.environment=["PATH":"/usr/bin:/bin","LANG":"en_US.UTF-8"]
        var body:[String:Any]=["agent":true,"toolFactory":true,"toolDiscovery":job.automatic,
            "model":job.target.model,"server":job.target.server,"provider":job.target.unsloth ? "unsloth":"lmstudio",
            "messages":job.messages,"localTools":job.catalog.wire]
        if let previous=job.revising {
            guard job.catalog.entries.dropFirst().first?.factory==previous else {fail("Güncellenecek araç değişti.");return}
            body["toolUpgrade"]="t2"
        }
        child=worker
        do {
            try worker.start(data:JSONSerialization.data(withJSONObject:body),line:{ [weak self] line in
                DispatchQueue.main.async {self?.consume(line,id:id)}
            },done:{ [weak self] code in
                DispatchQueue.main.async {self?.ended(code,id:id)}
            })
        } catch {fail("Yerel model yardımcısı başlatılamadı.");return}
        deadline=Task { [weak self] in
            do {try await Task.sleep(for:.seconds(240))} catch {return}
            if self?.ticket==id {self?.fail("Yerel model zamanında yanıt vermedi.")}
        }
    }

    private func consume(_ line:String,id:UUID) {
        guard id==ticket,var job=current,let studio else {return}
        let invalid="Mutfak yanıtı doğrulanamadı."
        guard line.utf8.count<=131072,job.result==nil,job.error==nil,
              let row=try? JSONSerialization.jsonObject(with:Data(line.utf8)) as? [String:Any],
              let type=row["type"] as? String else {fail(invalid);return}
        switch type {
        case "request":
            guard !job.began,row["turn"] as? Int==1 else {fail(invalid);return}
            job.began=true
        case "thinking":break
        case "text","local_factory","local_tool":
            guard job.began,job.draft==nil,job.text==nil,job.selection==nil else {fail(invalid);return}
            if type=="text",let text=row["text"] as? String,text.utf8.count<=16384,
               !text.isEmpty,(!job.automatic || text=="YOK") {job.text=text}
            else if type=="local_factory",let draft=try? FactoryDraft(event:row),!job.automatic || draft.input.isEmpty {
                job.draft=draft
                phase="Araç taslağı alındı"
            } else if type=="local_tool",!job.automatic,
                      let request=job.catalog.selection(row,current:studio.localTools) {job.selection=request}
            else {fail(invalid);return}
        case "result":
            if row["is_error"] as? Bool==true {
                let rejected=(row["error"] as? String)=="Yerel araç taslağı doğrulanamadı."
                job.error=rejected ? "Araç tanımı veya örneklerin biçimi geçersiz.":"Yerel model geçerli bir yanıt üretemedi. Bağlantıyı ve araç desteğini kontrol et."
            } else {
                guard job.began,let result=row["result"] as? String,!result.isEmpty,
                      row["agents"] as? Int==0,row["tool_calls"] as? Int==(job.text==nil ? 1:0),
                      job.text==result || (job.text==nil && (job.draft != nil || job.selection != nil))
                else {fail(invalid);return}
                job.result=result
            }
        default:fail(invalid);return
        }
        current=job
    }

    private func stillValid(_ job:Job)->Bool {
        guard let studio,targets.contains(job.target),!studio.active,
              job.catalog.entries.allSatisfy(studio.localTools.items.contains) else {return false}
        if job.automatic {return automatic && activeTarget==job.target && !studio.needsConsent}
        return target==job.target
    }
    private func ended(_ code:Int32,id:UUID) {
        guard ticket==id,let studio,let job=current else {return}
        child=nil
        deadline?.cancel()
        guard code==0,job.result != nil,job.error==nil else {
            if job.error=="Araç tanımı veya örneklerin biçimi geçersiz.",job.began,job.draft==nil,job.selection==nil {
                retry(job,reason:"Zorunlu alanları ve karakter sınırlarını kontrol et. Tüm değerler metin olmalı.")
            } else {fail(job.error ?? "Yerel model tamamlanmadan durdu.")}
            return
        }
        guard stillValid(job) else {fail("Bağlantı veya katalog değişti. İşlem durdu.");return}
        if let selection=job.selection,case .run(let tool,_,_)=selection.destination {
            studio.toolAgent.record(selection,reason:"Mutfak modeli seçti")
            append(KitchenEntry(body:"Kütüphanede uygun bir araç buldum.",toolID:tool.id,target:job.target.id))
            studio.toolRequest=selection
            finish()
        } else if let text=job.text {
            if job.automatic {status="Yeni bir araç gerekmedi.";remember(job)}
            else {append(KitchenEntry(body:text,target:job.target.id))}
            finish()
        } else if let draft=job.draft {
            produce(draft,job:job,id:id)
        } else {fail("Araç taslağı alınamadı.")}
    }

    // Send only the task, tool identity and a bounded, application-owned
    // diagnostic back to the previously approved local target.
    private func retry(_ job:Job,reason:String,original:FactoryRecipe?=nil) {
        guard !job.repair,stillValid(job) else {fail(reason+" Önceki kayıtlar korundu, araç eklenmedi.");return}
        var messages=job.messages
        let outline=(job.revising ?? original).map{ " Aynı ad ve alan sırasını koru. "+$0.name+" · "+$0.labels.joined(separator:"|")} ?? ""
        messages[messages.count-1]["content"]=job.prompt+"\nÖnceki taslak testi geçemedi. "+reason+outline +
            " Aynı ihtiyacı daha basit kod ve iki doğrulanabilir kurmaca örnekle çöz. Beklenen sonuçları koda uydurma. Yalnızca tek bir araç taslağı döndür."
        var retry=Job(automatic:job.automatic,target:job.target,prompt:job.prompt,catalog:job.catalog,messages:messages)
        retry.repair=true
        retry.revising=job.revising
        retry.original=original
        launch(retry)
    }

    private func reuse(_ item:LocalTool,job:Job) {
        status=item.name+" zaten kayıtlı. İkinci kopya oluşturulmadı."
        let visible=studio?.localTools.items.contains(item)==true
        if job.automatic {remember(job)}
        append(KitchenEntry(body:status,toolID:visible ? item.id:nil,automatic:job.automatic,target:job.target.id,
                            operation:"Mevcut araç",hintKey:job.automatic ? ToolIdentity.hintKey(job.prompt):nil))
        // Never assign arguments from a proposed duplicate to a different
        // schema. Open the original without any arguments in manual mode.
        if !job.automatic,visible {studio?.toolRequest=ToolRequest(.run(item,"",nil))}
        finish()
    }

    private func produce(_ draft:FactoryDraft,job:Job,id:UUID) {
        guard let studio else {finish();return}
        let recipe=draft.recipe
        do {
            guard SkillReviewer.safe(recipe.name+" "+recipe.summary+" "+recipe.labels.joined(separator:" ")),
                  MemoryPrivacy.eligible(recipe.code),recipe.tests.allSatisfy({MemoryPrivacy.eligible($0.input) && MemoryPrivacy.eligible($0.expected)})
            else {throw FactoryRecipe.malformed}
            if let match=ToolIdentity.equivalent(recipe,items:studio.localTools.registered.filter{$0.id != job.revising?.id}) {
                if job.revising != nil {fail("Öneri başka bir kayıtla çakışıyor. Eski sürüm korundu.")}
                else {reuse(match,job:job)}
                return
            }
            if job.revising==nil {
                var probe=studio.localTools
                try probe.addFactory(recipe)
            }
        } catch {fail(error.localizedDescription);return}
        phase=recipe.name+" · Örnekler ve sınır değerleri deneniyor"
        work=Task { [weak self] in
            var verified:FactoryRecipe
            do {
                verified=try await ToolMaintenance.check(recipe,previous:job.revising,original:job.original,input:draft.input)
            } catch {
                guard let self,self.ticket==id,!Task.isCancelled else {return}
                let reason=(error as? Problem)?.errorDescription ?? "Yerel denetim tamamlanamadı."
                self.retry(job,reason:reason,original:recipe)
                return
            }
            guard let self,self.ticket==id,!Task.isCancelled else {return}
            guard self.stillValid(job) else {self.fail("Bağlantı veya katalog değişti. Kayıt durdu.");return}
            let key=ToolIdentity.hintKey(job.prompt)
            if job.automatic {verified.origins=Array(((verified.origins ?? [])+[key]).suffix(64))}
            do {
                let item:LocalTool
                let operation:String
                if let previous=job.revising {
                    guard verified.code != previous.code || verified.allTests.count>previous.allTests.count else {
                        guard let old=studio.localTools.items.first(where:{$0.factory==previous}) else {self.finish();return}
                        self.reuse(old,job:job)
                        return
                    }
                    item=try self.update(verified,previous:previous)
                    operation="Araç güncellendi"
                } else {
                    var next=studio.localTools
                    if let known=ToolIdentity.equivalent(verified,items:next.registered) {
                        self.reuse(known,job:job)
                        return
                    }
                    item=try next.addFactory(verified)
                    try self.commit(self.recipes+[verified])
                    studio.localTools=next
                    operation=verified.audit?.repaired==true ? "Düzeltilip eklendi":"Yeni araç"
                }
                self.status=operation+" · "+item.name+" · "+verified.testLabel
                self.append(KitchenEntry(body:item.factory?.summary ?? item.purpose,toolID:item.id,
                    automatic:job.automatic,target:job.target.id,operation:operation,hintKey:job.automatic ? key:nil))
                if job.automatic {self.remember(job)}
                else {studio.toolRequest=ToolRequest(.run(item,draft.input,nil))}
                self.finish()
            } catch {self.fail(error.localizedDescription)}
        }
    }

    private func remember(_ job:Job) {
        recent=Array((recent+[ToolIdentity.hintKey(job.prompt)]).suffix(96))
    }
    private func fail(_ message:String) {
        status=message
        if let job=current {
            append(KitchenEntry(body:message,failed:true,automatic:job.automatic,target:job.target.id))
        }
        finish()
    }
    func stop() {
        if busy {status="İşlem durduruldu."}
        finish()
    }
    private func finish() {
        ticket=nil
        current=nil
        deadline?.cancel()
        deadline=nil
        work?.cancel()
        work=nil
        child?.stop()
        child=nil
        phase=""
        background=false
        scheduleMaintenance()
    }
}
