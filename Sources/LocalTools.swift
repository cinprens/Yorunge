import Foundation
import Darwin

struct LocalTool: Identifiable, Equatable, Codable {
    let id: UUID
    var name: String
    var aliases: [String]
    var root: URL?
    var path: String
    var purpose: String = ""
    var category: String?
    var numberCount: Int?
    var factory:FactoryRecipe?
    var bundled: Bool { category != nil }
    var calculator: Bool { id == Self.builtIn.id }

    fileprivate static let builtIn = LocalTool(
        id: UUID(uuidString:"02592DDE-46FB-4488-B6F1-FF12C442F7BA")!,
        name:"Hesap Makinesi", aliases:["hesap makinası","hesap","hesapla","calc","calculator"],
        root:nil, path:"",
        purpose:"Aritmetik ve yüzde hesabı. Girdi olarak 1250*18% gibi bir işlem ver. Sonucu hesaplama.")
}

enum LocalToolMatch: Equatable {
    case none
    case open(LocalTool, String)
    case unknown(String)
}

/// Local names and explicitly selected HTML entry points. The catalog never
/// scans folders, persists command input, or opens files while matching a draft.
struct LocalTools {
    private static let key = "local.yorunge.tools.v1"
    private static let sampleID=UUID(uuidString:"D13D1804-85E2-48AB-AA19-C6A11F81C015")!
    private static let removedSample="local.yorunge.tools.removedTextCounter"
    private static let favoritesKey="local.yorunge.tools.favorites"
    private static let hiddenKey="local.yorunge.tools.hidden"
    private let defaults: UserDefaults?
    private var pack = [LocalTool]()
    private(set) var favorites = Set<UUID>()
    private(set) var hidden = Set<UUID>()
    private(set) var items: [LocalTool] = [.builtIn]
    var calculator: LocalTool { items[0] }
    // Hidden tools are considered for duplicate prevention, never for routing.
    var registered:[LocalTool] {items + pack.filter{hidden.contains($0.id)}}
    private var names = [String:Int]()
    private var keywords = [Int:[String:Int]]()
    private var longestName = 1

    init(defaults: UserDefaults? = nil, sample:URL?=nil, manifest:URL?=nil, recipes:[FactoryRecipe]=[]) {
        self.defaults = defaults
        favorites=Set((defaults?.stringArray(forKey:Self.favoritesKey) ?? []).compactMap(UUID.init(uuidString:)))
        hidden=Set((defaults?.stringArray(forKey:Self.hiddenKey) ?? []).compactMap(UUID.init(uuidString:)))
        index(0)
        defer {
            if let sample,defaults?.bool(forKey:Self.removedSample) != true,
               !items.contains(where:{$0.id==Self.sampleID}) {
                let item=LocalTool(id:Self.sampleID,name:"Metin Ölçer",aliases:["kelime sayacı","karakter sayacı"],
                    root:sample.deletingLastPathComponent(),path:sample.lastPathComponent,
                    purpose:"Bir metindeki kelime, karakter ve satır sayısını bulur. Girdi olarak sadece sayılacak metni aynen ver.")
                if let clean=try? checked(item) {items.append(clean);index(items.count-1)}
            }
            for recipe in recipes {_ = try? addFactory(recipe)}
            if let manifest,manifest.isFileURL,let bytes=try? Data(contentsOf:manifest),
               let entries=try? JSONDecoder().decode([LocalTool].self,from:bytes) {
                let root=manifest.deletingLastPathComponent()
                for var tool in entries where tool.bundled && tool.root==nil && tool.factory==nil &&
                    tool.path.range(of:#"^[a-z]+-[a-z0-9-]+\.html$"#,options:.regularExpression) != nil {
                    tool.root=root
                    pack.append(tool)
                }
                loadPack()
            }
        }
        guard let data = defaults?.data(forKey:Self.key),
              let stored = try? JSONDecoder().decode([LocalTool].self,from:data) else {return}
        // Keep unavailable tools editable. Only check metadata on restore.
        // A disconnected disk or renamed file must not turn a local command
        // into a chat request.
        var seen = Set<UUID>()
        for tool in stored where !seen.contains(tool.id) {
            guard !tool.bundled,tool.factory==nil,let root = tool.root, Self.validLocation(root,tool.path),
                  let clean = try? checked(tool) else {continue}
            seen.insert(tool.id)
            if tool.calculator {items[0] = clean; index(0)}
            else {items.append(clean); index(items.count-1)}
        }
    }

