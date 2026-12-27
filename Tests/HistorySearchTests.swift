import Foundation

@main struct HistorySearchTests {
    static func main() async {
        let project = UUID()
        let first = Post(user: true, body: "Kaynakları kontrol et.")
        let reply = Post(user: false, body: String(repeating: "🧑🏻‍💻 Giriş\n", count: 100) +
                         "IŞIK değişimi ile YÖRU\u{0308}NGE çizgisi\n" + String(repeating: "son ", count: 60))
        var chat = ThreadData()
        chat.messages = [first, reply]
        chat.root = URL(fileURLWithPath: "/mock/MaviKlasör")
        chat.projectID = project
        chat.nickname = "İş Akışı"
        chat.draft = "Sonraki taslağım"
        let projects = [project: "Çağrı merkezi"]
        func find(_ query: String) -> [HistoryHit] {
            HistorySearch.find(query, in: [ThreadData(), chat, chat], projects: projects)
        }
        for input in ["ışık", "ISIK", "İşİk", "iŞik", "degisimi  isik", "YORUNGE"] {
            let items = find(input)
            precondition(items.count == 1 && items.first?.postID == reply.id)
            let excerpt = items[0].snippet
            precondition(excerpt.contains("IŞIK") && excerpt.contains("YÖRÜNGE"))
            precondition(excerpt.hasPrefix("…") && excerpt.hasSuffix("…") && excerpt.count < 130)
            precondition(!excerpt.contains("\n") && !excerpt.contains("�"))
        }
        for metadata in ["is akisi", "taslagim", "CAGRI", "maviklasor"] {
            let items = find(metadata)
            precondition(items.count == 1 && items[0].id == chat.id && items[0].postID == nil)
        }
        precondition(find("kaynaklari\tmerkezi").first?.postID == first.id)
        precondition(find("isIk kaynakları").count == 1)
        precondition(find("ışık olmayan").isEmpty && find(" \t\n ").isEmpty)
        precondition(HistorySearch.find("Çağrı", in: [chat]).isEmpty)
        precondition(HistorySearch.find("Çağrı", in: [ThreadData()], projects: projects).isEmpty)
        precondition(HistorySearch.find("ışık", in: [chat], limit: 0).isEmpty)

        let phrase = Post(user: false, body: "ışık değişimi")
        let later = Post(user: false, body: "değişimi şimdi, ışık sonra")
        var a = ThreadData()
        a.messages = [first, phrase, later]
        var b = ThreadData()
        b.messages = [first, later]
        b.modified = a.modified.addingTimeInterval(10)
        var c = ThreadData()
        c.draft = "Işık değişimi"
        c.modified = a.modified.addingTimeInterval(-10)
        let ranked = HistorySearch.find("ışık değişimi", in: [a, b, c])
        precondition(ranked.map(\.id) == [c.id, a.id, b.id])
        precondition(ranked[1].postID == phrase.id)
        precondition(HistorySearch.find("kontrol", in: [a, b], limit: 1).first?.id == b.id)
        precondition(HistorySearch.find("kontrol", in: [a]).first?.postID == first.id)
        let scoped = [a]
        let cancelled = await Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return HistorySearch.find("ışık", in: scoped)
        }.value
        precondition(cancelled.isEmpty)
        print("OK project chat search, Turkish folding, snippets, cross-field terms, navigation, ranking and cancellation")
    }
}
