import Foundation
import Combine
import CryptoKit
import Darwin

/// Preferences stay on this Mac. A random name keeps different local users'
/// measurements separate when they choose the same mounted network folder.
private struct PerformanceTarget: Codable, Sendable {
    var profile = UUID()
    var parent: URL?
    var binding: Data?
}

/// Independent of the message archive. Only the closed measurement schema is
/// ever handed to the writer. A nil directory is for isolated, in-memory use.
@MainActor final class PerformanceStore: ObservableObject {
    nonisolated static let limit = 500
    nonisolated static let retention: TimeInterval = 30 * 86400
    private(set) var generation = UUID()
    @Published private(set) var enabled = false
    @Published private(set) var samples = [PerformanceSample]()
    @Published private(set) var issue = ""
    @Published private(set) var needsSetup = false
    @Published private(set) var busy = false
    @Published private(set) var directory: URL?
    @Published private(set) var isCustom = false
    var canClear: Bool {
        !busy && !needsSetup && (!samples.isEmpty || (!issue.isEmpty && file != nil))
    }

    private static let selection = "local.yorunge.performance.target.v1"
    private let defaults: UserDefaults?
    private let local: URL?
    private var target = PerformanceTarget()
    private var file: PerformanceFile?
    private let writes = DispatchQueue(label:"local.yorunge.metrics", qos:.utility)
    private let customWrites = DispatchQueue(label:"local.yorunge.metrics.custom", qos:.utility)
    private var revision = 0
    private var scheduled = false
    private var dirty = false

    static var desktop: PerformanceStore {
        let support = FileManager.default.urls(for:.applicationSupportDirectory, in:.userDomainMask)[0]
        return PerformanceStore(directory:support.appendingPathComponent("Yörünge/Performans", isDirectory:true),
                                defaults:.standard)
    }

    init(directory: URL? = nil, defaults: UserDefaults? = nil) {
        self.local = directory
        self.defaults = defaults
        if let stored = defaults?.object(forKey:Self.selection) {
            guard let data = stored as? Data, let saved = try? JSONDecoder().decode(PerformanceTarget.self, from:data),
                  (saved.parent == nil && saved.binding == nil) ||
                  (saved.parent != nil && saved.binding?.count == 32) else {
                needsSetup = true
                issue = "Kayıt konumu okunamadı. Lütfen yeniden seç."
                return
            }
            target = saved
            if saved.parent != nil {
                openCustom(saved, choosing:false)
                return
            }
        }
        openLocal(requireChoice:defaults != nil && defaults?.object(forKey:Self.selection) == nil)
    }

    private func invalidate() {
        generation = UUID()
        revision += 1
        scheduled = false
        dirty = false
    }

    private func remember(_ choice: PerformanceTarget) {
        target = choice
        if let data = try? JSONEncoder().encode(choice) {defaults?.set(data, forKey:Self.selection)}
    }

    private func restore(_ record: PerformanceRecord) {
        needsSetup = false
        enabled = record.enabled
        samples = record.samples.sorted {$0.date < $1.date}
        issue = ""
        prune()
    }

    private func openLocal(requireChoice:Bool, choosing:Bool = false) {
        target = PerformanceTarget(profile:target.profile)
        directory = local
        isCustom = false
        file = local.map {PerformanceFile(directory:$0)}
        if requireChoice {
            needsSetup = true
            return
        }
        needsSetup = false
        do {
            let saved = try file?.load()
            let record = saved ?? PerformanceRecord(enabled:true,samples:[])
            if choosing, saved == nil, let file, !file.save(record) {
                issue = "Bu Mac’te kayıt klasörü hazırlanamadı. Yazma iznini kontrol et."
                return
            }
            remember(target)
            restore(record)
        } catch {
            enabled = false
            issue = "Yerel ölçümler okunamadı. Kayıt durduruldu ve dosya korundu."
        }
    }

    func selectFolder(_ parent:URL) {
        guard !busy else {return}
        switchAway()
        openCustom(PerformanceTarget(profile:target.profile, parent:parent), choosing:true)
    }

    func useDefaultFolder() {
        guard !busy else {return}
        switchAway()
        openLocal(requireChoice:false,choosing:true)
    }

    func retry() {
        guard !busy else {return}
        switchAway()
        if target.parent != nil {openCustom(target, choosing:target.binding == nil)}
        else {openLocal(requireChoice:needsSetup)}
    }

    private func switchAway() {
        flush()
        invalidate()
        busy = false
        enabled = false
        samples = []
        issue = ""
        file = nil
    }

