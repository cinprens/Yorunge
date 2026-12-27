import Foundation
import Darwin

@main struct UnslothCommand {
    // AppKit owns the main thread for the entire setup. The other commands are
    // headless and never start a GUI event loop.
    @MainActor static func main() {
        signal(SIGPIPE, SIG_IGN)
        let args = Array(CommandLine.arguments.dropFirst())
        if args.first == "setup-gui" {
            do {
                guard args.count <= 2 else {throw Problem("Kurulum için yalnızca sunucu adresi verilebilir.")}
                let suggested = args.count == 2 ? try UnslothAddress(args[1]) : nil
                exit(runUnslothSetup(suggested:suggested) ? 0 : 2)
            } catch { fail(error) }
        }
        Task.detached {
            do { try await perform(args); exit(0) }
            catch { fail(error) }
        }
        dispatchMain()
    }

    static func fail(_ error:Error) -> Never {
        let safe=(error as? Problem)?.errorDescription ?? "Unsloth bağlantısı tamamlanamadı."
        try? FileHandle.standardError.write(contentsOf:Data((safe+"\n").utf8))
        exit(1)
    }

    static func perform(_ args:[String]) async throws {
        let stdout=FileHandle.standardOutput
        if args == ["status"] {
            guard let profile=try? UnslothProfile.load() else {try stdout.write(contentsOf:Data("{}".utf8));return}
            try stdout.write(contentsOf:JSONEncoder().encode(profile))
            return
        }
        guard args.count==3, ["models","chat","model-info"].contains(args[0]) else {
            throw Problem("Önce evren-yerel unsloth kur çalıştır.")
        }
        let expected=UnslothProfile(address:args[1],model:args[2])
        let api=try UnslothProfile.client(expected:expected)
        if args[0]=="model-info" {
            let info=try await api.modelInfo(expected.model)
            try stdout.write(contentsOf:JSONEncoder().encode(info))
        } else if args[0]=="models" {
            let models=try await api.models()
            guard models.contains(expected.model) else {throw Problem("Kayıtlı model sunucuda bulunamadı. Modeli yükle veya yeniden seç.")}
            let list:[String:Any]=["object":"list","data":[["id":expected.model,"object":"model","owned_by":"unsloth"]]]
            try stdout.write(contentsOf:JSONSerialization.data(withJSONObject:list))
        } else {
            let data=FileHandle.standardInput.readDataToEndOfFile()
            try await api.chat(data,model:expected.model) {chunk in try stdout.write(contentsOf:chunk)}
        }
    }
}
