import Foundation
import Darwin

/// Only explicit manual approval reaches run(). The safe path interprets
/// a small set of reads without ever launching a process.
struct TerminalAction {
    static var schemas: [[String:Any]] {
        [["type":"function", "function":[
            "name":"run_command",
            "description":"Request one command in the selected project. Simple reads (pwd, ls -la, cat, head, tail, wc -l, sed -n '1,20p', literal grep/rg) may run automatically in the filtered project view. Use one relative path, no chaining. Other commands require user approval for /bin/sh. No network, sudo or background services. Timeout 60 seconds. Prefer create_file/edit_file for changes.",
            "parameters":["type":"object","properties":["command":["type":"string","description":"Exact one-line shell command for review."]],"required":["command"],"additionalProperties":false] as [String:Any]
        ] as [String:Any]]]
    }

    let command: String
    private let path: String
    private let identity: stat
    private static let limit = 8192

    private static func reviewable(_ s: String) -> Bool {
        s.unicodeScalars.allSatisfy {
            !CharacterSet.controlCharacters.contains($0) &&
            !CharacterSet.newlines.contains($0) &&
            !$0.properties.isDefaultIgnorableCodePoint &&
            (!$0.properties.isWhitespace || $0 == " ")
        }
    }

    private static func directory(_ path: String) throws -> (Int32, stat) {
        let fd = open(path, O_CLOEXEC | O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY)
        var info = stat()
        guard fd >= 0 && fstat(fd, &info) == 0 else {
            if fd >= 0 {close(fd)}
            throw Problem("Terminal için seçilen klasör açılamadı.")
        }
        return (fd,info)
    }

    init(arguments: String, root: URL) throws {
        guard arguments.utf8.count <= 32768,
              let args = try? JSONDecoder().decode([String:String].self, from:Data(arguments.utf8)),
              args.count == 1, let command = args["command"], command.utf8.count <= 4096,
              !command.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty, Self.reviewable(command)
        else {throw Problem("Komut tek satırlık, görünür ve en fazla 4096 bayt olmalı.")}
        let p = root.standardizedFileURL.path
        let cwd = p.hasPrefix("/var/") || p.hasPrefix("/tmp/") ? "/private" + p : p
        guard root.isFileURL, root.host == nil || root.host == "" || root.host == "localhost",
              cwd.hasPrefix("/"), Self.reviewable(cwd), cwd != NSHomeDirectory(),
              !["/", "/Users","/private","/private/tmp","/private/var","/Volumes","/System","/usr","/opt","/Library","/Applications"].contains(cwd)
        else {throw Problem("Terminal için yalnızca bir proje klasörü seç.")}
        let (fd, info) = try Self.directory(cwd)
        defer { close(fd) }
        self.path = try Self.canonicalPath(fd)
        self.identity = info
        self.command = command
    }
    /// Sandbox path predicates use the volume's canonical spelling, including
    /// /private/var instead of the /var alias returned by FileManager.
    private static func canonicalPath(_ fd:Int32) throws -> String {
        var buf = [CChar](repeating:0,count:Int(MAXPATHLEN))
        guard fcntl(fd,F_GETPATH,&buf) != -1 else { throw Problem("Klasör yolu doğrulanamadı.") }
        return String(cString:buf)
    }

    // Register before the worker starts reading requests. We use GCD rather
    // than touching Foundation or locks from a POSIX signal handler.
    private final class Groups: @unchecked Sendable {
        let lock = NSLock()
        var running = [pid_t:URL]()
        var relays = [ObjectIdentifier:Process]()
        var handlers = [DispatchSourceSignal]()
        func install() {
            lock.lock(); defer {lock.unlock()}
            guard handlers.isEmpty else {return}
            for sig in [SIGINT, SIGTERM, SIGHUP] {
                signal(sig,SIG_IGN)
                let source = DispatchSource.makeSignalSource(signal:sig,queue:DispatchQueue.global(qos:.userInitiated))
                source.setEventHandler { [self] in
                    lock.lock()
                    for pid in running.keys {kill(-pid,SIGKILL)}
                    for child in relays.values where child.isRunning {kill(child.processIdentifier,SIGKILL)}
                    // _exit bypasses the synchronous run() cleanup.
                    for scratch in running.values {try? FileManager.default.removeItem(at:scratch)}
                    _exit(128 + sig)
                }
                handlers.append(source)
                source.resume()
            }
        }
    }
    private static let groups = Groups()
    static func installTerminationHandlers() {groups.install()}

    // The HTTP helpers are standalone processes, not terminal groups. Keep their
    // lifetimes bound to this worker on cancellation or GUI disconnect.
    static func startRelay(_ process:Process) throws {
        groups.lock.lock();defer {groups.lock.unlock()}
        try process.run()
        groups.relays[ObjectIdentifier(process)]=process
    }
    static func cancelRelay(_ process:Process) {
        groups.lock.lock();defer {groups.lock.unlock()}
        if groups.relays[ObjectIdentifier(process)] != nil,process.isRunning {kill(process.processIdentifier,SIGKILL)}
    }
    static func finishRelay(_ process:Process) {
        groups.lock.lock();defer {groups.lock.unlock()}
        groups.relays.removeValue(forKey:ObjectIdentifier(process))
    }

