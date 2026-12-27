import Foundation
import Combine
import CryptoKit

private struct SkillTarget:Codable, Sendable {
    var parent:URL?
    var binding:Data?
    var directory:URL? {parent?.appendingPathComponent("Yorunge-Beceriler",isDirectory:true)}

    var valid:Bool {
        guard let parent else {return binding == nil}
        return parent.isFileURL && parent.host?.isEmpty != false && parent.user == nil && parent.password == nil &&
            parent.query == nil && parent.fragment == nil && parent.path.hasPrefix("/") &&
            !parent.path.utf8.contains(0) && (binding == nil || binding?.count == 32)
    }
}

/// Local authentication material never travels with a library. Ciphertext is
/// additionally pinned to its location and a private local commit receipt.
private final class SkillFile: @unchecked Sendable {
    private enum Failure:Error {case invalid}
    static let limit = 2 * 1024 * 1024
    private let dataFile:CheckedDataFile
    private let receipt:CheckedDataFile
    private let key:SymmetricKey
    private let scope:Data
    private var previous:Data?
    private var broken=false
    var binding:Data? {dataFile.binding}

    private struct Commit:Codable {
        let current:Data?
        let pending:Data?
    }

    static func identity(_ directory:URL,create:Bool) throws -> SymmetricKey {
        let secret=CheckedDataFile(directory:directory,name:".skill-key",maxBytes:32,localOnly:true)
        if let bytes=try secret.load() {
            guard bytes.count==32 else {throw Failure.invalid}
            return SymmetricKey(data:bytes)
        }
        let local=CheckedDataFile(directory:directory,name:"skills.yorunge",maxBytes:limit+28,localOnly:true)
        guard create, try local.load()==nil else {throw Failure.invalid}
        let key=SymmetricKey(size:.bits256)
        guard secret.save(key.withUnsafeBytes{Data($0)}) else {throw Failure.invalid}
        return key
    }

    init(local:URL,target:SkillTarget,key:SymmetricKey) {
        self.key=key
        let custom=target.parent != nil
        let id=key.withUnsafeBytes{SHA256.hash(data:Data($0)).prefix(16).map{String(format:"%02x",$0)}.joined()}
        let scopeName=target.directory?.path.precomposedStringWithCanonicalMapping ?? "local"
        scope=Data(("yorunge.skills.v1\u{0}"+scopeName).utf8)
        let index=SHA256.hash(data:scope).prefix(16).map{String(format:"%02x",$0)}.joined()
        dataFile=CheckedDataFile(directory:target.directory ?? local,name:custom ? id+".yorunge" : "skills.yorunge",
                                 maxBytes:Self.limit+28,custom:custom,binding:target.binding,localOnly:!custom)
        receipt=CheckedDataFile(directory:local,name:".commit-"+index,maxBytes:1024,localOnly:true)
    }

    private var context:Data {scope + (binding ?? Data())}

    func open(custom:Bool,creating:Bool) throws -> Data? {
        let encrypted=try dataFile.load()
        let checkpoint=try receipt.load().map {try JSONDecoder().decode(Commit.self,from:$0)}
        guard let encrypted else {
            guard checkpoint?.current==nil else {throw Failure.invalid}
            // A new custom location needs an authenticated empty sentinel.
            // A reconnected share must already contain its original file.
            if custom {
                guard creating, binding != nil, save(Data()) else {throw Failure.invalid}
            }
            return nil
        }
        let digest=Data(SHA256.hash(data:encrypted))
        guard digest==checkpoint?.current || digest==checkpoint?.pending else {throw Failure.invalid}
        let box=try AES.GCM.SealedBox(combined:encrypted)
        let decoded=try AES.GCM.open(box,using:key,authenticating:context)
        if checkpoint?.pending != nil {
            guard receipt.save(try JSONEncoder().encode(Commit(current:digest,pending:nil))) else {throw Failure.invalid}
        }
        previous=digest
        return decoded.isEmpty ? nil : decoded
    }

    /// The two-phase receipt permits recovery on either side of an atomic
    /// rename, while preventing a share from restoring older approved skills.
    func save(_ data:Data) -> Bool {
        guard !broken, data.count<=Self.limit else {return false}
        broken=true
        do {
            guard let sealed=try AES.GCM.seal(data,using:key,authenticating:context).combined else {return false}
            let digest=Data(SHA256.hash(data:sealed))
            let prepare=try JSONEncoder().encode(Commit(current:previous,pending:digest))
            let complete=try JSONEncoder().encode(Commit(current:digest,pending:nil))
            guard receipt.save(prepare), dataFile.save(sealed), receipt.save(complete) else {return false}
            previous=digest
            broken=false
            return true
        } catch {return false}
    }
}

@MainActor final class SkillStorage: ObservableObject {
    @Published private(set) var directory:URL?
    @Published private(set) var isCustom=false
    @Published private(set) var busy=false
    @Published private(set) var issue=""
    private(set) var generation=UUID()
    var onLoad:((Data?)->Void)?

    static var desktop:SkillStorage {
        let support=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        return SkillStorage(directory:support.appendingPathComponent("Yörünge/Beceriler",isDirectory:true),defaults:.standard)
    }