    private func waitForFolder(blockChanges:Bool = true) {
        if blockChanges {busy = true}
        let ticket = revision
        Task { @MainActor [weak self] in
            try? await Task.sleep(for:.seconds(12))
            guard let self, self.revision == ticket, !self.scheduled,
                  self.busy || self.dirty else {return}
            self.invalidate()
            self.busy = false
            self.enabled = false
            self.issue = "Klasör zamanında yanıt vermedi. Son işlem doğrulanamadı. Bağlantıyı kontrol et."
        }
    }

    private func openCustom(_ choice:PerformanceTarget, choosing:Bool) {
        guard let parent = choice.parent else {return}
        let leaf = parent.appendingPathComponent("Yorunge-Telemetri", isDirectory:true)
        let destination = PerformanceFile(directory:leaf, profile:choice.profile, binding:choice.binding)
        directory = leaf
        target = choice
        isCustom = true
        waitForFolder()
        let ticket = revision
        customWrites.async { [weak self] in
            let result = destination.connect(choosing:choosing)
            let resetBinding = destination.resetBinding
            Task { @MainActor [weak self] in
                guard let self, self.revision == ticket else {return}
                self.busy = false
                guard let (record, binding) = result else {
                    if let resetBinding {
                        self.file = destination
                        self.target.binding = resetBinding
                        self.needsSetup = false
                    }
                    self.issue = "Seçilen klasöre erişilemedi veya kayıt doğrulanamadı. Bağlantıyı ve yazma iznini kontrol et."
                    return
                }
                self.file = destination
                self.remember(PerformanceTarget(profile:choice.profile, parent:parent, binding:binding))
                self.restore(record)
            }
        }
    }

    func setEnabled(_ value: Bool) {
        guard !needsSetup, !busy, issue.isEmpty, enabled != value else {return}
        generation = UUID()
        enabled = value
        dirty = true
        flush()
    }

    func record(_ sample: PerformanceSample) {
        let now = Date()
        guard enabled, !busy, issue.isEmpty, sample.valid,
              sample.date <= now, now.timeIntervalSince(sample.date) <= Self.retention,
              !samples.contains(where:{$0.id == sample.id}) else {return}
        var next = samples.filter {now.timeIntervalSince($0.date) <= Self.retention}
        let index = next.firstIndex(where:{$0.date > sample.date}) ?? next.endIndex
        next.insert(sample, at:index)
        samples = Array(next.suffix(Self.limit))
        schedule()
    }

    func prune() {
        let cutoff = Date().addingTimeInterval(-Self.retention)
        // A timer must not publish an old snapshot while a clear is in flight.
        guard !busy, let first = samples.first, first.date < cutoff else {return}
        samples.removeAll {$0.date < cutoff}
        schedule()
    }

    private func schedule() {
        guard file != nil, !scheduled, issue.isEmpty else {return}
        dirty = true
        scheduled = true
        Task { @MainActor [weak self] in
            guard let self, self.scheduled, let file = self.file else {return}
            self.enqueue(file, clear:false)
        }
    }

    private func enqueue(_ file:PerformanceFile, clear:Bool, wait:Bool=false) {
        scheduled = false
        revision += 1
        let ticket = revision
        if isCustom {waitForFolder(blockChanges:wait)}
        let record = PerformanceRecord(enabled:enabled, samples:clear ? [] : samples)
        let queue = isCustom ? customWrites : writes
        queue.async { [weak self] in
            let ok = file.save(record)
            Task { @MainActor [weak self] in
                guard let self, self.revision == ticket, !self.scheduled else {return}
                self.finished(ok, clear:clear)
            }
        }
    }

    private func finished(_ ok:Bool, clear:Bool) {
        dirty = false
        busy = false
        if !ok {
            generation = UUID()
            enabled = false
            issue = clear ? "Ölçümler silinemedi. Kayıt klasörünü ve izinlerini kontrol et." :
                "Ölçümler kaydedilemedi. Bu oturumda kayıt durduruldu. Klasörü kontrol et."
        } else if clear {
            samples = []
            remember(target)
            issue = ""
        }
    }

    /// Always keep potentially blocking NAS I/O off the UI thread.
    func flush() {
        guard let file, issue.isEmpty, dirty, !busy else {return}
        if isCustom {enqueue(file,clear:false,wait:true);return}
        revision += 1
        scheduled = false
        let record = PerformanceRecord(enabled:enabled, samples:samples)
        finished(writes.sync {file.save(record)},clear:false)
    }

    /// Only for application termination. A recently switched-away share may
    /// have a final write queued, even when the active folder is now local.
    func finishPendingWrites() {
        flush()
        let done = DispatchSemaphore(value:0)
        customWrites.async {done.signal()}
        _ = done.wait(timeout:.now() + .milliseconds(800))
    }

    func clear() {
        guard !busy, !needsSetup, !isCustom || file != nil else {return}
        invalidate()
        if let file {
            if isCustom {
                enqueue(file,clear:true,wait:true)
                return
            }
            let empty = PerformanceRecord(enabled:enabled, samples:[])
            finished(writes.sync {file.save(empty)},clear:true)
        } else if !isCustom {samples = [];issue = ""}
    }
}

