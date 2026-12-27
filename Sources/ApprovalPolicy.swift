import Foundation
import Darwin

/// An extra restriction on FileAction. Passing this filter never grants access
/// by itself. The proposal still needs its original, verified snapshot.
enum ApprovalPolicy {
    static func rootIssue(_ root:URL) -> String? {
        locationIssue(root, bases:bases)
    }

    static func locationIssueForExistingFile(_ root:URL,path:String)->String? {
        locationIssue(root,bases:bases,path:path,creating:false)
    }

    static func fileIssue(root:URL, path:String, creating:Bool, old:Data?, new:Data) -> String? {
        locationIssue(root, bases:bases, path:path, creating:creating)
            ?? contentIssue(creating:creating, old:old, new:new)
    }

    // Never derive the trust boundary from a tool argument or an environment variable.
    private static let bases: [URL] = {
        var user = passwd(), result: UnsafeMutablePointer<passwd>?
        var buffer = [CChar](repeating:0, count:16384)
        return buffer.withUnsafeMutableBufferPointer { bytes in
            guard getuid() != 0, getuid() == geteuid(),
                  getpwuid_r(getuid(), &user, bytes.baseAddress!, bytes.count, &result) == 0,
                  result != nil, let home = user.pw_dir, let path = String(validatingUTF8:home),
                  path.hasPrefix("/Users/"), path.split(separator:"/").count == 2 else {return []}
            return ["Documents","Desktop"].map {URL(fileURLWithPath:path + "/" + $0, isDirectory:true)}
        }
    }()

    private static func folded(_ text:String) -> String {
        text.folding(options:[.diacriticInsensitive,.widthInsensitive,.caseInsensitive],
                     locale:Locale(identifier:"en_US_POSIX")).replacingOccurrences(of:"ı",with:"i")
    }

    private static let reserved: Set<String> = [
        "system","library","applications","users","volumes","bin","sbin","etc","usr","opt","var","tmp",
        "desktop","documents","downloads","shared","public","applicationsupport","launchagents","launchdaemons",
        "contents","macos","frameworks","preferences","containers","keychains","cache","caches","backup","backups","archive","archives",
        "config","configuration","settings","plugins","extensions","dependencies","packages","nodemodules",
        "git","github","svn","ssh","gnupg","aws","docker","icloud","dropbox","onedrive","googledrive",
        "claude","gemini","copilot","copilotinstructions","codex","agent","agents","skill","instructions",
        "requirements","constraints","cmakelists","makefile","dockerfile","package","manifest","hosts",
        "key","keys","keystore","auth","private","token","tokens","cookie","cookies","env","wallet",
        "kubeconfig","netrc","npmrc","passwd","shadow","sshconfig","knownhosts","authorizedkeys"
    ]

    // A single extension belongs only on the leaf. This excludes dot directories,
    // archives and application / dependency bundles at every level.
    private static func simpleName(_ name:String) -> Bool {
        let plain = name.precomposedStringWithCanonicalMapping
        let key = folded(plain).filter { $0.isLetter || $0.isNumber }
        return !key.isEmpty && !reserved.contains(key) && !plain.hasPrefix(" ") && !plain.hasSuffix(" ")
            && !["password","secret","token","credential","apikey","privatekey","sifre","parola","passphrase"].contains(where:key.contains)
            && plain.unicodeScalars.allSatisfy {
                !$0.properties.isDefaultIgnorableCodePoint &&
                    (CharacterSet.alphanumerics.contains($0) || " _-()".unicodeScalars.contains($0))
            }
    }

    private static let fileTypes:Set<String> = ["html","htm","css","txt","md"]
    private static func parts(_ path:String, file:Bool) -> [String]? {
        guard let parts = try? ProjectTools.components(path), !parts.isEmpty,
              parts.joined(separator:"/") == path, parts.allSatisfy({$0.utf8.count <= 255}),
              parts.dropLast(file ? 1 : 0).allSatisfy(simpleName) else {return nil}
        if file {
            let name = parts.last!.components(separatedBy:".")
            guard name.count == 2, simpleName(name[0]),
                  fileTypes.contains(name[1].lowercased()) else {return nil}
        }
        return parts
    }

