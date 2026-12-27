import Foundation

/// A confidence score can select a candidate, never its arguments. Parse only
/// complete requests. Preserve decimal commas and bind values to schema order.
enum ToolPhrases {
    static func explicit(_ text:String, items:[LocalTool]) -> LocalToolMatch {
        guard text.utf8.count <= 384, text.utf8.contains(where:{(48...57).contains($0)}),
              let request = Request(text) else {return .none}
        // A visible tool must be the only complete match. A second matching
        // schema is ambiguous even if one happens to appear first in the menu.
        var match:LocalToolMatch = .none
        for tool in items where accepts(request.values, tool:tool) {
            guard let args = request.arguments(for:tool, semantic:false) else {continue}
            guard match == .none else {return .none}
            match = .open(tool,args.joined(separator:"|"))
        }
        // Only the full visible catalog can prove that shortening a name
        // is safe. Do not repeat this fallback for one semantic candidate.
        guard match == .none, request.values.count == 2, let subject = request.subject,
              inflection(subject,of:"iksir sayisi") else {return match}
        let candidates = items.filter { item in
            ([item.name]+item.aliases).contains { label in
                let key = folded(label)
                return key.hasSuffix(" iksir sayisi") || inflection(subject,of:key)
            }
        }
        guard candidates.count == 1, let tool = candidates.first,
              folded(tool.name).hasSuffix(" iksir sayisi"),
              tool.factory?.labels.map(folded) == ["tasima kapasitesi","iksir agirligi"],
              accepts(request.values,tool:tool),
              request.values[1].contains(where:{"123456789".contains($0)}) else {return .none}
        return .open(tool,request.values.joined(separator:"|"))
    }

    /// Called only for a single high-confidence candidate. Never send text or
    /// inferred values to a user-registered HTML document.
    static func semantic(_ text:String, tool:LocalTool) -> LocalToolMatch {
        guard !tool.calculator, tool.factory != nil || tool.bundled,
              let request = Request(text) else {return .none}
        if request.values.isEmpty {
            guard let subject = request.opening, describes(tool,subject) else {return .none}
            return .open(tool,"")
        }
        guard accepts(request.values,tool:tool),
              let args = request.arguments(for:tool,semantic:true) else {return .none}
        return .open(tool,args.joined(separator:"|"))
    }

    private static func accepts(_ values:[String], tool:LocalTool) -> Bool {
        guard !tool.calculator, !values.isEmpty else {return false}
        if let recipe = tool.factory {
            // Factory labels are free text. Require numeric evidence in both
            // independent examples before assigning positional values.
            return tool.root == nil && recipe.labels.count == values.count && recipe.tests.count == 2 &&
                recipe.tests.allSatisfy { check in
                    guard let args = try? recipe.arguments(check.input) else {return false}
                    return args.allSatisfy(number)
                }
        }
        return tool.bundled && tool.numberCount == values.count
    }

