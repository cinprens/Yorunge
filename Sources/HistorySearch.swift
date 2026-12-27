import Foundation

struct HistoryHit: Identifiable, Equatable, Sendable {
    let id: UUID
    let postID: UUID?
    let snippet: String
}

/// Searches a caller-supplied scope. Never opens a project folder or reads tool output.
enum HistorySearch {
    private static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]

    private struct Match {
        let text: String
        let offset: Int
        let postID: UUID?
        let quality: Int

        var snippet: String {
            // Keep the original accents and emoji even when a match starts deep in a reply.
            let source = text as NSString
            let start = max(0, offset - 24)
            let window = NSRange(location: start, length: min(124, source.length - start))
            let span = source.rangeOfComposedCharacterSequences(for: window)
            guard span.length <= 1024 else {return "…"}
            let words = source.substring(with: span).split(whereSeparator: \.isWhitespace)
            return (span.location > 0 ? "…" : "") + words.joined(separator: " ") +
                (NSMaxRange(span) < source.length ? "…" : "")
        }
    }

    static func find(_ query: String, in threads: [ThreadData], projects: [UUID:String] = [:],
                     limit: Int = 100) -> [HistoryHit] {
        guard limit > 0, !Task.isCancelled else {return []}
        let normalized = query.folding(options: options, locale: nil).replacingOccurrences(of: "ı", with: "i")
        let words = normalized.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else {return []}
        // Bound the number of passes for pasted passages by looking for the whole passage.
        let phrase = words.count > 24 ? normalized.trimmingCharacters(in: .whitespacesAndNewlines)
                                      : words.joined(separator: " ")
        let terms = words.count > 24 ? [phrase] : Array(Set(words.map(String.init)))
        let foldI = phrase.contains("i")
        var results = [(id: UUID, modified: Date, rank: Int, match: Match)]()
        var visited = Set<UUID>()
        for thread in threads where thread.hasContent && visited.insert(thread.id).inserted {
            if Task.isCancelled {return []}
            var found = Set<String>()
            var best: Match?
            var rank = 0
            func inspect(_ text: String, bonus: Int, postID: UUID? = nil) {
                guard !text.isEmpty else {return}
                // Dotless ı and ASCII i each occupy one UTF-16 unit. Foundation handles
                // the remaining folds while keeping ranges valid in the original text.
                let source = (foldI ? text.replacingOccurrences(of: "ı", with: "i", options: .literal) : text) as NSString
                var count = 0, offset = NSNotFound
                for term in terms {
                    let position = source.range(of: term, options: options).location
                    if position == NSNotFound {continue}
                    found.insert(term)
                    count += 1
                    offset = min(offset, position)
                }
                guard count > 0 else {return}
                // One extra term outweighs the phrase bonus and all field tie-breaks.
                var quality = count * 16
                if terms.count > 1 && count == terms.count {
                    let position = source.range(of: phrase, options: options).location
                    if position != NSNotFound {quality += 8; offset = position}
                }
                rank = max(rank, quality + bonus)
                // Prefer an actual message for navigation even if the same text is in its title.
                if postID != nil {quality += 2}
                if quality > (best?.quality ?? 0) {
                    best = Match(text: text, offset: offset, postID: postID, quality: quality)
                }
            }
            inspect(thread.title, bonus: 6)
            inspect(thread.draft, bonus: 3)
            let maximum = terms.count * 16 + (terms.count > 1 ? 8 : 0) + 2
            for post in thread.messages.reversed() {
                if Task.isCancelled {return []}
                inspect(post.body, bonus: 3, postID: post.id)
                if best?.quality == maximum {break} // latest complete match already found
            }
            if let id = thread.projectID, let name = projects[id] {inspect(name, bonus: 1)}
            if let folder = thread.root?.lastPathComponent {inspect(folder, bonus: 1)}
            if found.count == terms.count, let best {
                results.append((thread.id, thread.modified, rank, best))
            }
        }
        results.sort {
            if $0.rank != $1.rank {return $0.rank > $1.rank}
            return $0.modified > $1.modified
        }
        guard !Task.isCancelled else {return []}
        return results.prefix(limit).map {HistoryHit(id: $0.id, postID: $0.match.postID, snippet: $0.match.snippet)}
    }
}