private struct PerformanceRecord: Codable, Sendable {
    var version = 1
    let enabled: Bool
    let samples: [PerformanceSample]
}

private final class PerformanceFile: @unchecked Sendable {
    private let file: CheckedDataFile
    var resetBinding:Data? {file.resetBinding}

    init(directory: URL, profile:UUID? = nil, binding:Data? = nil) {
        file = CheckedDataFile(directory:directory, name:profile.map {$0.uuidString + ".json"} ?? "metrics.json",
                               maxBytes:8*1024*1024, custom:profile != nil, binding:binding)
    }

    func connect(choosing:Bool) -> (PerformanceRecord,Data)? {
        do {
            let saved = try load()
            guard let binding = file.binding, saved != nil || choosing else {return nil}
            let record = saved ?? PerformanceRecord(enabled:true,samples:[])
            if saved == nil && !save(record) {return nil}
            return (record, binding)
        } catch {return nil}
    }

    func load() throws -> PerformanceRecord? {
        guard let data = try file.load() else {return nil}
        let saved = try JSONDecoder().decode(PerformanceRecord.self, from:data)
        guard saved.version == 1, saved.samples.count <= PerformanceStore.limit,
              Set(saved.samples.map(\.id)).count == saved.samples.count,
              saved.samples.allSatisfy({$0.valid && $0.date <= Date.distantFuture}) else {throw CheckedDataFile.Failure.invalid}
        return saved
    }

    func save(_ record: PerformanceRecord) -> Bool {
        guard let data = try? JSONEncoder().encode(record) else {return false}
        return file.save(data)
    }
}

/// Used only by the serial writer after the initial local read. All files are
/// opened relative to checked directory handles, with no symbolic links.
final class CheckedDataFile: @unchecked Sendable {
    private struct Stamp: Equatable {
        let device: dev_t
        let inode: ino_t
        let bytes: off_t
        let seconds: Int
        let nanos: Int
        init(_ info: stat) {
            device = info.st_dev
            inode = info.st_ino
            bytes = info.st_size
            seconds = info.st_ctimespec.tv_sec
            nanos = info.st_ctimespec.tv_nsec
        }
    }

    enum Failure: Error {case unsafe, invalid}
    private let directory: URL
    private let name: String
    private let maxBytes:Int
    private let localOnly:Bool
    private let custom: Bool
    private(set) var binding: Data?
    private var smb = false
    private var expected: Stamp?
    var resetBinding:Data? {expected == nil ? nil : binding}

    init(directory:URL, name:String, maxBytes:Int, custom:Bool=false, binding:Data?=nil, localOnly:Bool=false) {
        precondition(!name.isEmpty && !name.contains("/") && !name.utf8.contains(0) && name != "." && name != "..")
        self.directory = directory
        self.name = name
        self.maxBytes = maxBytes
        self.custom = custom
        self.binding = binding
        self.localOnly = localOnly
    }

    private func verifyLocal(_ fd:Int32) throws {
        var mount = statfs()
        guard fstatfs(fd,&mount) == 0, mount.f_flags & UInt32(MNT_LOCAL) != 0 else {throw Failure.unsafe}
    }

    private func field<T>(_ value:T) -> String {
        withUnsafeBytes(of:value) {String(decoding:$0.prefix(while:{$0 != 0}),as:UTF8.self)}
    }

    private func checkMount(_ fd:Int32, parent:Bool) throws {
        var mount = statfs()
        guard fstatfs(fd, &mount) == 0 else {throw Failure.unsafe}
        let type = field(mount.f_fstypename)
        let location = field(mount.f_mntonname)
        let source = field(mount.f_mntfromname)
        let network = type == "smbfs"
        guard network || mount.f_flags & UInt32(MNT_LOCAL) != 0 else {throw Failure.unsafe}
        // A disconnected external mount must not silently become a folder
        // on the startup disk. Ignore account information in SMB sources.
        let chosen = directory.deletingLastPathComponent().path
        if chosen == "/Volumes" || (chosen.hasPrefix("/Volumes/") && !location.hasPrefix("/Volumes/")) {
            throw Failure.unsafe
        }
        guard let key = PerformanceVolume.binding(type:type,location:location,source:source) else {
            throw Failure.unsafe
        }
        if parent && binding == nil {binding = key}
        guard key == binding else {throw Failure.unsafe}
        smb = network
    }