    private static func number(_ word:String) -> Bool {
        // Exclude grouped thousands, signs/operators, padded identifiers,
        // phone-sized strings and non-decimal notation.
        word.range(of:#"^(?:0|[1-9][0-9]{0,8})(?:[.,][0-9]{1,12})?\z"#,options:.regularExpression) != nil &&
        word.range(of:#"^[1-9][0-9]{0,2}\.[0-9]{3}$"#,options:.regularExpression) == nil
    }

    private static func folded(_ text:String) -> String {
        text.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:Locale(identifier:"en_US_POSIX"))
            .replacingOccurrences(of:"ı",with:"i").replacingOccurrences(of:"’",with:"'")
    }

    // Matching is literal, including when a name was supplied by a recipe.
    private static func inflection(_ word:String, of base:String) -> Bool {
        if word == base {return true}
        guard word.hasPrefix(base) else {return false}
        var suffix = word.dropFirst(base.count)
        if suffix.first == "'" {suffix = suffix.dropFirst()}
        return ["i","u","yi","yu","ni","nu","in","un","nin","nun"].contains(suffix)
    }

    private static func names(_ tool:LocalTool, match subject:String) -> Bool {
        ([tool.name]+tool.aliases).contains {inflection(subject,of:folded($0))}
    }

    private static func describes(_ tool:LocalTool, _ subject:String) -> Bool {
        if names(tool,match:subject) {return true}
        // Allow case endings inside the phrase ("kutunun hacmini") or
        // dropping generic words, but never unconsumed chat or another task.
        let words = subject.split(separator:" ").map(String.init)
        guard !words.isEmpty, Set(words).count == words.count else {return false}
        return ([tool.name]+tool.aliases).contains { label in
            var terms = folded(label).split(separator:" ").map(String.init)
            if terms.count == words.count+1, let last = terms.last,
               ["hesabi","araci","hesaplayici"].contains(last) {terms.removeLast()}
            return words.count == terms.count && zip(words,terms).allSatisfy {inflection($0,of:$1)}
        }
    }

    private struct Request {
        let values:[String]
        let shape:String
        let body:String?

        init?(_ raw:String) {
            guard raw.utf8.count <= 384, raw.unicodeScalars.allSatisfy({
                !$0.properties.isDefaultIgnorableCodePoint &&
                    ($0.properties.isAlphabetic || "0123456789 '’%.,?!:".unicodeScalars.contains($0))
            }) else {return nil}
            // MBps and Mbps differ by a factor of eight.
            guard !raw.contains("Bps") else {return nil}
            var text = folded(raw).trimmingCharacters(in:.whitespaces)
            if let last = text.last, "?!.".contains(last) {text.removeLast()}
            // Clause commas are allowed before another label, never to
            // silently reinterpret two adjacent digits as separate values.
            text = text.replacingOccurrences(of:#"(?<=[a-z]),(?= )|(?<=[0-9]),(?= +[a-z])"#,with:"",options:.regularExpression)
                .replacingOccurrences(of:#"(?<=[a-z]):(?= *[0-9])"#,with:" ",options:.regularExpression)
                .replacingOccurrences(of:#"(?<=[0-9])(?=(?:fps|tl|sn|saniye)\b)"#,with:" ",options:.regularExpression)
            var tokens = [String](), numbers = [String]()
            for part in text.split(separator:" ") {
                let percent = part.hasPrefix("%")
                let word = String(percent ? part.dropFirst() : part)
                if number(word) {
                    guard numbers.count < 6 else {return nil}
                    if percent {tokens.append("yuzde")}
                    tokens.append("#")
                    numbers.append(word)
                } else {
                    guard !percent, word.range(of:#"^[a-z]+(?:'[a-z]+)?$"#,options:.regularExpression) != nil
                    else {return nil}
                    tokens.append(word)
                }
            }
            guard tokens.count <= 24 else {return nil}
            if numbers.count >= 3 {
                for start in 0...(numbers.count-3) {
                    if let a = Int(numbers[start]),let b = Int(numbers[start+1]),let c = Int(numbers[start+2]),
                       (1...31).contains(b) && ((1...31).contains(a) && (1900...2100).contains(c) ||
                                               (1900...2100).contains(a) && (1...31).contains(c)) {return nil}
                }
            }
            for polite in ["abi","lutfen","bana"] where tokens.first == polite {tokens.removeFirst()}
            if tokens.last == "lutfen" {tokens.removeLast()}
            values = numbers
            let phrase = tokens.joined(separator:" ")
            shape = phrase
            if let ending = phrase.range(of:#" (?:hesapla|hesaplar misin|hesaplayabilir misin|hesaplasana|bul|bulur musun|(?:kac|ne kadar)(?: eder| olur| tutar| yapar)?|calistir)$"#,options:.regularExpression) {
                body = String(phrase[..<ending.lowerBound])
            } else if phrase.hasPrefix("hesapla ") {
                body = String(phrase.dropFirst("hesapla ".count))
            } else {body = nil}
        }

        var opening:String? {
            guard let ending = shape.range(of:#" (?:araci(?:ni)? )?(?:ac|acar misin|acabilir misin|getir|getirir misin|calistir)$"#,options:.regularExpression)
            else {return nil}
            return String(shape[..<ending.lowerBound])
        }

        // A unit-bearing shortcut must still name the right bundled tool.
        // Never strip these units from arbitrary positional arguments.
        var typedName:(name:String,path:String)? {
            guard let body else {return nil}
            for (path,pattern) in [
                ("gun-kdv.html",#" #(?: tl| lira)? yuzde #$"#),
                ("oyun-drop.html",#" yuzde # #(?: deneme| denemede)?$"#),
                ("std-kare.html",#" # (?:saniye|sn) # fps$"#),
                ("std-video.html",#" # (?:saniye|sn) # mbps # kbps$"#)
            ] {
                if let units = body.range(of:pattern,options:.regularExpression) {
                    return (String(body[..<units.lowerBound]),path)
                }
            }
            return nil
        }

        // One contiguous positional block and one whole noun phrase, in
        // either order. Do not discard other text to make a name fit.
        var subject:String? {
            guard let body, !values.isEmpty else {return nil}
            let block = Array(repeating:"#",count:values.count).joined(separator:" ")
            if body.hasPrefix(block+" ") {
                let tail = String(body.dropFirst(block.count+1))
                return tail.replacingOccurrences(of:#"^(?:ile|icin|olan) "#,with:"",options:.regularExpression)
            }
            let phrase = body.replacingOccurrences(of:#" (?:ile|icin)$"#,with:"",options:.regularExpression)
            guard phrase.hasSuffix(" "+block) else {return nil}
            return String(phrase.dropLast(block.count+1))
                .replacingOccurrences(of:#" (?:ile|icin)$"#,with:"",options:.regularExpression)
        }

        func arguments(for tool:LocalTool, semantic:Bool) -> [String]? {
            if let recipe = tool.factory {
                let labels = recipe.labels.map(ToolPhrases.folded)
                if let args = recipeUnits(labels, name:folded(recipe.name), semantic:semantic) {return args}
                if let args = labeled(labels,tool:tool) {return args}
            } else if let args = bundledUnits(tool.path) {return args}
            let typed = typedName
            guard let subject = typed?.name ?? self.subject,
                  typed == nil || tool.bundled && tool.path == typed?.path,
                  semantic ? describes(tool,subject) : names(tool,match:subject) else {return nil}
            return values
        }

        private func matches(_ pattern:String) -> Bool {
            shape.range(of:"^(?:"+pattern+")$",options:.regularExpression) != nil
        }

        // Only complete clauses can determine roles. Never pick a capacity,
        // weight, price, percentage or duration based on numerical magnitude.
        private func recipeUnits(_ labels:[String],name:String,semantic:Bool) -> [String]? {
            guard labels.count == 2 else {return nil}
            if let capacity = labels.firstIndex(where:{["tasima kapasitesi","kapasite","bos kapasite","kalan kapasite","bos agirlik","bos yer"].contains($0)}),
               ["iksir agirligi","pot agirligi","birim agirlik","tek iksir agirligi","agirlik"].contains(labels[1-capacity]),
               (name+" "+labels.joined(separator:" ")).split(separator:" ").contains(where:{["iksir","pot"].contains($0)}) {
                let space = #"(?:cantamda |cantada |envanterimde )?(?:# (?:bos yer(?:im)?|bos alan(?:im)?|(?:bos |tasima )?kapasite(?:m|ye)?|bos agirlik)(?: var| kaldi| varsa)?|(?:tasima |bos )?kapasite(?:m|si)? #(?: ise)?)"#
                let unit = #"(?:(?:bir |her )?(?:iksirin|potun)|(?:bir |her )(?:iksir|pot)|(?:iksir|pot) basina)"#
                let weight = "(?:(?:"+unit+" )?" +
                    #"(?:tanesi )?# (?:agirlik|agirliginda|agirligindaki)(?: olan)?(?: iksirden| pottan)?"# +
                    #"|(?:bir )?(?:iksir|iksirin|pot|potun) agirligi #(?: ise)?|(?:agirligi|tanesi) # olan (?:iksirden|pottan))"#
                let ask = #"kac (?:tane |adet )?(?:iksir |pot )?(?:sigar|alirim|alabilirim|tasirim|tasiyabilirim|sigdirabilirim)"#
                let direct = matches(space+" "+weight+" "+ask)
                let items:Set<Substring> = ["iksir","iksirden","iksirin","pot","pottan","potun"]
                guard direct || matches(weight+" "+space+" "+ask),
                      shape.split(separator:" ").contains(where:items.contains)
                else {return nil}
                let weightValue = values[direct ? 1 : 0]
                guard weightValue.contains(where:{"123456789".contains($0)}) else {return nil}
                return (capacity == 0) == direct ? values : values.reversed()
            }
            guard let body else {return nil}
            if let boxes = labels.firstIndex(where:{["kutu","kutu sayisi","koli","koli sayisi"].contains($0)}),
               ["adet","parca","parca sayisi","kutu basina adet","koli basina adet"].contains(labels[1-boxes]),
               values.allSatisfy({Int($0) != nil}) {
                let direct = body.range(of:#"^# (?:kutuda|kolide|kutu|koli)(?: var)? (?:her birinde |her kutuda |her kolide )?# (?:adet|parca|urun)(?: var)? toplam$"#,options:.regularExpression) != nil
                guard direct || body.range(of:#"^(?:her |bir )?(?:kutuda|kolide) # (?:adet|parca|urun)(?: var)? # (?:kolide|kutuda|koli|kutu) toplam$"#,options:.regularExpression) != nil else {return nil}
                return (boxes == 0) == direct ? values : values.reversed()
            }
            if semantic, name.contains("indirim"), ["fiyat","tutar","ilk fiyat","fiyat (tl)","tutar (tl)"].contains(labels[0]),
               ["oran","indirim orani","indirim (%)","oran (%)"].contains(labels[1]),
               body.range(of:#"^# (?:tl|tl'ye|lira) yuzde # indirim(?:i|li fiyat)?$"#,options:.regularExpression) != nil {return values}
            return nil
        }

        private func bundledUnits(_ path:String) -> [String]? {
            switch path {
            case "std-kare.html":
                let seconds = #"# (?:sn|saniye|saniyelik)(?: video| animasyon)?"#
                let output = #"(?: olursa| ile| video| animasyon)? kac kare(?: eder| olur| yapar| cikar)?"#
                if matches(seconds+" # fps"+output) {return values}
                if matches("# fps(?: ile| hizinda)? "+seconds+output) {return values.reversed()}
            case "std-video.html":
                if matches(#"# (?:sn|saniye|saniyelik) # mbps(?: video)? # kbps(?: ses)?(?: video| kayit)? kac (?:mb|megabayt)(?: eder| olur| tutar| yer tutar)?"#) {return values}
            case "gun-kdv.html":
                guard let body else {return nil}
                if body.range(of:#"^# (?:tl|tl'ye|tl'nin|lira|liranin) yuzde # kdv(?:'yi|si|'si| dahil| haric)?$"#,options:.regularExpression) != nil {return values}
                let rate = #"(?:yuzde # kdv(?: ile| dahil| haric)?|kdv(?: orani)? yuzde #)"#
                if body.range(of:"^"+rate+" (?:tutar )?# (?:tl|lira)$",options:.regularExpression) != nil ||
                   body.range(of:#"^yuzde # # (?:tl|lira) kdv(?: dahil| haric)?$"#,options:.regularExpression) != nil {return values.reversed()}
            case "oyun-drop.html":
                guard let body else {return nil}
                let chance = #"yuzde #(?: sansla| ihtimalle| oranla)?"#
                let output = #" (?:drop|dusme|esya dusme|kart dusme|kart cikma) (?:ihtimali|olasiligi|sansi)(?:m)?"#
                if body.range(of:"^"+chance+" # denemede"+output+"$",options:.regularExpression) != nil {return values}
                if body.range(of:"^# denemede "+chance+output+"$",options:.regularExpression) != nil {return values.reversed()}
            default: break
            }
            return nil
        }

        /// Consume every word. A generated label is literal data, never a
        /// pattern or an instruction. Only one assignment may cover all fields.
        private func labeled(_ labels:[String], tool:LocalTool) -> [String]? {
            guard let body, labels.allSatisfy({ $0.range(of:#"^[a-z]+(?: [a-z]+)*$"#,options:.regularExpression) != nil })
            else {return nil}
            let words = body.split(separator:" ").map(String.init)
            let fields = labels.map { $0.split(separator:" ").map(String.init) }
            guard words.count >= fields.reduce(values.count,{ $0 + $1.count }) else {return nil}
            var candidates = labels.count > 1 ? [words] : []
            // The subject may surround the fields, as in "kutunun eni 5
            // boyu 4 yüksekliği 3 hacmi kaç". A lone field needs a subject.
            let lengths = Set(([tool.name]+tool.aliases).map { $0.split(separator:" ").count })
            for length in lengths where length > 0 && length < words.count {
                for left in 0...length {
                    let right = length - left
                    let subject = (words.prefix(left) + words.suffix(right)).joined(separator:" ")
                    guard describes(tool,subject) else {continue}
                    var rest = Array(words.dropFirst(left).dropLast(right))
                    if rest.first == "icin" {rest.removeFirst()}
                    if rest.last == "ile" {rest.removeLast()}
                    candidates.append(rest)
                }
            }

            func fieldWord(_ word:String, _ term:String) -> Bool {
                if inflection(word,of:term) {return true}
                // Softening before the possessive suffix, e.g. yüksekliği.
                guard let last = term.last,let soft = ["k":"g","p":"b","t":"d"][String(last)] else {return false}
                let stem = String(term.dropLast()) + soft
                return word == stem+"i" || word == stem+"u"
            }

            func bind(_ tokens:[String], labelFirst:Bool) -> [String]? {
                var input = tokens[...]
                var ordered = [String](repeating:"",count:fields.count)
                for i in values.indices {
                    if i > 0 && input.first == "ve" {input = input.dropFirst()}
                    if !labelFirst {
                        guard input.first == "#" else {return nil}
                        input = input.dropFirst()
                    }
                    let matches = fields.indices.filter { j in
                        let field = fields[j]
                        return input.count >= field.count && zip(input,field).allSatisfy(fieldWord)
                    }
                    guard matches.count == 1, let j = matches.first, ordered[j].isEmpty else {return nil}
                    input = input.dropFirst(fields[j].count)
                    if labelFirst {
                        if input.first == "yuzde",["oran","orani","yuzde"].contains(fields[j].last ?? "") {
                            input = input.dropFirst()
                        }
                        guard input.first == "#" else {return nil}
                        input = input.dropFirst()
                    }
                    ordered[j] = values[i]
                }
                return input.isEmpty ? ordered : nil
            }

            var assignments = Set<[String]>()
            for candidate in candidates {
                if let assignment = bind(candidate,labelFirst:candidate.first != "#") {assignments.insert(assignment)}
            }
            return assignments.count == 1 ? assignments.first : nil
        }
    }
}
