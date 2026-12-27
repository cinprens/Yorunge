import Foundation
import CryptoKit

/// Lives only in the archive window. No dependencies on Studio, assistants or network clients.
actor PersonalArchive {
    private let vault: PersonalVault
    private let script: URL?
    private let key: @Sendable (Bool) throws -> SymmetricKey
    private var database: ArchiveDatabase?

    init() {
        vault = .desktop
        script = Bundle.main.url(forResource: "chat_archive_reader", withExtension: "py")
        key = { try PersonalArchiveKey.load(create: $0) }
    }

    #if ARCHIVE_TESTS
    init(vault: PersonalVault, script: URL, key: @escaping @Sendable (Bool) throws -> SymmetricKey) {
        self.vault = vault
        self.script = script
        self.key = key
    }
    #endif

    func lock() { database = nil }

    func unlock() throws -> ArchiveSummary? {
        do {
            try Task.checkCancellation()
            if let database { return try database.summary() }
            guard let image = try vault.load(key: key) else { return nil }
            let opened = try ArchiveDatabase(data: image)
            let report = try opened.summary()
            try Task.checkCancellation()
            database = opened
            return report
        } catch let error as PersonalArchiveError { throw error }
        catch is CancellationError { throw CancellationError() }
        catch { throw PersonalArchiveError.invalid }
    }

    private func build(_ url: URL) throws -> Data {
        guard let script else { throw PersonalArchiveError.read }
        let fresh = try ArchiveDatabase()
        try ArchiveReader.read(zip: url, script: script) { item in
            try Task.checkCancellation()
            _ = try fresh.add(item)
        }
        try fresh.finish()
        let summary = try fresh.summary()
        guard summary.chats > 0, summary.messages > 0 else { throw PersonalArchiveError.read }
        return try fresh.serialized()
    }

    /// No existing file can be replaced until it was successfully unlocked in this session.
    func replace(from url: URL) throws -> ArchiveSummary {
        let image: Data
        do { image = try build(url) }
        catch is CancellationError { throw CancellationError() }
        catch { throw PersonalArchiveError.read }
        do {
            try Task.checkCancellation()
            let opened = try ArchiveDatabase(data: image)
            let report = try opened.summary()
            _ = try opened.search("", archivedOnly: false, limit: 1, offset: 0)
            _ = try opened.search("denetim", archivedOnly: false, limit: 1, offset: 0)
            try vault.publish(image, replacing: database != nil, key: key)
            database = opened
            return report
        } catch let error as PersonalArchiveError { throw error }
        catch is CancellationError { throw CancellationError() }
        catch { throw PersonalArchiveError.unavailable }
    }

    func search(_ query: String, archivedOnly: Bool, limit: Int, offset: Int) throws -> [ArchiveHit] {
        guard let database else { throw PersonalArchiveError.locked }
        do { return try database.search(query, archivedOnly: archivedOnly, limit: limit, offset: offset) }
        catch is CancellationError { throw CancellationError() }
        catch { throw PersonalArchiveError.search }
    }

    func messages(chat: Int64) throws -> [ArchiveMessage] {
        guard let database else { throw PersonalArchiveError.locked }
        do { return try database.messages(chat: chat) }
        catch is CancellationError { throw CancellationError() }
        catch { throw PersonalArchiveError.search }
    }
}
