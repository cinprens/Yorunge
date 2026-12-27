import Foundation

enum CLIAction:String {
    case check, install, verify, restore
    var progress:String {
        switch self {
        case .check: return "Yeni sürüm aranıyor…"
        case .install: return "Paket ve Yörünge uyumu denetleniyor…"
        case .verify: return "CLI bağlantısı sınanıyor…"
        case .restore: return "Önceki sürüm doğrulanıyor…"
        }
    }
}

struct CLIReport:Codable {
    var ok:Bool
    var present:Bool?
    var current:String?
    var fingerprint:String?
    var previous:String?
    var latest:String?
    var digest:String?
    var available:Bool?
    var error:String?
}

struct CLIUpdates {
    private struct Cache:Codable {
        var checked:Date?
        var release:CLIReport?
    }
    private static let key = "evren.updates.v1"
    private let defaults:UserDefaults?
    private var cache:Cache
    private(set) var installed:CLIReport?
    private(set) var running:CLIAction?
    private(set) var issue = ""
    private(set) var success = ""
    init(_ defaults:UserDefaults? = nil) {
        self.defaults=defaults
        cache=defaults?.data(forKey:Self.key).flatMap {try? JSONDecoder().decode(Cache.self,from:$0)} ?? Cache()
    }
    var lastCheck:Date? {cache.checked}
    var latest:String {cache.release?.latest ?? ""}
    var current:String {installed?.current ?? ""}
    var previous:String {installed?.previous ?? ""}
    var pending:Bool {
        guard let report=cache.release, !current.isEmpty, report.current == current,
              report.fingerprint == installed?.fingerprint else {return false}
        return report.available == true && !latest.isEmpty && report.digest?.count == 64
    }
    var unverified:Bool {installed?.present == true && current.isEmpty}
    var busy:Bool {running != nil}
    var blocking:Bool {busy && running != .check}
    private func persist() {
        if let data=try? JSONEncoder().encode(cache) {defaults?.set(data,forKey:Self.key)}
    }
    mutating func observe(_ report:CLIReport) {
        if report.ok {
            if let info=cache.release, info.fingerprint != report.fingerprint {
                cache.release=nil;cache.checked=nil
                persist()
            }
            installed=report
        } else {
            installed=nil
            issue=report.error ?? "Kurulu CLI denetlenemedi."
        }
    }
    mutating func begin(_ action:CLIAction)->[String]? {
        guard !busy else {return nil}
        var args=[action.rawValue]
        if action != .check {
            guard let binary=installed?.fingerprint, binary.count==64 else {return nil}
            args.append(binary)
            if action == .install {
                guard pending,let digest=cache.release?.digest else {return nil}
                args += [latest,digest]
            } else if action == .restore {
                guard !previous.isEmpty else {return nil}
                args.append(previous)
            }
        }
        issue="";success="";running=action
        return args
    }
    mutating func finish(_ report:CLIReport,now:Date=Date()) {
        guard let action=running else {return}
        running=nil
        guard report.ok else {
            issue=report.error ?? "İşlem tamamlanamadı. Tekrar dene."
            return
        }
        observe(report)
        if report.latest != nil {
            cache.release=report
            cache.checked=now
            persist()
        }
        switch action {
        case .check: break
        case .install: success="EVREN CLI güncellendi. Yörünge bağlantısı doğrulandı."
        case .verify: success="Model listesi, plan modu ve yanıt akışı doğrulandı."
        case .restore: success="Önceki sürüme dönüldü. Yörünge bağlantısı doğrulandı."
        }
    }
}

extension Studio {
    func updateCLI(_ action:CLIAction) async {
        guard !active, !settingUpUnsloth, let args=updates.begin(action) else {return}
        let report=await cliHelper(args)
        let changed = report.ok && report.fingerprint != updates.installed?.fingerprint
        updates.finish(report)
        if action != .check || changed {
            await checkCLI()
        }
    }
}