    static func projectPath(_ root:URL, bases:[URL]) -> (base:URL, parts:[String])? {
        guard root.isFileURL, root.baseURL == nil, root.host?.isEmpty != false,
              root.user == nil, root.password == nil, root.port == nil, root.query == nil, root.fragment == nil,
              let base = bases.first(where:{root.path.hasPrefix($0.path + "/")}),
              let names = parts(String(root.path.dropFirst(base.path.count + 1)), file:false) else {return nil}
        return (base, names)
    }

    private static func owned(_ info:stat) -> Bool {
        info.st_uid == geteuid() && info.st_mode & 0o7022 == 0 && info.st_flags & UInt32(UF_HIDDEN) == 0
    }

    private static func matches(_ fd:Int32, _ path:String) -> Bool {
        var info = stat(), buf = [CChar](repeating:0, count:Int(MAXPATHLEN))
        guard fstat(fd,&info) == 0, owned(info), fcntl(fd,F_GETPATH,&buf) != -1,
              String(validatingUTF8:buf) == path else {return false}
        // Finder's invisible and bundle flags can also be set on extensionless directories.
        var finder = [UInt8](repeating:0, count:32)
        let count = fgetxattr(fd, "com.apple.FinderInfo", &finder, finder.count, 0, 0)
        return count == -1 ? errno == ENOATTR : count == 32 && finder[8] & 0x60 == 0
    }

    // Explicit bases let tests exercise the same descriptor walk in a temporary tree.
    static func locationIssue(_ root:URL, bases:[URL], path:String? = nil, creating:Bool = false) -> String? {
        guard let project = projectPath(root, bases:bases) else {
            return "Belgeler veya Masaüstü altında ayrı bir yerel proje klasörü seç."
        }
        var names = project.parts
        let firstFilePart = names.count
        if let path {
            guard let target = parts(path, file:true) else {
                let ext = (path as NSString).pathExtension.lowercased()
                guard fileTypes.contains(ext) else {
                    return "Bu dosya türü için onayın gerekiyor. Otomatik onay yalnızca HTML, HTM, CSS, TXT ve MD dosyalarını kapsar."
                }
                return "Dosya veya klasör adı otomatik onaya uygun değil. Dosyanın adını ve kaydedileceği yeri kontrol et."
            }
            names += target
        }
        let unsafe = "Dosyanın veya klasörün bu Mac’te sana ait güvenli bir konumda olduğunu doğrulayamadım."
        // macOS may grant access to the selected project without granting
        // directory reads on Documents. Inspect only metadata on these anchors.
        let home = project.base.deletingLastPathComponent().path
        var info = stat(), volume = statfs(), expected = project.base.path
        guard lstat(home,&info) == 0, owned(info), info.st_mode & S_IFMT == S_IFDIR else {return unsafe}
        let device = info.st_dev
        guard lstat(expected,&info) == 0, owned(info), info.st_mode & S_IFMT == S_IFDIR,
              info.st_dev == device else {return unsafe}
        expected += "/" + names[0]
        var fd = open(expected, O_DIRECTORY | O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY)
        guard fd >= 0 else {return unsafe}
        defer {close(fd)}
        guard matches(fd,expected), fstat(fd,&info) == 0, info.st_dev == device, fstatfs(fd,&volume) == 0,
              volume.f_flags & UInt32(MNT_LOCAL | MNT_IGNORE_OWNERSHIP) == UInt32(MNT_LOCAL) else {return unsafe}
        let scan = ProjectTools.Scan(device:info.st_dev)
        for (i,name) in names.enumerated().dropFirst() {
            if fstatat(fd,name,&info,AT_SYMLINK_NOFOLLOW) != 0 {
                return errno == ENOENT && creating && i >= firstFilePart ? nil : unsafe
            }
            guard let (child, folder) = try? scan.openChild(fd,name) else {return unsafe}
            close(fd)
            fd = child
            expected += "/" + name
            let leaf = path != nil && i == names.count - 1
            guard matches(fd,expected), folder != leaf, !(leaf && creating) else {return unsafe}
        }
        return nil
    }