    /// Only tested recipes enter this catalog. They have no file path, HTML
    /// loader or alias, and cannot replace even a hidden bundled tool.
    @discardableResult mutating func addFactory(_ recipe:FactoryRecipe) throws -> LocalTool {
        try recipe.validate()
        let key=Self.fold(recipe.name)
        guard !items.contains(where:{$0.id==recipe.id || $0.factory?.code==recipe.code && $0.factory?.labels==recipe.labels}),
              !pack.contains(where:{([$0.name]+$0.aliases).map(Self.fold).contains(key)}),
              !["arac fabrikasi","arac mutfagi","mutfak","yeni sohbet"].contains(key),
              resolve(recipe.name) == .none else {
            throw Problem("Bu araç veya adı zaten kayıtlı. Mevcut kayıt korundu.")
        }
        let item=try checked(LocalTool(id:recipe.id,name:recipe.name,aliases:[],root:nil,path:"",
            purpose:recipe.purpose,numberCount:recipe.labels.count,factory:recipe))
        items.append(item)
        index(items.count-1)
        return item
    }

    @discardableResult mutating func updateFactory(_ recipe:FactoryRecipe,replacing previous:FactoryRecipe) throws -> LocalTool {
        try recipe.validate()
        guard recipe.id==previous.id,recipe.name==previous.name,recipe.labels==previous.labels,
              let position=items.firstIndex(where:{$0.factory==previous}) else {
            throw Problem("Araç değişti. Önceki sürüm korundu.")
        }
        var item=items[position]
        item.factory=recipe
        item.purpose=recipe.purpose
        items[position]=try checked(item)
        index(position)
        return items[position]
    }

    private mutating func loadPack() {
        // Existing user registrations take precedence even after an update.
        var seen=Set(items.map(\.id))
        for var item in pack where !hidden.contains(item.id) && seen.insert(item.id).inserted {
            if names[Self.fold(item.name)] != nil {item.name += " · Yörünge"}
            item.aliases.removeAll {names[Self.fold($0)] != nil}
            if let clean=try? checked(item) {items.append(clean);index(items.count-1)}
        }
    }

    mutating func toggleFavorite(_ id:UUID) {
        if !favorites.insert(id).inserted {favorites.remove(id)}
        defaults?.set(favorites.map(\.uuidString),forKey:Self.favoritesKey)
    }

    mutating func restorePack() {
        hidden.removeAll()
        defaults?.removeObject(forKey:Self.hiddenKey)
        loadPack()
    }

    private static func fold(_ value: String) -> String {
        value.folding(options:[.widthInsensitive,.caseInsensitive,.diacriticInsensitive],
                      locale:Locale(identifier:"en_US_POSIX"))
            .replacingOccurrences(of:"ı",with:"i")
            .replacingOccurrences(of:"’",with:"'")
            .split(whereSeparator:\.isWhitespace).joined(separator:" ")
    }