    // The OS evaluates canonical paths. Pass directories as sandbox parameters,
    // never as interpolated rules. If sandbox-exec isn't available, refuse.
    private static let profile = #"""
    (version 1)
    (deny default)
    (import "system.sb")
    (deny network*)
    (deny file-write* (subpath "/cores"))
    (allow process-exec process-fork)
    (allow signal (target same-sandbox))
    (allow file-read* file-map-executable
      (subpath "/bin") (subpath "/sbin") (subpath "/usr/bin") (subpath "/usr/sbin")
      (subpath "/usr/libexec") (subpath "/Library/Developer/CommandLineTools")
      (subpath "/opt/homebrew/Cellar") (subpath "/opt/homebrew/bin")
      (subpath "/opt/homebrew/lib") (subpath "/opt/homebrew/opt")
      (literal "/opt/homebrew/etc/openssl@3/openssl.cnf"))
    (allow file-read-metadata)
    (allow file-read* file-map-executable file-write*
      (subpath (param "ROOT")) (subpath (param "TEMP")))
    (deny file-read-data file-write* file-map-executable
      (regex #"/([.]env([./]|$)|[.](ssh|aws|gnupg|kube|config|netrc|npmrc|git-credentials)(/|$)|id_rsa|id_ed25519|credentials[.]json|[^/]*[.](pem|p12|key|pfx|kdbx|keychain)$)"))
    (deny file-write* (regex #"/[.](git|hg|svn)(/|$)"))
    (deny file-link file-write-setugid file-write-owner)
    (deny process-exec (literal "/usr/bin/sudo") (literal "/usr/bin/su")
      (literal "/bin/launchctl") (literal "/usr/bin/osascript"))
    (deny syscall-unix (syscall-number SYS_setsid SYS_setpgid))
    """#

    private func spawn(directory: Int32, scratch: String, output: Int32) throws -> pid_t {
        func check(_ n: Int32) throws {
            guard n == 0 else {throw Problem("Korumalı terminal başlatılamadı (\(n)).")}
        }
        var attrs: posix_spawnattr_t?
        try check(posix_spawnattr_init(&attrs))
        defer {posix_spawnattr_destroy(&attrs)}
        var files: posix_spawn_file_actions_t?
        try check(posix_spawn_file_actions_init(&files))
        defer {posix_spawn_file_actions_destroy(&files)}
        let flags = POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK
        try check(posix_spawnattr_setflags(&attrs,Int16(flags)))
        try check(posix_spawnattr_setpgroup(&attrs,0))
        var mask = sigset_t()
        sigemptyset(&mask)
        try check(posix_spawnattr_setsigmask(&attrs,&mask))
        for sig in [SIGTERM,SIGINT,SIGHUP,SIGPIPE] {sigaddset(&mask,sig)}
        try check(posix_spawnattr_setsigdefault(&attrs,&mask))
        if #available(macOS 26.0, *) {
            try check(posix_spawn_file_actions_addfchdir(&files,directory))
        } else {
            try check(posix_spawn_file_actions_addfchdir_np(&files,directory))
        }
        try check(posix_spawn_file_actions_addopen(&files,STDIN_FILENO,"/dev/null",O_RDONLY,0))
        try check(posix_spawn_file_actions_adddup2(&files,output,STDOUT_FILENO))
        try check(posix_spawn_file_actions_adddup2(&files,output,STDERR_FILENO))
        let sandbox = "/usr/bin/sandbox-exec"
        let args = [sandbox,"-D","ROOT="+path,"-D","TEMP="+scratch,"-p",Self.profile,"/bin/sh","-c",command]
        let env = ["PATH=/Library/Developer/CommandLineTools/usr/bin:/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin",
                   "HOME="+scratch,"TMPDIR="+scratch,"LANG=en_US.UTF-8","TERM=dumb","NO_COLOR=1","CI=1",
                   "GIT_OPTIONAL_LOCKS=0","GIT_TERMINAL_PROMPT=0","SWIFT_MODULECACHE_PATH="+scratch+"/swift",
                   "CLANG_MODULE_CACHE_PATH="+scratch+"/clang"]
        var argv = args.map {strdup($0)} + [nil]
        var envp = env.map {strdup($0)} + [nil]
        defer {for p in argv + envp {free(p)}}
        guard !argv.dropLast().contains(nil), !envp.dropLast().contains(nil) else {throw Problem("Yetersiz bellek.")}
        var pid:pid_t = 0
        Self.groups.lock.lock(); defer {Self.groups.lock.unlock()}
        try check(posix_spawn(&pid,sandbox,&files,&attrs,&argv,&envp))
        Self.groups.running[pid] = URL(fileURLWithPath:scratch,isDirectory:true)
        return pid
    }

    var safeDigest:String? {
        try? SafeTerminal(command:command,root:path,identity:identity).digest
    }

    func matchesProject(_ anchor:FileHandle) -> Bool {
        var original=stat()
        return fstat(anchor.fileDescriptor,&original)==0 && original.st_dev==identity.st_dev &&
            original.st_ino==identity.st_ino
    }

    func runSafe(digest:String) throws -> String {
        let read=try SafeTerminal(command:command,root:path,identity:identity)
        guard read.digest==digest,!Task.isCancelled else {
            throw Problem("Komut veya proje değişti. Güvenli okuma durduruldu.")
        }
        let text=try read.output(root:path)
        let clipped=text.utf8.count>Self.limit
        return "Çıkış kodu: 0\n"+Self.clean(Data(text.utf8.prefix(Self.limit)))+(clipped ? "\n… Çıktı sınırlandı.":"")
    }

    func run() throws -> String {try execute(timeout:60)}

    // Internal for tests only. Timeout is never controlled by the model.
    func execute(timeout: TimeInterval) throws -> String {
        let (fd,now) = try Self.directory(path)
        defer {close(fd)}
        guard now.st_dev == identity.st_dev, now.st_ino == identity.st_ino else {
            throw Problem("Onay beklerken proje klasörü değişti. Komut çalıştırılmadı.")
        }
        let fm = FileManager.default
        let scratch = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("Yorunge-"+UUID().uuidString)
        try fm.createDirectory(at:scratch,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer {try? fm.removeItem(at:scratch)}
        var pipes = [Int32](repeating:-1,count:2)
        guard pipe(&pipes) == 0 else {throw Problem("Terminal çıktı kanalı açılamadı.")}
        defer {close(pipes[0]); if pipes[1] >= 0 {close(pipes[1])}}
        guard fcntl(pipes[0],F_SETFL,O_NONBLOCK) == 0 else {throw Problem("Terminal çıktı kanalı hazırlanamadı.")}
        let scratchFD = open(scratch.path, O_CLOEXEC | O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard scratchFD >= 0 else {throw Problem("Geçici klasör açılamadı.")}
        defer {close(scratchFD)}
        let pid = try spawn(directory:fd,scratch:Self.canonicalPath(scratchFD),output:pipes[1])
        close(pipes[1]); pipes[1] = -1
        var status:Int32 = 0
        var reaped = false
        func stopGroup() {
            Self.groups.lock.lock(); defer {Self.groups.lock.unlock()}
            if Self.groups.running.removeValue(forKey:pid) != nil {
                kill(-pid,SIGKILL)
                if !reaped {while waitpid(pid,&status,0) == -1 && errno == EINTR {}}
            }
        }
        defer {stopGroup()}
        let deadline = ProcessInfo.processInfo.systemUptime + min(timeout,60)
        var data = Data(), buffer = [UInt8](repeating:0,count:8192)
        var clipped = false
        // Bound each drain pass even if a command continuously fills the pipe.
        func drain() {
            for _ in 0..<32 {
                let n = read(pipes[0],&buffer,8192)
                if n <= 0 {break}
                let keep = min(n,Self.limit-data.count)
                if keep > 0 {data.append(contentsOf:buffer.prefix(keep))}
                if keep < n {clipped = true}
            }
        }
        while true {
            drain()
            let result = waitpid(pid,&status,WNOHANG)
            if result == pid {reaped = true;break}
            if result < 0 && errno != EINTR {throw Problem("Terminal çıkış durumu alınamadı.")}
            if Task.isCancelled {throw Problem("Komut durduruldu.")}
            if ProcessInfo.processInfo.systemUptime >= deadline {throw Problem("Komut zaman sınırına ulaştı ve durduruldu.")}
            usleep(10000)
        }
        stopGroup()
        drain()
        let sig = status & 127
        let code = (status >> 8) & 255
        let label = sig == 0 ? "Çıkış kodu: \(code)" : "Komut sinyalle durdu: \(sig)"
        let text = Self.clean(data)
        let summary = label + "\n" + text + (clipped ? "\n… Çıktı sınırlandı." : "")
        guard sig == 0 && code == 0 else {throw Problem(summary)}
        return summary
    }

    private static func clean(_ data: Data) -> String {
        let raw = String(decoding:data,as:UTF8.self)
        var text = String(raw.unicodeScalars.filter {
            $0 == "\n" || $0 == "\t" || (!CharacterSet.controlCharacters.contains($0) && !$0.properties.isDefaultIgnorableCodePoint)
        })
        // Heuristic redaction. Users should only run commands in trusted folders.
        for expression in [
            #"(?is)-----BEGIN [^-]*PRIVATE KEY-----.*?(-----END [^-]*PRIVATE KEY-----|\z)"#,
            #"(?im)^[^\n]*(authorization|api[_-]?key|password|passwd|secret|token|credential|bearer )[\s\"']*[:= ]+[^\n]*"#,
            #"(?i)(sk-|evren_llm_|gh[pousr]_|github_pat_|AKIA)[A-Za-z0-9_./+-]{6,}"#,
            #"[A-Za-z]+://[^\s/]+:[^\s/@]+@"#
        ] {text = text.replacingOccurrences(of:expression,with:"[GİZLİ]",options:.regularExpression)}
        return text
    }
}
