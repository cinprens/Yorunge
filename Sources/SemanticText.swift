import Foundation
import CryptoKit

enum SemanticText {
    /// Keep paragraph boundaries and ordinary line breaks, but discard indentation
    /// and repeated blank space in the search index. Never edit the original post.
    static func chunks(_ text: String) -> [String] {
        let limit = 600, byteLimit = 3400, overlap = 70
        var chars = [Character]()
        var space = false, breaks = 0
        for c in text {
            if c.isWhitespace {
                if c.isNewline { breaks = min(2, breaks + 1) }
                else { space = true }
                continue
            }
            if !chars.isEmpty {
                if breaks > 0 { chars.append("\n") }
                else if space { chars.append(" ") }
                if breaks == 2 { chars.append("\n") }
            }
            space = false
            breaks = 0
            // An arbitrarily long combining sequence can be a single Character.
            chars.append(c.utf8.count > byteLimit ? "\u{FFFD}" : c)
        }

        var result = [String]()
        var start = 0, previousEnd = 0
        while start < chars.count {
            var end = start, bytes = 0
            while end < chars.count && end - start < limit {
                bytes += chars[end].utf8.count
                if bytes > byteLimit { break }
                end += 1
            }
            // An overlap can occupy the entire byte budget before a large emoji.
            if end <= previousEnd { start = previousEnd; continue }
            if end < chars.count && end - start > 450 {
                let tail = (start + 450)...end
                end = tail.last { chars[$0] == "\n" && chars[$0 - 1] == "\n" }
                    ?? tail.last { chars[$0] == "\n" }
                    ?? tail.last { chars[$0] == " " }
                    ?? end
            }
            let piece = String(chars[start..<end]).trimmingCharacters(in:.whitespacesAndNewlines)
            if !piece.isEmpty { result.append(piece) }
            if end == chars.count { break }
            previousEnd = end
            start = end - min(overlap, (end - start) / 4)
        }
        return result
    }

    static func key(_ text: String) -> String {
        let digits = Array("0123456789abcdef".utf8)
        var hex = [UInt8]()
        hex.reserveCapacity(64)
        for byte in SHA256.hash(data: Data(text.utf8)) {
            hex.append(digits[Int(byte >> 4)])
            hex.append(digits[Int(byte & 15)])
        }
        return String(decoding:hex,as:UTF8.self)
    }

    private static let turkish = Locale(identifier:"tr_TR")
    private static let common: Set<Substring> = [
        "ve","veya","bu","şu","o","bir","de","da","ile","için","ne","mi","mı","mu","mü",
        "nasıl","hangi","ben","biz","bana","biraz","en","daha","çok","var","olan","olarak"
    ]
    private static func words(_ text: String) -> [Substring] {
        text.lowercased(with:turkish).split { !$0.isLetter && !$0.isNumber }
    }

    /// EmbeddingClient supplies unit vectors. Lexical matches break near ties;
    /// scores can exceed 1 and should never be presented as probabilities.
    static func rank(query: String, vector: [Float], entries: [(text: String, vector: [Float])])
        -> [(index: Int, score: Float)] {
        guard query.contains(where:{ !$0.isWhitespace }), vector.allSatisfy(\.isFinite),
              vector.contains(where:{ $0 != 0 }) else { return [] }
        let terms = words(query)
        let keywords = Set(terms).subtracting(common)
        let phrase = " " + terms.joined(separator:" ") + " "
        var ranked = [(index:Int, score:Float)]()
        ranked.reserveCapacity(entries.count)
        for (index, entry) in entries.enumerated() {
            guard entry.vector.count == vector.count, entry.vector.contains(where:{ $0 != 0 }),
                  entry.text.contains(where:{ !$0.isWhitespace }) else { continue }
            var dot: Float = 0
            for i in vector.indices { dot += vector[i] * entry.vector[i] }
            guard dot.isFinite else { continue }
            var score = max(-1, min(1, dot))
            if !keywords.isEmpty {
                let tokens = words(entry.text)
                let matches = keywords.intersection(tokens).count
                score += 0.04 * Float(matches) / Float(keywords.count)
                if matches == keywords.count && tokens.count >= terms.count {
                    let candidate = " " + tokens.joined(separator:" ") + " "
                    if candidate.contains(phrase) { score += 0.06 }
                }
            }
            ranked.append((index, score))
        }
        return ranked.sorted { a,b in a.score == b.score ? a.index < b.index : a.score > b.score }
    }
}
