import Foundation

/// Expectations live outside the untrusted script. Every invocation uses the
/// same isolated helper as a normal run, with no test mode visible to the JS.
enum ToolQuality {
    private enum Contract {case potions, count, perimeter, area, generic}

    private static func contract(_ recipe:FactoryRecipe) -> Contract {
        func key(_ value:String) -> String {
            value.lowercased(with:Locale(identifier:"tr_TR")).split(whereSeparator:\.isWhitespace).joined(separator:" ")
        }
        let name=key(recipe.name),labels=recipe.labels.map(key)
        if name=="taşıma kapasitesi iksir sayısı",labels==["taşıma kapasitesi","iksir ağırlığı"] {
            return .potions
        }
        // Only exact signatures with numeric results define these operations.
        guard recipe.tests.allSatisfy({decimal($0.expected)}) else {return .generic}
        if name=="kutu adedi",labels==["kutu","adet"] {return .count}
        if labels==["en","boy"] {
            if ["çerçeve çevresi","dikdörtgen çevresi"].contains(name) {return .perimeter}
            if name=="dikdörtgen alanı" {return .area}
        }
        return .generic
    }

    private static func decimal(_ text:String) -> Bool {
        text.trimmingCharacters(in:.whitespaces).range(
            of:#"^[+-]?(?:[0-9]+(?:[.,][0-9]+)?|[.,][0-9]+)\z"#,options:.regularExpression) != nil
    }

    /// A timeout, crash, or sandbox failure is never evidence of input
    /// validation. Only an exception thrown inside a running script counts.
    private static func attempt(_ recipe:FactoryRecipe,_ args:[String]) async throws -> String? {
        try Task.checkCancellation()
        do {
            let result=try await recipe.run(args)
            try Task.checkCancellation()
            return result
        } catch let error as Problem where error.errorDescription=="Araç çalışırken hata oluştu. Girdileri ve sayı biçimini kontrol et." {
            try Task.checkCancellation()
            return nil
        }
    }

    static func verify(_ recipe:FactoryRecipe) async throws -> Int {
        do {
            try await recipe.verify()
            var count=recipe.allTests.count
            for test in recipe.tests {
                let args=try recipe.arguments(test.input)
                let repeated=try await attempt(recipe,args)
                guard let repeated,repeated.utf8.elementsEqual(test.expected.utf8) else {
                    throw Problem("Aynı girdi tekrarlandığında sonuç değişti. Yalnızca verilen alanları kullan.")
                }
                count+=1
            }

            // The application must reject missing fields before running JS.
            let first=try recipe.arguments(recipe.tests[0].input)
            for bad in [Array(first.dropLast()),["  "]+Array(first.dropFirst())] {
                try Task.checkCancellation()
                guard (try? recipe.validateArguments(bad))==nil else {
                    throw Problem("Eksik veya boş alan kabul edildi.")
                }
                count+=1
            }

            let rule=contract(recipe)
            switch rule {
            case .potions: count+=try await checkPotions(recipe)
            case .count,.area,.perimeter:
                for (a,b) in [(7,12),(1,1),(9,4)] {
                    let expected=rule == .perimeter ? 2*(a+b):a*b
                    guard let value=try await attempt(recipe,[String(a),String(b)]),decimal(value),
                          Decimal(string:value.trimmingCharacters(in:.whitespaces).replacingOccurrences(of:",",with:"."),
                                  locale:Locale(identifier:"en_US_POSIX"))==Decimal(expected) else {
                        throw Problem("Bağımsız hesap kontrolünde \(a) ve \(b) için \(expected) bekleniyor. Formülü ve girdi sırasını kontrol et.")
                    }
                    count+=1
                }
            case .generic: count+=try await checkVariations(recipe,first)
            }
            try Task.checkCancellation()
            return count
        } catch is CancellationError {
            throw CancellationError()
        } catch let problem as Problem {
            throw problem
        } catch {
            // Never forward process paths, input values or OS diagnostics to a model.
            try Task.checkCancellation()
            throw Problem("Korumalı çalıştırıcı denetimi tamamlayamadı.")
        }
    }

    /// An unknown tool may legitimately reject a synthetic value. Compare
    /// repeatability of acceptance/rejection and of any returned bytes.
    private static func checkVariations(_ recipe:FactoryRecipe,_ first:[String]) async throws -> Int {
        let second=try recipe.arguments(recipe.tests[1].input)
        let numeric=zip(first,second).map{decimal($0.0) && decimal($0.1)}
        var probes=[[String]]()
        for variant in 0...2 {
            var args=first
            let i=variant % args.count
            args[i]=numeric[i] ? ["0","2,5","17"][variant]:["İğne ve iplik","A\nB","007"][variant]
            if args != first,args != second,!probes.contains(args) {probes.append(args)}
        }
        for args in probes {
            let output=try await attempt(recipe,args)
            let repeatOutput=try await attempt(recipe,args)
            guard output.map({Data($0.utf8)})==repeatOutput.map({Data($0.utf8)}) else {
                throw Problem("Yeni bir girdi iki denemede farklı sonuç verdi. İşlem aynı girdide hep aynı sonucu üretmeli.")
            }
            if let output,numeric.allSatisfy({$0}),
               output.range(of:#"(?i)^\s*(?:[+-]?(?:nan|infinity)|undefined|\[object Object\])\s*$"#,options:.regularExpression) != nil {
                throw Problem("Sayısal sınama geçersiz bir sonuç döndürdü. Tanımsız durumlarda girdiyi reddet.")
            }
        }
        return probes.count
    }

    private static func potionResult(_ count:String,_ remainder:String) -> String {
        "\(count) tam iksir sığar, kapasiteden \(remainder) birim boş kalır."
    }

    private static func checkPotions(_ recipe:FactoryRecipe) async throws -> Int {
        // Fixed exact decimal oracles, independent of the JS implementation.
        let cases=[
            ("0,3","0,1","3","0"),("1037","12","86","5"),("0","7","0","0"),
            ("5","8","0","5"),("1.23","0.1","12","0,03"),("1,2","0.25","4","0,2"),
            ("0.29999999999999999999","0.1","2","0,09999999999999999999"),
            ("9007199254740993","2","4503599627370496","1")
        ]
        for (cap,weight,n,rest) in cases {
            guard try await attempt(recipe,[cap,weight])==potionResult(n,rest) else {
                throw Problem("İksir kontrolü başarısız. \(cap) kapasite ve \(weight) ağırlık için \(n) tam iksir ve \(rest) kalan bekleniyor. Ondalıkları ortak ölçekte tam sayılarla işle.")
            }
        }
        let invalid=[["-1","5"],["7","0"],["8","-1"],["5","abc"]]
        for args in invalid {
            guard try await attempt(recipe,args)==nil else {
                throw Problem("Negatif kapasite, sıfır veya negatif ağırlık ve sayı olmayan değerler hata vermeli.")
            }
        }
        return cases.count+invalid.count
    }

    /// A candidate is a proposal only. All existing and new reference checks
    /// must still pass through the normal sandbox before the caller saves it.
    static func repair(_ recipe:FactoryRecipe) -> FactoryRecipe? {
        guard (try? recipe.validate()) != nil else {return nil}
        let rule=contract(recipe)
        var new=recipe
        switch rule {
        case .generic: return nil
        case .potions:
            guard recipe.tests.allSatisfy({
                $0.expected.range(of:#"^[0-9]+ tam iksir sığar, kapasiteden [0-9]+(?:,[0-9]+)? birim boş kalır\.\z"#,
                                  options:.regularExpression) != nil
            }) else {return nil}
            new.code=Self.exactPotions
        case .area,.perimeter,.count:
            guard let code=arithmeticRepair(recipe,rule) else {return nil}
            new.code=code
        }
        return new.code==recipe.code ? nil:new
    }

    private static func arithmeticRepair(_ recipe:FactoryRecipe,_ rule:Contract) -> String? {
        // The small decimal check is deliberately bounded for exact Swift
        // Decimal multiplication. The generated JS handles larger inputs.
        func value(_ text:String) -> Decimal? {
            guard decimal(text),text.utf8.count<=18 else {return nil}
            return Decimal(string:text.trimmingCharacters(in:.whitespaces).replacingOccurrences(of:",",with:"."),
                           locale:Locale(identifier:"en_US_POSIX"))
        }
        for test in recipe.allTests {
            guard let args=try? recipe.arguments(test.input),let a=value(args[0]),let b=value(args[1]),
                  a>=0,b>=0,let expected=value(test.expected),
                  expected==(rule == .perimeter ? 2*(a+b):a*b) else {return nil}
            if rule == .count,!args.allSatisfy({$0.range(of:#"^\+?[0-9]+\z"#,options:.regularExpression) != nil}) {
                return nil
            }
        }
        let separator=recipe.allTests.contains{$0.expected.contains(",")} ? "," : "."
        let operation:String
        switch rule {
        case .count:
            operation="if (places !== 0) throw new TypeError();\nreturn (a * b).toString();"
        case .area:
            operation="return render(a * b, 2 * places, '\(separator)');"
        case .perimeter:
            operation="return render(2n * (a + b), places, '\(separator)');"
        default:return nil
        }
        return scaledIntegers+"\n"+operation
    }

    // Never convert decimal input to a JS Number. Even the comparison just
    // below an exact multiple can be wrong after binary rounding.
    private static let scaledIntegers = #"""
    const parts = args.map(value => {
        const raw = value.trim();
        if (!/^\+?(?:\d+(?:[.,]\d+)?|[.,]\d+)$/.test(raw)) throw new TypeError();
        const [whole, fraction = ""] = raw.replace(/^\+/, "").split(/[.,]/);
        return [BigInt(whole + fraction), fraction.length];
    });
    const places = Math.max(parts[0][1], parts[1][1]);
    const [a, b] = parts.map(([digits, scale]) => digits * 10n ** BigInt(places - scale));
    function render(value, width, separator) {
        const left = value.toString().padStart(width + 1, "0");
        const fraction = width ? left.slice(-width).replace(/0+$/, "") : "";
        return left.slice(0, left.length - width) + (fraction ? separator + fraction : "");
    }
    """#

    private static let exactPotions = scaledIntegers+"\n"+#"""
    if (b <= 0n) throw new RangeError();
    const rest = render(a % b, places, ",");
    return (a / b).toString() + " tam iksir sığar, kapasiteden " + rest + " birim boş kalır.";
    """#
}
