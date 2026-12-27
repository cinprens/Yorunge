import Foundation

/// Only a whole arithmetic request can leave the chat path. Calculator keys
/// use the same grammar directly, without chat words or date/phone heuristics.
struct LocalCalculation: Sendable {
    let expression: String
    let rawResult: String?
    let error: String?
    var result: String? { rawResult?.replacingOccurrences(of: ".", with: ",") }

    private static let posix = Locale(identifier: "en_US_POSIX")
    private static let tr = Locale(identifier: "tr_TR")

    static func parse(_ prompt: String) -> LocalCalculation? {
        guard prompt.utf8.count <= 512, prompt.utf8.contains(where: { (48...57).contains($0) }) else { return nil }
        var text = prompt.precomposedStringWithCanonicalMapping.lowercased(with: tr)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‘", with: "'")
            .replacingOccurrences(of: "−", with: "-")
        // Strip only known framing at the edges. Never search a longer prompt
        // for a numerical substring, even when it contains an arithmetic error.
        text = text.replacingOccurrences(of: #"^(?:hesapla|hesaplar mısın|hesaplar misin)(?: *: *| +)"#,
                                         with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: #" *(?:= *)?(?:(?:sonucu *)?(?:kaç|kac|kaçtır|ne kadar|nedir|ne eder|ne yapar)(?: tl| ₺)?(?: eder| yapar)?|hesapla|hesaplar mısın|hesaplar misin)? *\??$"#,
                                         with: "", options: .regularExpression)
        guard !looksLikeIdentifier(text) else { return nil }

        // "2500 TL’nin yüzde 20’si" is a multiplication, with the percentage
        // written as a postfix operator so the keypad can replay the formula.
        let percentage = #"^([+-]?[0-9.,]+) *(?:tl|₺)? *'?n?[ıiuü]n *(?:%|yüzde|yuzde) *([0-9.,]+)(?: *'?s?[ıiuü](?:n[ıiuü])?)?(?: *tl| *₺)?$"#
        if text.range(of: percentage, options: .regularExpression) != nil {
            // In a Turkish currency phrase, 1.250 TL denotes 1250. A lone
            // decimal point on the keypad always remains a decimal point.
            let money = #"^[+-]?[1-9][0-9]{0,2}(?:\.[0-9]{3})+(?:,[0-9]+)? *(?:tl|₺)"#
            if let range = text.range(of: money, options: .regularExpression) {
                text.replaceSubrange(range, with: text[range].filter { $0 != "." })
            }
            text = text.replacingOccurrences(of: percentage, with: "$1*$2%", options: .regularExpression)
        }
        for (word, symbol) in [("artı|arti", "+"), ("eksi|eksı", "-"), ("çarpı|carpi", "*"),
                               ("bölü|bolu", "/"), ("yüzde|yuzde", "%")] {
            text = text.replacingOccurrences(of: #"(?<!\p{L})(?:"# + word + #")(?!\p{L})"#,
                                             with: symbol, options: .regularExpression)
        }
        return calculate(text, requireOperation: true)
    }

    static func evaluate(_ expression: String) -> LocalCalculation? {
        calculate(expression, requireOperation: false)
    }

