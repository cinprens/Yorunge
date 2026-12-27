import Foundation

enum ThinkingMode:String, Codable, CaseIterable, Identifiable, Sendable {
    case quick, balanced, max, ultra
    var id:String {rawValue}
    var title:String {
        switch self {
        case .quick: return "Hızlı"
        case .balanced: return "Dengeli"
        case .max: return "Max"
        case .ultra: return "Ultra"
        }
    }
    var budget:Int {
        switch self {
        case .quick,.balanced: return 8192
        case .max: return 16384
        case .ultra: return 24576
        }
    }
    var effort:String? {
        switch self {
        case .quick:return nil
        case .balanced:return "low"
        case .max:return "high"
        case .ultra:return "xhigh"
        }
    }
}

/// Only these public, bounded model properties may cross the credential helper.
struct ModelFeatures:Codable,Equatable,Sendable {
    let contextLength:Int?
    let vision:Bool?
    let reasoning:Bool?
    let alwaysOn:Bool?
    let levels:[String]
    static let knownLevels=["minimal","low","medium","high","max","xhigh"]
    static func limit(_ n:Int?) -> Int? {
        guard let n, (512...16_777_216).contains(n) else {return nil}
        return n
    }
    static func parse(_ data:Data, model:String)throws->Self {
        struct Catalog:Decodable {
            struct Model:Decodable {
                struct Capabilities:Decodable {
                    var vision:Bool?
                    var reasoning:Bool?
                    var reasoning_always_on:Bool?
                    var reasoning_effort_levels:[String]?
                }
                var id:String
                var context_length:Int?
                var loaded:Bool?
                var capabilities:Capabilities?
            }
            let data:[Model]
        }
        let failure=Problem("Seçili modelin bilgileri alınamadı.")
        guard data.count<=2_097_152,let catalog=try? JSONDecoder().decode(Catalog.self,from:data),
              let found=catalog.data.first(where:{$0.id==model && $0.loaded != false}) else {throw failure}
        let features=found.capabilities
        let levels=knownLevels.filter {features?.reasoning_effort_levels?.contains($0)==true}
        return Self(contextLength:limit(found.context_length),vision:features?.vision,reasoning:features?.reasoning,
                    alwaysOn:features?.reasoning_always_on,levels:levels)
    }
}

struct TokenUse:Codable,Equatable,Sendable {
    let prompt:Int
    let completion:Int
    let capacity:Int?
    var total:Int {prompt+completion}
    var valid:Bool {
        (1...16_777_216).contains(prompt) && (0...16_777_216).contains(completion) &&
            (capacity == nil || ModelFeatures.limit(capacity) != nil)
    }
    static func parse(_ data:Data,capacity:Int?) -> TokenUse? {
        struct Meter:Decodable {let prompt_tokens:Int;let completion_tokens:Int;let context_length:Int?}
        guard let row=try? JSONDecoder().decode(Meter.self,from:data) else {return nil}
        let value=TokenUse(prompt:row.prompt_tokens,completion:row.completion_tokens,
                           capacity:ModelFeatures.limit(row.context_length) ?? ModelFeatures.limit(capacity))
        return value.valid ? value:nil
    }
}