    // Best-effort review triggers for plain text and simple offline games.
    // This is not a script sandbox. Execution permissions remain separate.
    private static let sensitive = "Dosyada parola, çerez veya gizli bir erişim anahtarı olabilir."
    private static let external = "Sayfa başka bir dosyayı yükleyebilir, bağlantı açabilir veya veri gönderebilir."
    // Only fixed explanations reach the UI or history. A match may itself contain a secret.
    private static let review: [(reason:String, pattern:NSRegularExpression)] = [
        (sensitive, #"private[ _-]?key|api[ _-]?(?:key|anahtar)|password|passwd|passphrase|sifre|parola|credential|secret|token\b|authorization|bearer\s|cookie"#),
        (sensitive, #"\b(?:sk-|gh[pousr]_|glpat-|xox[baprs]-|eyj)[a-z0-9_-]{6}|\b(?:akia|asia)[a-z0-9]{16}|\baiza[a-z0-9_-]{30}"#),
        ("Metinde bir terminal komutu veya sistem klasörüne giden bir yol olabilir.",
         #"#!|\b(?:sudo|osascript|powershell|bash|zsh|curl|wget|chmod|chown|launchctl|child_process)\b|\brm\s+-|/users/|/library/|/system/|/etc/"#),
        ("Sayfa bu Mac’te veri saklayabilir veya kayıtlı verileri okuyabilir.",
         #"\b(?:indexeddb|localstorage|sessionstorage)\b"#),
        ("Sayfa dosyalarına veya panoya erişmek isteyebilir.",
         #"\b(?:clipboard|filereader|showopenfilepicker|showsavefilepicker|showdirectorypicker)\b"#),
        ("Sayfa internete bağlanabilir, başka bir sayfaya geçebilir veya tarayıcıyla veri paylaşabilir.",
         #"\b(?:fetch|xmlhttprequest|websocket|eventsource|sendbeacon|rtcpeerconnection|webtransport|navigator|location|postmessage|(?<!-)webkit|worker|sharedworker|serviceworker)\b"#),
        ("Metinde bir bağlantı veya başka bir dosyaya giden bir yol olabilir.",
         #"://|(?:https?|ftp|file|javascript|data|blob|mailto|wss?)\s*:|['"\x60(=]\s*//|\.\./"#),
        ("Bazı özel karakterler kodun veya adresin nasıl okunacağını değiştirebilir.", #"&#|&colon;|\\"#),
        // A classic inline script may declare its default type. All other attributes still require review.
        (external, #"<\s*(?:base|link|form|iframe|frame|object|embed|svg|img|audio|video|source|input)\b|<script(?!(?:\s+type\s*=\s*(?:"text/javascript"|'text/javascript'))?\s*>)|http-equiv|@import|\burl\s*\("#),
        (external, #"\b(?:src|srcset|href|ping|poster|srcdoc|download)\b|\b(?:form)?action\s*="#),
        // Only literal accessibility labels on a direct call. Dynamic names and aliases stay under review.
        ("Kod sayfadaki bir öğenin davranışını değiştirebilir. Hangi özelliğin değiştiğini kontrol et.",
         #"\b(?<!\.)setattribute\b|\.setattribute\b(?!\s*\(\s*(["'])aria-(?:label|live|pressed|hidden)\1\s*,)"#),
        ("Sayfadaki kodun ne çalıştıracağını doğrulayamadım. Kod değişikliğini incele.",
         #"\b(?:import|require|eval|atob|btoa|constructor|globalthis|process|exec|open|insertadjacenthtml|fromcharcode|webassembly)\b|\b(?:window|self|document)\s*\[|document\s*\.\s*write|new\s+function\b|\b(?:function|settimeout|setinterval)\s*\(\s*['"\x60]"#)
    ].map { ($0,try! NSRegularExpression(pattern:$1)) }

    // Accept VS16 only in a two-scalar symbol like ☁️. Digits, # and * also
    // have the Emoji property. Keep them out and preserve review word boundaries.
    private static func textForReview(_ text:String) -> String? {
        let selector:Unicode.Scalar = "\u{FE0F}"
        guard text.unicodeScalars.contains(selector) else {return text}
        for character in text where character.unicodeScalars.contains(selector) {
            let pair = character.unicodeScalars
            guard pair.count == 2, pair.last == selector, let base = pair.first,
                  base.properties.generalCategory == .otherSymbol,
                  base.properties.isEmoji, !base.properties.isEmojiPresentation else {return nil}
        }
        return String(text.unicodeScalars.filter { $0 != selector })
    }

    static func contentIssue(creating:Bool, old:Data?, new:Data) -> String? {
        guard creating == (old == nil) else {return "Dosyanın önceki durumunu doğrulayamadım."}
        guard old != new else {return "Öneri dosyanın içeriğini değiştirmiyor."}
        for data in [old,new].compactMap({$0}) {
            guard data.count <= 32768 else {return "Dosya otomatik onay için 32 KiB boyut sınırını aşıyor."}
            guard let text = String(data:data, encoding:.utf8) else {return "Dosyayı UTF-8 metni olarak okuyamadım."}
            guard let visible = textForReview(text),
                  visible.replacingOccurrences(of:"\r\n",with:"\n").unicodeScalars.allSatisfy({
                      $0 == "\n" || $0 == "\t" || (!CharacterSet.controlCharacters.contains($0)
                          && !CharacterSet.newlines.contains($0) && !$0.properties.isDefaultIgnorableCodePoint)
                  }) else {return "Dosyada metnin görünüşünü değiştirebilen gizli karakterler var."}
            guard (try? ProjectTools.validateText(data)) != nil else {return sensitive}
            let probe = folded(visible)
            let range = NSRange(location:0, length:probe.utf16.count)
            if let rule = review.first(where:{$0.pattern.firstMatch(in:probe, range:range) != nil}) {
                return rule.reason
            }
        }
        let proposed = String(decoding:new,as:UTF8.self)
        let after = proposed.filter { !$0.isWhitespace }
        guard !after.isEmpty else {return "Bu işlem boş bir dosya bırakacak."}
        guard let old else {return nil}
        let original = String(decoding:old,as:UTF8.self)
        let before = original.filter { !$0.isWhitespace }
        guard before != after else {return "Metinde yalnızca boşluk veya biçim değişikliği görüyorum."}
        // A pure removal can span several distant regions. Test it before measuring the change.
        if after.count < before.count && isSubsequence(after, of:before) {
            return "Bu işlem metnin bir bölümünü siliyor. Silinecek kısımları kontrol et."
        }
        if unchangedEdges(before,after) * 2 >= before.count {return nil}
        // Only reconsider compact changes. Insertions across lines must preserve
        // all original characters, including line breaks, in their original order.
        let limit = min(64,before.count / 4)
        if after.count > before.count && proposed.count - original.count <= limit &&
            isSubsequence(original, of:proposed) {return nil}
        if smallEdits(original,proposed,limit:limit) {return nil}
        return "Dosyanın büyük bir bölümü değişiyor olabilir. Eski ve yeni metni karşılaştır."
    }

    private static func isSubsequence(_ part:String, of whole:String) -> Bool {
        var cursor = part.startIndex
        for character in whole {
            if cursor == part.endIndex {return true}
            if part[cursor] == character {part.formIndex(after:&cursor)}
        }
        return cursor == part.endIndex
    }

    private static func unchangedEdges(_ before:String, _ after:String) -> Int {
        let prefix = zip(before,after).prefix(while: ==).count
        return prefix + zip(before.dropFirst(prefix).reversed(),after.dropFirst(prefix).reversed()).prefix(while: ==).count
    }

    // Two small changes near opposite ends of a file can enclose a large unchanged middle.
    // Match rows in place, never as a bag of lines. No skipped or shortened rows here.
    private static func smallEdits(_ original:String, _ proposed:String, limit:Int) -> Bool {
        let old = original.split(omittingEmptySubsequences:false,whereSeparator:\.isNewline)
        let new = proposed.split(omittingEmptySubsequences:false,whereSeparator:\.isNewline)
        guard old.count == new.count else {return false}
        var remaining = limit
        for (a,b) in zip(old,new) where a != b {
            let left = String(a).filter { !$0.isWhitespace }
            let right = String(b).filter { !$0.isWhitespace }
            guard right.count >= left.count else {return false}
            if left.count == right.count {
                for (l,r) in zip(left,right) where l != r {remaining -= 1}
            } else {
                remaining -= right.count - unchangedEdges(left,right)
            }
            if remaining < 0 {return false}
        }
        return true
    }
}
