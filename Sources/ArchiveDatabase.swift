import Foundation
import SQLite3

struct ArchiveSummary: Sendable {
    let chats: Int
    let messages: Int
    let archived: Int
    let empty: Int
    let transcripts: Int
}

struct ArchiveHit: Identifiable, Sendable {
    let id: Int64
    let messageID: Int64?
    let title: String
    let snippet: String
    let timestamp: Double
    let archived: Bool
    let count: Int
}

struct ArchiveMessage: Identifiable, Sendable {
    let id: Int64
    let user: Bool
    let text: String
    let timestamp: Double
    let speech: Bool
}

struct ArchiveInput: Codable {
    let source: String
    let title: String
    let timestamp: Double
    let archived: Bool
    let messages: [Line]

    struct Line: Codable {
        let user: Bool
        let text: String
        let timestamp: Double
        let speech: Bool
    }
}

/// Owned by one actor. SQLite never receives a filesystem path, even for temporary sort tables.
final class ArchiveDatabase {
    private enum Failure: LocalizedError {
        case invalid
        var errorDescription: String? { "Yerel sohbet dizini açılamadı veya doğrulanamadı." }
    }

    private let db: OpaquePointer
    private var writing = false
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    convenience init() throws { try self.init(image: nil) }
    convenience init(data: Data) throws { try self.init(image: data) }

    private init(image: Data?) throws {
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_MEMORY
        guard sqlite3_open_v2(":memory:", &handle, flags, nil) == SQLITE_OK, let handle else {
            sqlite3_close_v2(handle)
            throw Failure.invalid
        }
        db = handle
        try execute("PRAGMA temp_store=MEMORY; PRAGMA trusted_schema=OFF;")
        if let image {
            guard image.count >= 100, image.starts(with: "SQLite format 3\0".utf8),
                  let bytes = sqlite3_malloc64(UInt64(image.count))?.assumingMemoryBound(to: UInt8.self)
            else { throw Failure.invalid }
            image.copyBytes(to: bytes, count: image.count)
            let mode = UInt32(SQLITE_DESERIALIZE_FREEONCLOSE | SQLITE_DESERIALIZE_READONLY)
            // FREEONCLOSE also transfers ownership if deserialization fails.
            guard sqlite3_deserialize(db, "main", bytes, Int64(image.count), Int64(image.count), mode) == SQLITE_OK
            else { throw Failure.invalid }
            try execute("PRAGMA query_only=ON;")
            try statement("PRAGMA user_version") { s in
                guard try next(s), sqlite3_column_int(s, 0) == 1 else { throw Failure.invalid }
            }
            _ = try summary()
        } else {
            // Role 2 is a title. The title and all messages share one FTS rowid space.
            // External content means the index never stores a second copy of message bodies.
            try execute("""
                PRAGMA journal_mode=MEMORY;
                PRAGMA auto_vacuum=FULL;
                BEGIN;
                PRAGMA user_version=1;
                CREATE TABLE chats(
                    id INTEGER PRIMARY KEY, source TEXT UNIQUE NOT NULL, title TEXT NOT NULL,
                    stamp REAL NOT NULL, archived INTEGER NOT NULL, total INTEGER NOT NULL, transcripts INTEGER NOT NULL
                );
                CREATE TABLE entries(
                    id INTEGER PRIMARY KEY, chat INTEGER NOT NULL, role INTEGER NOT NULL,
                    body TEXT NOT NULL, stamp REAL NOT NULL, speech INTEGER NOT NULL
                );
                CREATE VIRTUAL TABLE terms USING fts5(body, content='entries', content_rowid='id',
                                                      tokenize='unicode61 remove_diacritics 2');
                """)
            writing = true
        }
        sqlite3_limit(db, SQLITE_LIMIT_ATTACHED, 0)
        sqlite3_progress_handler(db, 10000, { _ in Task.isCancelled ? 1 : 0 }, nil)
    }

    deinit { sqlite3_close_v2(db) }

