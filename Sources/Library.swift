import Foundation
import Darwin

struct PersonalProfile: Codable, Equatable {
    var name = ""
    var instructions = ""
    var rememberChats = true
    var shareWithModel = false
    var autoRecall = false
}

// Archives created before automatic recall have no sharing grant.
extension PersonalProfile {
    init(from decoder:Decoder) throws {
        let box=try decoder.container(keyedBy:CodingKeys.self)
        name=try box.decode(String.self,forKey:.name)
        instructions=try box.decode(String.self,forKey:.instructions)
        rememberChats=try box.decode(Bool.self,forKey:.rememberChats)
        shareWithModel=try box.decode(Bool.self,forKey:.shareWithModel)
        autoRecall=try box.decodeIfPresent(Bool.self,forKey:.autoRecall) ?? false
    }
}

struct LibraryState: Codable {
    var profile = PersonalProfile()
    var current = ThreadData()
    var saved = [ThreadData]()
    var projects: [ChatProject]?
}

/// Studio serializes saves. Only the profile and sanitized conversations cross
/// this boundary, never the worker, pending approvals or connection credentials.
final class LocalLibrary: @unchecked Sendable {
    private struct Record: Codable {
        let version: Int
        let state: LibraryState
    }
    private let directory: URL
    private var file: URL { directory.appendingPathComponent("library.json") }
    private let invalid = Problem("Yerel sohbet arşivi doğrulanamadı.")
    private let unavailable = Problem("Yerel sohbet arşivine erişilemiyor.")

    init(directory: URL) { self.directory = directory }

    static var desktop: LocalLibrary {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return LocalLibrary(directory: support.appendingPathComponent("Yörünge/Profil", isDirectory: true))
    }

    private func privateDirectory(create: Bool) throws -> Bool {
        if create {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        }
        let fd = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else {
            if errno == ENOENT && !create { return false }
            throw unavailable
        }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == geteuid(),
              info.st_mode & 0o777 == 0o700 || fchmod(fd, 0o700) == 0 else { throw unavailable }
        return true
    }

    func load() throws -> LibraryState? {
        guard try privateDirectory(create: false) else { return nil }
        let fd = open(file.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else {
            if errno == ENOENT { return nil }
            throw unavailable
        }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_uid == geteuid(), info.st_nlink == 1,
              info.st_mode & 0o777 == 0o600 || fchmod(fd, 0o600) == 0 else { throw unavailable }
        let data = try FileHandle(fileDescriptor: fd, closeOnDealloc: false).readToEnd() ?? Data()
        guard let record = try? JSONDecoder().decode(Record.self, from: data), record.version == 1 else {
            throw invalid
        }
        var state=try sanitized(record.state)
        state.migrateProjects()
        return state
    }

    func save(_ value: LibraryState) throws {
        let record = Record(version: 1, state: try sanitized(value))
        let data = try JSONEncoder().encode(record)
        _ = try privateDirectory(create: true)
        // Prepare the complete, protected replacement inside our private folder.
        // Renaming on the same volume leaves the previous archive intact on error.
        let tmp = directory.appendingPathComponent("." + UUID().uuidString + ".tmp")
        try data.write(to: tmp, options: [.withoutOverwriting, .completeFileProtection])
        defer { try? FileManager.default.removeItem(at: tmp) }
        guard chmod(tmp.path, 0o600) == 0, rename(tmp.path, file.path) == 0 else { throw unavailable }
    }

    private func sanitized(_ value: LibraryState) throws -> LibraryState {
        guard value.profile.rememberChats else { return LibraryState(profile: value.profile) }
        var ids = Set<UUID>()
        var projectIDs=Set<UUID>(), names=Set<String>(), paths=Set<String>()
        for project in value.projects ?? [] {
            guard projectIDs.insert(project.id).inserted, ChatProject.isValid(project.name),
                  names.insert(ChatProject.nameKey(project.name)).inserted else {throw invalid}
            if let url=project.root {
                guard ChatProject.safePath(url), paths.insert(url.standardizedFileURL.path).inserted else {throw invalid}
            }
        }
        func clean(_ item: ThreadData) throws -> ThreadData {
            guard ids.insert(item.id).inserted, item.messages.count.isMultiple(of: 2),
                  item.cli == nil || (item.mode == .unsloth && item.prefersUnslothAgent && item.directAgent != true),
                  (try? Endpoint(item.host)) != nil, !item.model.hasPrefix("-"),
                  item.model.rangeOfCharacter(from: .controlCharacters) == nil else { throw invalid }
            if let target = item.unsloth {
                let metadata = try JSONEncoder().encode(target)
                guard item.mode == .unsloth, item.model == target.model,
                      try UnslothTarget.parse(String(decoding: metadata, as: UTF8.self)) == target else { throw invalid }
            } else if item.mode == .unsloth && !item.messages.isEmpty {
                // Never rebind an old transcript to a newly configured server.
                throw invalid
            }
            if let root=item.root, !ChatProject.safePath(root) {throw invalid}
            if let project=item.projectID, !projectIDs.contains(project) {throw invalid}
            var thread = item
            if thread.teamSettings?.valid == false || thread.mode != .unsloth {thread.teamSettings=nil}
            thread.messages = try item.messages.enumerated().map { index, original in
                guard original.user == index.isMultiple(of: 2), ids.insert(original.id).inserted else { throw invalid }
                var post = original
                // Command previews, file contents, tool results and diagnostic
                // text may contain secrets. Only keep the visible conversation.
                post.runs = []
                post.plan = nil
                post.team = nil
                post.peerReview = nil
                if post.user || !(0...3).contains(post.playReport?.round ?? 0) || !post.ready {
                    post.playReport=nil
                }
                if post.contextUsage?.valid != true || post.user {post.contextUsage=nil}
                if !post.user || !(1...ChatImage.maxCount).contains(post.imageCount ?? 0) {post.imageCount=nil}
                if !post.user && (!post.ready || post.problem == "Durduruldu.") {
                    post.problem = "Durduruldu."
                } else if !post.problem.isEmpty {
                    post.problem = "Yanıt tamamlanamadı."
                }
                post.ready = true
                return post
            }
            if thread.autoCompact==false || thread.taskCheckpoint?.matches(thread)==false {
                thread.taskCheckpoint=nil
            }
            return thread
        }
        return try LibraryState(profile: value.profile, current: clean(value.current), saved: value.saved.map(clean), projects: value.projects)
    }
}