    private static func looksLikeIdentifier(_ text: String) -> Bool {
        let compact = text.replacingOccurrences(of: " ", with: "")
        if text.hasPrefix("0x") { return true }
        let year = #"(?:19|20)[0-9]{2}"#
        let month = #"(?:0?[1-9]|1[0-2])"#
        let day = #"(?:0?[1-9]|[12][0-9]|3[01])"#
        let dates = [
            "^\(year)([/-])\(month)\\1\(day)$",
            "^\(year)-(?:0[1-9]|1[0-2])$",
            "^\(day)([/-])\(month)\\1(?:\(year)|[0-9]{2})$",
            "^\(month)/\(day)/\(year)$",
            "^\(month)/\(year)$",
            "^\(year)-\(year)$"
        ]
        if dates.contains(where: { compact.range(of: $0, options: .regularExpression) != nil }) { return true }
        if compact.range(of: #"^(?:\+?90-?|0)?5(?:-?[0-9]){9}$"#, options: .regularExpression) != nil { return true }
        let phone = #"^(?:\+?[0-9]{1,3}-?)?\(?0?[0-9]{3}\)?-?[0-9]{3}-(?:[0-9]{4}|[0-9]{2}-[0-9]{2})$"#
        return compact.range(of: phone, options: .regularExpression) != nil
            || compact.range(of: #"^[0-9]{3}-[0-9]{4}$"#, options: .regularExpression) != nil
    }

    private static func calculate(_ text: String, requireOperation: Bool) -> LocalCalculation? {
        guard !text.isEmpty, text.utf8.count <= 512 else { return nil }
        let source = text.replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "x", with: "*").replacingOccurrences(of: "X", with: "*")
            .replacingOccurrences(of: "÷", with: "/").replacingOccurrences(of: "−", with: "-")
        var parser = Parser(input: Array(source))
        guard let value = parser.sum(depth: 0), parser.next == nil,
              !requireOperation || parser.hasOperation else { return nil }
        if let error = parser.error {
            return Self(expression: parser.formula, rawResult: nil, error: error)
        }
        var number = value.amount
        var result = NSDecimalString(&number, posix)
        // Keep tiny nonzero quantities visible. Round repeating fractions only
        // after the entire operation, so 1 / 3 * 3 can display as 1.
        if parser.divided, let point = result.firstIndex(of: ".") {
            let zeros = result[result.index(after: point)...].prefix(while: { $0 == "0" }).count
            var rounded = Decimal()
            NSDecimalRound(&rounded, &number, zeros + 16, .plain)
            result = NSDecimalString(&rounded, posix)
        }
        // A displayed value must itself be valid as the next keypad operand.
        guard fitsOperand(result) else {
            return Self(expression: parser.formula, rawResult: nil, error: "Sonuç hesap makinesinin sınırını aşıyor.")
        }
        return Self(expression: parser.formula, rawResult: result, error: nil)
    }

    private static func fitsOperand(_ raw: String) -> Bool {
        if let dot = raw.firstIndex(of: "."), raw[dot...].count > 129 { return false }
        return raw.filter(\.isNumber).drop(while: { $0 == "0" }).count <= 38
    }

    private struct Value {
        var amount: Decimal
        var percent = false
    }

    private struct Parser {
        let input: [Character]
        var index = 0
        var formula = ""
        var hasOperation = false
        var divided = false
        var error: String?

        var next: Character? {
            mutating get {
                while index < input.count && input[index].isWhitespace { index += 1 }
                return index < input.count ? input[index] : nil
            }
        }
        mutating func take(_ c: Character) -> Bool {
            guard next == c else { return false }
            index += 1
            formula.append(c)
            return true
        }

        mutating func sum(depth: Int) -> Value? {
            guard var value = product(depth: depth) else { return nil }
            while let op = next, op == "+" || op == "-" {
                _ = take(op)
                guard let rhs = product(depth: depth) else { return nil }
                // As on a desk calculator, 200 + 10% means 200 + 20.
                let delta = rhs.percent ? apply("*", value.amount, rhs.amount) : rhs.amount
                value = Value(amount: apply(op, value.amount, delta))
            }
            return value
        }

        mutating func product(depth: Int) -> Value? {
            guard var value = factor(depth: depth) else { return nil }
            while let op = next, op == "*" || op == "/" {
                _ = take(op)
                guard let rhs = factor(depth: depth) else { return nil }
                value = Value(amount: apply(op, value.amount, rhs.amount))
            }
            return value
        }

        mutating func factor(depth: Int) -> Value? {
            guard depth <= 32 else { return nil }
            let negative = take("-")
            if !negative { _ = take("+") }
            let prefix = next == "%"
            if prefix { index += 1 }
            var value: Value
            if take("(") {
                guard let nested = sum(depth: depth + 1), take(")") else { return nil }
                value = nested
            } else {
                guard let number = literal() else { return nil }
                value = Value(amount: number)
            }
            if prefix { formula.append("%") }
            if prefix || take("%") {
                guard !value.percent else { return nil }
                value = Value(amount: apply("/", value.amount, 100), percent: true)
            }
            if negative { value.amount = -value.amount }
            return value
        }

        mutating func literal() -> Decimal? {
            guard next != nil else { return nil }
            let start = index
            while index < input.count, "0123456789.,".contains(input[index]) { index += 1 }
            guard index > start else { return nil }
            var raw = String(input[start..<index])
            let dots = raw.filter { $0 == "." }.count
            if dots > 1 || (dots == 1 && raw.contains(",")) {
                guard raw.range(of: #"^[1-9][0-9]{0,2}(?:\.[0-9]{3})+(?:,[0-9]+)?$"#,
                                options: .regularExpression) != nil else { return nil }
                raw.removeAll(where: { $0 == "." })
            }
            raw = raw.replacingOccurrences(of: ",", with: ".")
            let digits = raw.filter { $0 != "." }
            guard !digits.isEmpty, raw.count - digits.count <= 1 else { return nil }
            if raw.first == "." { raw = "0" + raw }
            if raw.last == "." { raw.removeLast() }
            formula += raw
            guard LocalCalculation.fitsOperand(raw),
                  let number = Decimal(string: raw, locale: LocalCalculation.posix),
                  !number.isNaN else {
                error = "Sayı hesap makinesinin sınırını aşıyor."
                return 0
            }
            return number
        }

        mutating func apply(_ op: Character, _ left: Decimal, _ right: Decimal) -> Decimal {
            hasOperation = true
            if error != nil { return 0 }
            var a = left, b = right, out = Decimal()
            let status: Decimal.CalculationError
            switch op {
            case "+": status = NSDecimalAdd(&out, &a, &b, .plain)
            case "-": status = NSDecimalSubtract(&out, &a, &b, .plain)
            case "*": status = NSDecimalMultiply(&out, &a, &b, .plain)
            default:
                guard b != 0 else {
                    error = "Sıfıra bölme yapılamaz."
                    return 0
                }
                divided = true
                status = NSDecimalDivide(&out, &a, &b, .plain)
            }
            guard (status == .noError || status == .lossOfPrecision), !out.isNaN else {
                error = "İşlem hesap makinesinin sınırını aşıyor."
                return 0
            }
            return out
        }
    }
}
