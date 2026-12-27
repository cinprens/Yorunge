import Foundation

@main struct ArchiveDatabaseTests {
    static func main() throws {
        typealias Input = ArchiveInput
        func check(_ predicate: @autoclosure () throws -> Bool, line: Int = #line) throws {
            if try !predicate() { fatalError("Archive check failed at \(line)") }
        }
        func rejects(_ action: () throws -> Void) {
            do { try action(); fatalError("Expected an archive rejection") } catch {}
        }
        let db = try ArchiveDatabase()
        let text = String(repeating: "giriş ", count: 250) + "IŞIK değişimi ışıltı 🪐"
        let original = Input(source: "demo", title: "YÖRÜNGE", timestamp: 3, archived: false, messages: [
            .init(user: true, text: "ışık", timestamp: 4, speech: false),
            .init(user: false, text: text, timestamp: 1, speech: true),
            .init(user: false, text: "satır\0deneme", timestamp: 2, speech: false)
        ])
        try check(db.add(original))
        try check(!db.add(original))
        try db.add(.init(source: "two", title: "İş Akışı", timestamp: 4, archived: true, messages: [
            .init(user: true, text: "Işık gösterisi", timestamp: 7, speech: false)
        ]))
        try db.add(.init(source: "three", title: "Yörünge", timestamp: 1, archived: true, messages: []))
        rejects { _ = try db.serialized() }
        try db.finish()
        let image = try db.serialized()
        rejects { _ = try ArchiveDatabase(data: Data()) }
        rejects { _ = try ArchiveDatabase(data: image.prefix(128)) }
        let reopened = try ArchiveDatabase(data: image)
        for item in [db, reopened] {
            rejects { try item.add(original) }
            let report = try item.summary()
            try check(report.messages == 4 && report.chats == 3 && report.archived == 2)
            try check(report.empty == 1 && report.transcripts == 1)
            func find(_ query: String, _ archived: Bool = false, _ n: Int = 10, _ offset: Int = 0) throws -> [ArchiveHit] {
                try item.search(query, archivedOnly: archived, limit: n, offset: offset)
            }
            let recent = try find(" ")
            try check(recent.map(\.timestamp) == [4, 3, 1])
            try check(find("", true).map(\.count) == [1, 0])
            try check(find("", false, 1, 1).first?.title == original.title)
            try check(find("yoru", true).first?.messageID == nil)
            try check(find("is akis").first?.title == "İş Akışı")
            try check(find("isik", true).count == 1)
            try check(find("İŞIK", false, 1, 1).first?.title == original.title)
            try check(find("ışıK").count == 2)
            try check(find("ısıl").count == 1)
            try check(find("ışık değişim").first?.snippet.contains("IŞIK değişimi") == true)
            try check(find("\" ** []").isEmpty)
            try check(find("ışık OR uydurma").isEmpty)
            try check(find("x'); DROP TABLE chats; --").isEmpty)
            let rows = try item.messages(chat: recent[1].id)
            try check(rows.map(\.text) == original.messages.map(\.text))
            try check(rows[1].speech && !rows[1].user && rows[0].user)
            try check(find("isik degisimi").first?.messageID == rows[1].id)
            try check(item.messages(chat: recent[2].id).isEmpty)
            try check(item.messages(chat: -1).isEmpty)
        }
        print("OK archive database, Turkish prefix matching, pagination, deduplication, read-only restore")
    }
}