    private static let preference="local.yorunge.skills.target.v1"
    private let local:URL?
    private let defaults:UserDefaults?
    private let remote=DispatchQueue(label:"local.yorunge.skills.custom",qos:.utility)
    private var target=SkillTarget()
    private var file:SkillFile?
    private var key:SymmetricKey?
    private var started=false
    private var memory:Data?
    private var serial=0
    private var writes=0
    private var buffered:Data?

    init(directory:URL?=nil,defaults:UserDefaults?=nil) {
        local=directory
        self.defaults=defaults
        self.directory=directory
    }

    func start() {
        guard !started else {return}
        started=true
        if let setting=defaults?.object(forKey:Self.preference) {
            guard let data=setting as? Data,
                  let saved=try? JSONDecoder().decode(SkillTarget.self,from:data),saved.valid else {
                fail("Beceri klasörü ayarı okunamadı. Konumu yeniden seç.")
                return
            }
            target=saved
        }
        open(target,choosing:false)
    }

    func selectFolder(_ parent:URL) {open(SkillTarget(parent:parent),choosing:true)}
    func useDefaultFolder() {open(SkillTarget(),choosing:true)}
    func retry() {open(target,choosing:false)}

    private func remember() {
        if let data=try? JSONEncoder().encode(target) {defaults?.set(data,forKey:Self.preference)}
    }

    private func invalidate() {
        generation=UUID()
        serial+=1
        writes=0
        file=nil
        buffered=nil
    }

    private func fail(_ reason:String) {
        invalidate()
        issue=reason
        busy=false
        onLoad?(nil)
    }

    private func open(_ next:SkillTarget,choosing:Bool) {
        guard started, !busy else {return}
        flush()
        invalidate()
        issue=""
        guard next.valid else {fail("Geçerli bir yerel klasör veya bağlı paylaşım seç.");return}
        target=next
        isCustom=next.parent != nil
        directory=next.directory ?? local
        guard let local else {
            if isCustom {fail("Klasör seçmek için yerel beceri deposu gerekli.")}
            else {onLoad?(memory)}
            return
        }
        do {
            if key==nil {key=try SkillFile.identity(local,create:defaults?.object(forKey:Self.preference)==nil)}
            guard let key else {throw CheckedDataFile.Failure.unsafe}
            let destination=SkillFile(local:local,target:next,key:key)
            if choosing {remember()}
            if !isCustom {
                let data=try destination.open(custom:false,creating:false)
                file=destination
                remember()
                onLoad?(data)
                return
            }
            guard choosing || next.binding != nil else {
                fail("Bu paylaşımın kimliği henüz doğrulanmadı. Klasörü yeniden seç.")
                return
            }
            busy=true
            onLoad?(nil)
            let ticket=generation
            deadline()
            remote.async { [weak self] in
                let result=Result {try destination.open(custom:true,creating:choosing)}
                Task { @MainActor [weak self] in
                    guard let self, ticket==self.generation else {return}
                    guard case .success(let data)=result,let binding=destination.binding else {
                        self.fail("Beceri klasörü açılamadı veya kayıt doğrulanamadı. Bağlantıyı ve izinleri kontrol et.")
                        return
                    }
                    self.target.binding=binding
                    self.file=destination
                    self.remember()
                    self.busy=false
                    self.onLoad?(data)
                }
            }
        } catch {fail("Yerel beceri kaydı doğrulanamadı. Dosyalar korundu.")}
    }

    private func deadline() {
        serial+=1
        let ticket=serial
        Task { @MainActor [weak self] in
            try? await Task.sleep(for:.seconds(12))
            guard let self,self.serial==ticket,self.busy || self.writes>0 else {return}
            self.fail("Beceri klasörü yanıt vermedi. Son işlem doğrulanamadı. Bağlantıyı kontrol et.")
        }
    }

    func save(_ data:Data) {
        guard started,!busy,issue.isEmpty else {return}
        guard !data.isEmpty,data.count<=SkillFile.limit else {
            fail("Beceri kaydı boş veya 2 MiB sınırını aştı.")
            return
        }
        guard file != nil else {
            if local==nil && !isCustom {memory=data}
            return
        }
        buffered=data
        if writes==0 {flush()}
    }

    /// Keep only the newest snapshot while a slow share is writing. Explicit
    /// flush drains that buffer before a folder switch without waiting for SMB.
    func flush() {
        guard let data=buffered,let file,!busy,issue.isEmpty else {return}
        buffered=nil
        let error="Beceriler kaydedilemedi. Klasör değişmiş veya bağlantı kesilmiş olabilir."
        if !isCustom {
            if !file.save(data) {fail(error)}
            return
        }
        let ticket=generation
        if writes==0 {deadline()}
        writes+=1
        remote.async { [weak self] in
            let success=file.save(data)
            Task { @MainActor [weak self] in
                guard let self,ticket==self.generation else {return}
                self.writes-=1
                if !success {self.fail(error)}
                else if self.writes==0 {self.flush()}
            }
        }
    }

    func finishPendingWrites() {
        flush()
        let done=DispatchSemaphore(value:0)
        remote.async {done.signal()}
        _=done.wait(timeout:.now() + .milliseconds(700))
    }
}