    private func execute(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
            try Task.checkCancellation()
            throw Failure.invalid
        }
    }

    private func statement<T>(_ sql: String, _ use: (OpaquePointer) throws -> T) throws -> T {
        var result: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &result, nil) == SQLITE_OK, let result else { throw Failure.invalid }
        defer { sqlite3_finalize(result) }
        return try use(result)
    }

    private func next(_ s: OpaquePointer) throws -> Bool {
        switch sqlite3_step(s) {
        case SQLITE_ROW: return true
        case SQLITE_DONE: return false
        default:
            try Task.checkCancellation()
            throw Failure.invalid
        }
    }

    private func bind(_ value: String, _ s: OpaquePointer, _ column: Int32) throws {
        guard let n = Int32(exactly: value.utf8.count),
              sqlite3_bind_text(s, column, value, n, Self.transient) == SQLITE_OK else { throw Failure.invalid }
    }

    private func text(_ s: OpaquePointer, _ column: Int32) -> String {
        guard let bytes = sqlite3_column_text(s, column) else { return "" }
        return String(decoding: UnsafeBufferPointer(start: bytes, count: Int(sqlite3_column_bytes(s, column))), as: UTF8.self)
    }

    @discardableResult
    func add(_ item: ArchiveInput) throws -> Bool {
        try Task.checkCancellation()
        guard writing, !item.source.isEmpty, item.timestamp.isFinite,
              item.messages.allSatisfy({ $0.timestamp.isFinite }) else { throw Failure.invalid }
        let sql = """
            INSERT INTO chats(source,title,stamp,archived,total,transcripts)
            VALUES(?,?,?,?,?,?) ON CONFLICT(source) DO NOTHING
            """
        try statement(sql) { s in
            try bind(item.source, s, 1)
            try bind(item.title, s, 2)
            sqlite3_bind_double(s, 3, item.timestamp)
            sqlite3_bind_int(s, 4, item.archived ? 1 : 0)
            sqlite3_bind_int64(s, 5, Int64(item.messages.count))
            sqlite3_bind_int64(s, 6, item.messages.reduce(0) { $0 + ($1.speech ? 1 : 0) })
            _ = try next(s)
        }
        guard sqlite3_changes(db) != 0 else { return false }
        let chat = sqlite3_last_insert_rowid(db)
        try statement("INSERT INTO entries(chat,role,body,stamp,speech) VALUES(?,?,?,?,?)") { row in
            // unicode61 already folds İ, I and accents. Fold dotless ı only in the index.
            try statement("INSERT INTO terms(rowid,body) VALUES(?,replace(?,'ı','i'))") { index in
                func append(_ body: String, _ role: Int32, _ stamp: Double, _ speech: Bool) throws {
                    try Task.checkCancellation()
                    sqlite3_reset(row)
                    sqlite3_bind_int64(row, 1, chat)
                    sqlite3_bind_int(row, 2, role)
                    try bind(body, row, 3)
                    sqlite3_bind_double(row, 4, stamp)
                    sqlite3_bind_int(row, 5, speech ? 1 : 0)
                    _ = try next(row)
                    sqlite3_reset(index)
                    sqlite3_bind_int64(index, 1, sqlite3_last_insert_rowid(db))
                    try bind(body, index, 2)
                    _ = try next(index)
                }
                try append(item.title, 2, item.timestamp, false)
                for line in item.messages {
                    try append(line.text, line.user ? 1 : 0, line.timestamp, line.speech)
                }
            }
        }
        return true
    }

    func finish() throws {
        guard writing else { return }
        try Task.checkCancellation()
        try execute("""
            CREATE INDEX entry_order ON entries(chat);
            CREATE INDEX recent ON chats(stamp DESC,id DESC);
            INSERT INTO terms(terms) VALUES('optimize');
            COMMIT;
            PRAGMA query_only=ON;
            """)
        writing = false
    }

    func serialized() throws -> Data {
        var size: Int64 = 0
        guard !writing, let bytes = sqlite3_serialize(db, "main", &size, 0) else { throw Failure.invalid }
        return Data(bytesNoCopy: bytes, count: Int(size), deallocator: .custom { raw, _ in sqlite3_free(raw) })
    }

    func summary() throws -> ArchiveSummary {
        try statement("SELECT count(*),sum(total),sum(archived),sum(total=0),sum(transcripts) FROM chats") { s in
            guard try next(s) else { throw Failure.invalid }
            func count(_ column: Int32) -> Int { Int(sqlite3_column_int64(s, column)) }
            return ArchiveSummary(chats: count(0), messages: count(1), archived: count(2),
                                  empty: count(3), transcripts: count(4))
        }
    }

    // Build excerpts only for the requested page. Re-running FTS prefix expansion
    // once per snippet is expensive even with a rowid restriction.
    private func excerpt(_ body: String, near term: String?) -> String {
        let source = body as NSString
        guard let term, source.length > 200 else { return body }
        // Dotless ı and ASCII i have identical UTF-16 widths. The highlighted
        // window always comes from the unmodified text, including combining marks.
        let folded = body.replacingOccurrences(of: "ı", with: "i", options: .literal) as NSString
        let at = folded.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]).location
        let start = at == NSNotFound ? 0 : max(0, at - 55)
        let window = source.rangeOfComposedCharacterSequences(for:
            NSRange(location: start, length: min(200, source.length - start)))
        guard window.length <= 1024 else { return "…" }
        return (window.location > 0 ? "…" : "") + source.substring(with: window) +
            (NSMaxRange(window) < source.length ? "…" : "")
    }

    func search(_ query: String, archivedOnly: Bool, limit: Int, offset: Int) throws -> [ArchiveHit] {
        try Task.checkCancellation()
        guard limit > 0, offset >= 0 else { return [] }
        let raw = query.trimmingCharacters(in: .whitespacesAndNewlines)
        // Only quoted prefix terms reach MATCH. Operators, punctuation and SQL are inert.
        let tokens = String(raw.prefix(512)).precomposedStringWithCanonicalMapping
            .replacingOccurrences(of: "ı", with: "i")
            .unicodeScalars.split { !CharacterSet.alphanumerics.contains($0) }
        guard raw.isEmpty || !tokens.isEmpty else { return [] }
        let terms = tokens.prefix(24).map { String($0) }
        let match = terms.map { "\"" + $0 + "\"*" }.joined(separator: " AND ")
        let scope = archivedOnly ? "WHERE c.archived=1" : ""
        let order = "ORDER BY c.stamp DESC,c.id DESC LIMIT ?1 OFFSET ?2"
        let sql: String
        if match.isEmpty {
            sql = """
                SELECT c.id,NULL,c.title,
                  (SELECT substr(body,1,180) FROM entries WHERE chat=c.id AND role<>2 ORDER BY id DESC LIMIT 1),
                  c.stamp,c.archived,c.total FROM chats c \(scope) \(order)
                """
        } else {
            // Reduce to one latest match per conversation before pagination and snippet construction.
            sql = """
                WITH hits AS (
                    SELECT e.chat, max(e.id) mid FROM terms JOIN entries e ON e.id=terms.rowid
                    WHERE terms MATCH ?3 GROUP BY e.chat
                ), page AS (
                    SELECT c.*,hits.mid FROM hits JOIN chats c ON hits.chat=c.id \(scope) \(order)
                )
                SELECT p.id,CASE WHEN e.role<>2 THEN p.mid END,p.title,
                    CASE WHEN e.role<>2 THEN e.body END,
                    p.stamp,p.archived,p.total
                FROM page p JOIN entries e ON e.id=p.mid
                ORDER BY p.stamp DESC,p.id DESC
                """
        }
        return try statement(sql) { s in
            sqlite3_bind_int64(s, 1, Int64(limit))
            sqlite3_bind_int64(s, 2, Int64(offset))
            if !match.isEmpty { try bind(match, s, 3) }
            var hits: [ArchiveHit] = []
            while try next(s) {
                let message = sqlite3_column_type(s, 1) == SQLITE_NULL ? nil : sqlite3_column_int64(s, 1)
                hits.append(ArchiveHit(id: sqlite3_column_int64(s, 0), messageID: message, title: text(s, 2),
                    snippet: excerpt(text(s, 3), near: terms.first), timestamp: sqlite3_column_double(s, 4),
                    archived: sqlite3_column_int(s, 5) != 0, count: Int(sqlite3_column_int64(s, 6))))
            }
            return hits
        }
    }

    func messages(chat: Int64) throws -> [ArchiveMessage] {
        try Task.checkCancellation()
        return try statement("SELECT id,role,body,stamp,speech FROM entries WHERE chat=? AND role<>2 ORDER BY id") { s in
            sqlite3_bind_int64(s, 1, chat)
            var messages: [ArchiveMessage] = []
            while try next(s) {
                messages.append(ArchiveMessage(id: sqlite3_column_int64(s, 0), user: sqlite3_column_int(s, 1) == 1,
                    text: text(s, 2), timestamp: sqlite3_column_double(s, 3), speech: sqlite3_column_int(s, 4) != 0))
            }
            return messages
        }
    }
}
