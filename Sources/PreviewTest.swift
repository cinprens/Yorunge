import Foundation

/// A proposed test contains only bounded, declarative actions. Both the
/// consent UI and the WebKit runner use this same immutable value.
struct PreviewTest: Codable, Equatable, Sendable {
    let path: String
    let steps: [Step]
    let visual: Bool

    struct Step: Codable, Equatable, Sendable {
        let action: String
        let text: String?
        let seconds: Int?
        let x: Int?
        let y: Int?

        private static let keys = [
            "ArrowUp": "Yukarı", "ArrowDown": "Aşağı", "ArrowLeft": "Sol", "ArrowRight": "Sağ",
            "Enter": "Enter", "Space": "Boşluk", "w": "W", "a": "A", "s": "S", "d": "D"
        ]

        var requiresVisual: Bool { action == "tap" || action == "key" || action == "observe" }

        init(action: String, text: String? = nil, seconds: Int? = nil, x: Int? = nil, y: Int? = nil) throws {
            guard action == "tap" || (x == nil && y == nil) else { throw Invalid() }
            switch action {
            case "wait":
                guard text == nil, let seconds, (1...18).contains(seconds) else { throw Invalid() }
            case "click", "expect":
                guard seconds == nil, let text, (1...100).contains(text.unicodeScalars.count),
                      PreviewTest.safeLabel(text) else { throw Invalid() }
            case "tap":
                guard seconds == nil, text == nil, let x, let y,
                      (0...1000).contains(x), (0...1000).contains(y) else { throw Invalid() }
            case "key":
                guard seconds == nil, let text, Self.keys[text] != nil else { throw Invalid() }
            case "observe":
                guard seconds == nil, text == nil else { throw Invalid() }
            default: throw Invalid()
            }
            self.action = action
            self.text = text
            self.seconds = seconds
            self.x = x
            self.y = y
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: Key.self)
            let action = try values.decode(String.self, forKey: Key("action"))
            switch action {
            case "wait":
                try values.require(["action","seconds"])
                try self.init(action: action, seconds: values.decode(Int.self, forKey: Key("seconds")))
            case "tap":
                try values.require(["action","x","y"])
                try self.init(action: action, x: values.decode(Int.self, forKey: Key("x")),
                              y: values.decode(Int.self, forKey: Key("y")))
            case "observe":
                try values.require(["action"])
                try self.init(action: action)
            default:
                try values.require(["action","text"])
                try self.init(action: action, text: values.decode(String.self, forKey: Key("text")))
            }
        }

        var title: String {
            switch action {
            case "click": return "“\(text ?? "")” düğmesine tıkla"
            case "expect": return "“\(text ?? "")” metnini doğrula"
            case "key": return "\(Self.keys[text ?? ""] ?? "") tuşuna kısa süre bas"
            case "tap":
                func percent(_ n: Int) -> String { n % 10 == 0 ? "%\(n/10)" : "%\(n/10),\(n%10)" }
                return "Soldan \(percent(x ?? 0)), üstten \(percent(y ?? 0)) konumuna tıkla"
            case "observe": return "Önizlemenin görünümünü incele"
            default: return "\(seconds ?? 0) saniye bekle"
            }
        }
    }

    init(path: String, steps: [Step], visual: Bool = false) throws {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard path.utf8.count <= 1024, Self.safeLabel(path), parts.count <= 32,
              !path.contains("\\"), !path.contains(":"), !path.contains("?"), !path.contains("#"),
              parts.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") && !$0.hasPrefix("~") }),
              ["html","htm"].contains((path as NSString).pathExtension.lowercased()),
              (1...10).contains(steps.count),
              visual || (steps.contains(where: { $0.action == "expect" }) && !steps.contains(where: \.requiresVisual)),
              steps.reduce(0, { $0 + ($1.seconds ?? 0) }) <= 18 else { throw Invalid() }
        self.path = path
        self.steps = steps
        self.visual = visual
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        let hasVisual = values.contains(Key("visual"))
        try values.require(hasVisual ? ["path","steps","visual"] : ["path","steps"])
        try self.init(path: values.decode(String.self, forKey: Key("path")),
                      steps: values.decode([Step].self, forKey: Key("steps")),
                      visual: hasVisual ? values.decode(Bool.self, forKey: Key("visual")) : false)
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: Key.self)
        try values.encode(path, forKey: Key("path"))
        try values.encode(steps, forKey: Key("steps"))
        if visual { try values.encode(true, forKey: Key("visual")) }
    }

    private static func safeLabel(_ value: String) -> Bool {
        !value.isEmpty && value == value.trimmingCharacters(in: .whitespacesAndNewlines) &&
        value.unicodeScalars.allSatisfy {
            !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0) &&
            !$0.properties.isBidiControl
        }
    }

    fileprivate struct Invalid: LocalizedError {
        var errorDescription: String? { "Önizleme testi geçersiz. Dosyayı ve adımları kontrol et." }
    }

    fileprivate struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(_ value: String) { stringValue = value }
        init?(stringValue: String) { self.init(stringValue) }
        init?(intValue: Int) { return nil }
    }
}

private extension KeyedDecodingContainer where Key == PreviewTest.Key {
    func require(_ keys: Set<String>) throws {
        guard Set(allKeys.map(\.stringValue)) == keys else { throw PreviewTest.Invalid() }
    }
}
