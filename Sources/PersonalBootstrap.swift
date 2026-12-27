import Foundation
import SwiftUI

/// Headless import and verification use the same signed executable and Keychain identity
/// as the window. These commands never instantiate Studio or return transcripts.
@main enum YorungeEntry {
    @MainActor static func main() {
        let args = CommandLine.arguments
        guard args.count == 2, ["--personal-import", "--personal-check"].contains(args[1]) else {
            Yorunge.main()
            return
        }
        Task.detached {
            do {
                let archive = PersonalArchive()
                if args[1] == "--personal-import" {
                    guard let path = readLine(), path.hasPrefix("/") else { throw PersonalArchiveError.read }
                    // A new instance is locked, so this can only create a new archive.
                    _ = try await archive.replace(from: URL(fileURLWithPath: path))
                    await archive.lock()
                }
                guard let info = try await archive.unlock() else { throw PersonalArchiveError.locked }
                var elapsed = [Int]()
                for term in ["", "zaman", "örnek", "dosya", "uygulama", "yazı"] {
                    let then = DispatchTime.now().uptimeNanoseconds
                    let rows = try await archive.search(term, archivedOnly: false, limit: 30, offset: 0)
                    elapsed.append(Int((DispatchTime.now().uptimeNanoseconds - then) / 1_000_000))
                    if let hit = rows.first {
                        let lines = try await archive.messages(chat: hit.id)
                        guard lines.count == hit.count, hit.messageID.map({ id in lines.contains { $0.id == id } }) ?? true
                        else { throw PersonalArchiveError.invalid }
                    } else if term.isEmpty { throw PersonalArchiveError.invalid }
                }
                await archive.lock()
                print("chats=\(info.chats) messages=\(info.messages) archived=\(info.archived) empty=\(info.empty) speech=\(info.transcripts) searchMS=\(elapsed)")
                exit(0)
            } catch {
                print((error as? PersonalArchiveError)?.errorDescription ?? "Arşiv denetlenemedi.")
                exit(1)
            }
        }
        dispatchMain()
    }
}