    private static func visible(_ s: String) -> Bool {
        s.unicodeScalars.allSatisfy {
            !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0)
                && !$0.properties.isDefaultIgnorableCodePoint
        }
    }

    private static func validLocation(_ root: URL, _ path: String) -> Bool {
        guard root.isFileURL, root.baseURL == nil, ["","localhost"].contains(root.host ?? ""),
              root.user == nil, root.password == nil, root.port == nil, root.query == nil, root.fragment == nil,
              root.path.hasPrefix("/"), root.path != "/", root.path != NSHomeDirectory(),
              !root.pathComponents.contains(".."), visible(root.path), visible(path),
              PreviewFiles.mimeType(for:path) == "text/html",
              let parts = try? ProjectTools.components(path), parts.joined(separator:"/") == path else {return false}
        return true
    }

    /// Recheck the selected entry for every open, including after a restart.
    static func read(_ item: LocalTool) throws -> Data {
        guard let root = item.root, validLocation(root,item.path) else {
            throw Problem("Yerel bir klasörden görünür bir HTML veya HTM dosyası seç.")
        }
        let fd = try ProjectTools.openRoot(root)
        defer {close(fd)}
        var volume = statfs()
        guard fstatfs(fd,&volume) == 0, volume.f_flags & UInt32(MNT_LOCAL) != 0 else {
            throw Problem("Araç dosyasını bu Mac’teki yerel bir klasörden seç.")
        }
        return try PreviewFiles.read(root:root,path:item.path)
    }

    private func checked(_ candidate: LocalTool) throws -> LocalTool {
        guard candidate.purpose.utf8.count < 240, Self.visible(candidate.purpose),
              candidate.purpose.range(of:#"<\s*/?[a-zA-Z][^>]*>|```"#,options:.regularExpression) == nil else {
            throw Problem("Kullanım açıklamasını tek satır düz metin olarak yaz. En fazla 239 UTF-8 bayt kullanabilirsin.")
        }
        var labels = [candidate.name] + candidate.aliases
        // Restoring the built-in must remain possible without stealing a name
        // from another tool, even after the calculator has been customized.
        if candidate.calculator {labels += [LocalTool.builtIn.name] + LocalTool.builtIn.aliases}
        var result = [String](), used = Set<String>()
        for (i,raw) in labels.enumerated() {
            guard raw.utf8.count <= 80 else {
                throw Problem("Araç adı ve her takma ad en fazla 80 UTF-8 bayt olabilir.")
            }
            let name = raw.split(whereSeparator:\.isWhitespace).joined(separator:" ")
            if name.isEmpty && i>0 {continue}
            let key = Self.fold(name)
            guard Self.visible(raw), key.contains(where:{$0.isLetter || $0.isNumber}),
                  !key.contains("/"), !key.contains("\\") else {
                throw Problem("Araç adı ve takma adlar harf veya rakam içermeli. Eğik çizgi veya gizli karakter kullanma.")
            }
            guard !["arac","araclar","araclarim","araclari ac","tools"].contains(key) else {
                throw Problem("“\(name)” araç menüsü için ayrılmış. Başka bir ad seç.")
            }
            if let other = names[key], items[other].id != candidate.id {
                throw Problem("“\(name)” zaten “\(items[other].name)” aracı için kullanılıyor.")
            }
            if used.insert(key).inserted {result.append(name)}
        }
        var tool = candidate
        tool.name = result[0]
        tool.aliases = Array(result.dropFirst())
        tool.purpose = candidate.purpose.trimmingCharacters(in:.whitespaces)
        if tool.calculator && tool.purpose.isEmpty {tool.purpose = LocalTool.builtIn.purpose}
        return tool
    }

    private static func words(_ folded: String) -> [String] {
        folded.split{!$0.isLetter && !$0.isNumber}.map(String.init)
    }

    private mutating func index(_ offset: Int) {
        let item = items[offset]
        // Each word can vote once. Repeated aliases cannot inflate a score.
        var weights = [String:Int]()
        let detail=item.bundled ? item.purpose.components(separatedBy:" Örnek ").first! : item.purpose
        for word in Self.words(Self.fold(detail)) {weights[word] = 1}
        for label in [item.name] + item.aliases {
            let key = Self.fold(label)
            names[key] = offset
            for word in Self.words(key) {weights[word] = 3}
            longestName = max(longestName,key.split(separator:" ").count)
        }
        keywords[offset] = weights
    }

    /// A shortlist for the model, never an instruction to open a tool. Only
    /// user-visible metadata contributes. A path or HTML body is not a keyword.
    func catalog(for prompt: String) -> [LocalTool] {
        guard items.count > 32 else {return items}
        let words = Self.words(Self.fold(prompt))
        var terms = Set(words)
        // A request can name a tool with a Turkish case ending. Keep the
        // original word too, and do not use this expansion for direct opens.
        for word in words {
            for ending in ["ini","unu","nin","nun","ni","nu","yi","yu","in","un","i","u"]
                where word.hasSuffix(ending) {
                let stem = word.dropLast(ending.count)
                if stem.count >= 3 {terms.insert(String(stem))}
            }
        }
        terms.subtract(["arac","araci","bana","bir","bu","icin","ve","veya","lutfen","lazim","istiyorum"])
        let intent=terms.filter{$0.count >= 2 && $0.contains(where:\.isLetter)}
            .subtracting(["hesapla","hesaplar","hesabi","girdi","ornek","kac","ile","bulur","ne","ver","olarak"])
        let stems=Set(intent.lazy.filter{$0.count>=5}.map{$0.prefix(5)})
        var best = [(index:Int,score:Int)]()
        for i in items.indices.dropFirst() {
            let bundled=items[i].bundled
            let score = keywords[i]?.reduce(0) {sum,word in
                if !bundled {return sum + (terms.contains(word.key) ? word.value : 0)}
                if intent.contains(word.key) {return sum+word.value}
                // Include Turkish inflections in discovery, never in execution.
                if word.key.count >= 5 && stems.contains(word.key.prefix(5)) {return sum+1}
                return sum
            } ?? 0
            // Do not pad an unrelated chat with dozens of built-in examples.
            if bundled && score==0 {continue}
            // Keep only the top 31. Equal scores retain registration order.
            let place = best.firstIndex{$0.score < score} ?? best.count
            if place < 31 {
                best.insert((i,score),at:place)
                if best.count > 31 {best.removeLast()}
            }
        }
        return [calculator] + best.map{items[$0.index]}
    }

    private func persist() {
        guard let defaults else {return}
        let registered = items.filter{$0.root != nil && !$0.bundled}
        if registered.isEmpty {defaults.removeObject(forKey:Self.key)}
        else if let bytes = try? JSONEncoder().encode(registered) {defaults.set(bytes,forKey:Self.key)}
    }

    @discardableResult mutating func save(id: UUID?, name: String, aliases: [String],
                                         root: URL, path: String, purpose: String = "") throws -> LocalTool {
        let offset = id.flatMap {key in items.firstIndex{$0.id == key}}
        guard id == nil || offset != nil else {throw Problem("Düzenlemek istediğin araç artık kayıtlı değil.")}
        if let offset,items[offset].bundled || items[offset].factory != nil {
            throw Problem("Kendi uygulamanı ayrı bir adla ekleyebilirsin.")
        }
        let tool = try checked(LocalTool(id:id ?? UUID(),name:name,aliases:aliases,root:root,path:path,purpose:purpose))
        _ = try Self.read(tool)
        if let offset {
            let previous = items[offset]
            for label in [previous.name] + previous.aliases {names.removeValue(forKey:Self.fold(label))}
            items[offset] = tool
            index(offset)
        } else {
            items.append(tool)
            index(items.count-1)
        }
        persist()
        return tool
    }

    mutating func remove(_ id: UUID) {
        guard let i = items.firstIndex(where:{$0.id == id}) else {return}
        if items[i].bundled {
            hidden.insert(id)
            defaults?.set(hidden.map(\.uuidString),forKey:Self.hiddenKey)
        }
        if i != 0 && favorites.contains(id) {toggleFavorite(id)}
        if id==Self.sampleID {defaults?.set(true,forKey:Self.removedSample)}
        if i == 0 {items[0] = .builtIn} else {items.remove(at:i)}
        names.removeAll(keepingCapacity:true)
        keywords.removeAll(keepingCapacity:true)
        longestName = 1
        for i in items.indices {index(i)}
        persist()
    }

    func resolve(_ prompt: String) -> LocalToolMatch {
        let message = prompt.trimmingCharacters(in:.whitespacesAndNewlines)
        if message.hasPrefix("/") {return slash(message)}
        guard !message.isEmpty, Self.visible(message) else {return .none}
        let folded = Self.fold(message)
        if let i = names[folded] {return .open(items[i],"")}
        var text = folded.trimmingCharacters(in:CharacterSet(charactersIn:".!? "))
        if let i = names[text] {return .open(items[i],"")}

        // A tool name and the exact number of numeric values can run locally.
        // Use a colon for arbitrary text to avoid capturing ordinary prose.
        if let split=message.firstIndex(of:":"),let i=names[Self.fold(String(message[..<split]))],
           items[i].factory != nil {
            return .open(items[i],String(message[message.index(after:split)...].drop(while:\.isWhitespace)))
        }
        if let last=message.last,last.isNumber,
           case .open(let item,let values)?=shortcut(message[...]),item.bundled || item.factory != nil,let count=item.numberCount {
            let parts=values.split(whereSeparator:\.isWhitespace)
            if parts.count==count && parts.allSatisfy({
                $0.range(of:#"^[+-]?(?:[0-9]+[.,])?[0-9]+$"#,options:.regularExpression) != nil
            }) {return .open(item,parts.joined(separator:"|"))}
        }

        // No substring matches or implicit arguments in ordinary chat. Only
        // accept a whole registered name in a short, explicit opening request.
        if text.hasPrefix("lutfen ") {text.removeFirst("lutfen ".count)}
        if text.hasPrefix("bana ") {text.removeFirst("bana ".count)}
        if text.hasSuffix(" lutfen") {text.removeLast(" lutfen".count)}
        for action in ["ac","acar misin","acabilir misin","acsana","getir","getirir misin",
                       "getirebilir misin","goster","gosterir misin","calistir","baslat","lazim"] {
            guard text.hasSuffix(" "+action) else {continue}
            let target = String(text.dropLast(action.count+1))
            if let i = inflected(target) {return .open(items[i],"")}
        }
        return .none
    }

    private func inflected(_ target: String) -> Int? {
        if let i = names[target] {return i}
        // Accusative forms, e.g. kuru, sayacı, makinesini, döviz'i, hesabı.
        var matches = Set<Int>()
        for suffix in ["ni","nu","yi","yu","i","u"] where target.hasSuffix(suffix) {
            var base = target.dropLast(suffix.count)
            if base.last == "'" {base = base.dropLast()}
            if let i = names[String(base)] {matches.insert(i)}
            if let last = base.last, let hard = ["b":"p","d":"t","g":"k"][String(last)],
               let i = names[String(base.dropLast()) + hard] {matches.insert(i)}
        }
        return matches.count == 1 ? matches.first : nil
    }

    private func shortcut(_ query: Substring) -> LocalToolMatch? {
        // Longest whole name wins. Slice arguments from the original input,
        // preserving their case, punctuation, internal whitespace and accents.
        var selection: (Int,String.Index)?
        var cursor = query.startIndex
        for _ in 0..<longestName {
            guard cursor < query.endIndex else {break}
            let end = query[cursor...].firstIndex(where:\.isWhitespace) ?? query.endIndex
            if let i = names[Self.fold(String(query[..<end]))] {selection = (i,end)}
            cursor = query[end...].firstIndex(where:{!$0.isWhitespace || $0.isNewline}) ?? query.endIndex
            if cursor < query.endIndex && query[cursor].isNewline {break}
        }
        guard let (i,end) = selection else {return nil}
        return .open(items[i],String(query[end...].drop(while:\.isWhitespace)))
    }

    private func slash(_ message: String) -> LocalToolMatch {
        let body = message.dropFirst()
        guard let first = body.first, !first.isWhitespace else {return .none}
        let command = body.prefix(while:{!$0.isWhitespace})
        let token = Self.fold(String(command))
        if token == "arac" {
            let query = body.dropFirst(command.count).drop(while:\.isWhitespace)
            return shortcut(query) ?? shortcut(body) ?? .unknown(message)
        }
        if let match = shortcut(body) {return match}
        // An unknown slash command stays local, but a pasted absolute path
        // or code comment should remain available as ordinary chat text.
        guard token.first?.isLetter == true,
              token.allSatisfy({$0.isLetter || $0.isNumber || $0 == "-" || $0 == "_"}),
              !["users","system","volumes","applications","library","private","tmp","var",
                "usr","bin","sbin","etc","opt","dev","home","cores"].contains(token) else {return .none}
        return .unknown(message)
    }
}