    private func folder(create: Bool) throws -> Int32? {
        let path = directory.path
        guard directory.isFileURL, path.hasPrefix("/"), !path.utf8.contains(0),
              directory.host?.isEmpty != false, directory.user == nil, directory.password == nil,
              directory.query == nil, directory.fragment == nil else {throw Failure.unsafe}
        var parts = path.split(separator:"/").map(String.init)
        guard !parts.isEmpty, !parts.contains("."), !parts.contains("..") else {throw Failure.unsafe}
        if parts.first == "var" || parts.first == "tmp" {parts.insert("private", at:0)}
        let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
        // Access the selected directory itself. Reading every ancestor would
        // require additional macOS permissions for e.g. all of Documents.
        // O_NOFOLLOW_ANY keeps the whole path free of symbolic links.
        var prefixCount = custom ? parts.count - 1 : parts.count
        var dir:Int32
        while true {
            let prefix = "/" + parts.prefix(prefixCount).joined(separator:"/")
            dir = open(prefix, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
            if dir >= 0 {break}
            guard !custom, errno == ENOENT, prefixCount > 0 else {throw Failure.unsafe}
            if !create {return nil}
            prefixCount -= 1
        }
        defer {if dir >= 0 {close(dir)}}
        if localOnly {try verifyLocal(dir)}
        for (index,part) in parts.enumerated().dropFirst(prefixCount) {
            let leaf = index == parts.count - 1
            if custom && leaf {try checkMount(dir,parent:true)}
            var next = openat(dir, part, flags)
            if create && next < 0 && errno == ENOENT && (!custom || leaf) {
                guard mkdirat(dir, part, 0o700) == 0 || errno == EEXIST else {throw Failure.unsafe}
                next = openat(dir, part, flags)
            }
            guard next >= 0 else {
                if !create && errno == ENOENT && (!custom || leaf) {return nil}
                throw Failure.unsafe
            }
            close(dir)
            dir = next
            if localOnly {try verifyLocal(dir)}
        }
        if custom {try checkMount(dir,parent:false)}
        var info = stat()
        guard fstat(dir, &info) == 0, smb || (info.st_uid == geteuid() && info.st_mode & 0o777 == 0o700)
            else {throw Failure.unsafe}
        let result = dir
        dir = -1
        return result
    }

    private func stamp(_ fd:Int32) throws -> Stamp {
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
              smb || (info.st_uid == geteuid() && info.st_mode & 0o777 == 0o600) else {throw Failure.unsafe}
        return Stamp(info)
    }

    private func existing(_ dir:Int32) throws -> Int32? {
        let fd = openat(dir, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        if fd >= 0 {return fd}
        if errno == ENOENT {return nil}
        throw Failure.unsafe
    }

    func load() throws -> Data? {
        guard let dir = try folder(create:false) else {return nil}
        defer {close(dir)}
        guard let fd = try existing(dir) else {return nil}
        defer {close(fd)}
        let original = try stamp(fd)
        expected = original
        guard original.bytes > 0 && original.bytes <= maxBytes else {throw Failure.invalid}
        let handle = FileHandle(fileDescriptor:fd, closeOnDealloc:false)
        guard let data = try handle.read(upToCount:Int(original.bytes)+1),
              data.count == original.bytes, try stamp(fd) == original else {throw Failure.invalid}
        return data
    }

    func save(_ data:Data) -> Bool {
        do {
            guard data.count <= maxBytes, let dir = try folder(create:!custom || expected == nil) else {return false}
            defer {close(dir)}
            let tmp = "." + UUID().uuidString + ".tmp"
            let fd = openat(dir, tmp, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard fd >= 0 else {return false}
            defer {close(fd); unlinkat(dir, tmp, 0)}
            guard try stamp(fd).bytes == 0 else {return false}
            try FileHandle(fileDescriptor:fd, closeOnDealloc:false).write(contentsOf:data)
            if let previous = try existing(dir) {
                defer {close(previous)}
                guard try stamp(previous) == expected else {return false}
            } else if expected != nil {return false}
            let flags = expected == nil ? UInt32(RENAME_EXCL) : 0
            guard renameatx_np(dir, tmp, dir, name, flags) == 0 else {return false}
            expected = try stamp(fd)
            return true
        } catch {return false}
    }
}

/// SMB user information is deliberately excluded. Account changes on the
/// same mounted share are distinct from a different server or share.
enum PerformanceVolume {
    static func binding(type:String,location:String,source:String) -> Data? {
        var volume = source
        if type == "smbfs" {
            let parts = source.split(separator:"/",maxSplits:1,omittingEmptySubsequences:true)
            guard parts.count == 2, let host = parts[0].split(separator:"@",omittingEmptySubsequences:false).last,
                  !host.isEmpty, !parts[1].isEmpty else {return nil}
            volume = host.lowercased() + "/" + parts[1]
        }
        guard !volume.isEmpty, !location.isEmpty else {return nil}
        return Data(SHA256.hash(data:Data([type, location, volume].joined(separator:"\u{0}").utf8)))
    }
}
