import Foundation
import Darwin

/// The signed-in helper owns both the credential and the HTTP connection.
/// Separate stdin/stdout pipes for each turn keep the worker's interactive
/// approval channel private, including when two read-only helpers overlap.
enum UnslothStream {
    private static let failed = Problem("Unsloth yanıtı alınamadı. Ayarlar → Bağlantılar’da kayıtlı modeli test et.")
    private static let queue = DispatchQueue(label:"local.yorunge.unsloth-stream",qos:.userInitiated,attributes:.concurrent)
    static func lines(address:String,model:String,body:Data) throws -> AsyncThrowingStream<String,Error> {
        guard let parts=URLComponents(string:address),let scheme=parts.scheme,["http","https"].contains(scheme),
              let host=parts.host,let port=parts.port,address=="\(scheme)://\(host):\(port)/v1",
              let endpoint=try? Endpoint("\(host):\(port)"),endpoint.url.host==host,
              (1...180).contains(model.utf8.count), !model.hasPrefix("-"),
              model.rangeOfCharacter(from:.controlCharacters)==nil,
              body.count<=16_777_216 else {throw Problem("Unsloth hedefi veya istek boyutu geçersiz.")}
        guard let exe=Bundle.main.executableURL?.resolvingSymlinksInPath() else {throw failed}
        let helper=exe.deletingLastPathComponent().appendingPathComponent("yorunge-unsloth")
        guard FileManager.default.isExecutableFile(atPath:helper.path),
              (try? helper.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink)==false else {
            throw Problem("Unsloth bağlantı aracı bulunamadı.")
        }
        let process=Process(),input=Pipe(),output=Pipe()
        process.executableURL=helper
        process.currentDirectoryURL=FileManager.default.temporaryDirectory
        process.arguments=["chat",address,model]
        process.environment=["HOME":NSHomeDirectory(),"PATH":"/usr/bin:/bin","LANG":"en_US.UTF-8"]
        process.standardInput=input
        process.standardOutput=output
        process.standardError=FileHandle.nullDevice
        // A fast helper can exit before waitUntilExit installs its run-loop
        // observer. Register once before launch and latch even an early exit.
        let termination=DispatchGroup()
        termination.enter()
        process.terminationHandler={_ in termination.leave()}
        do {try TerminalAction.startRelay(process)}
        catch {termination.leave();throw error}
        return AsyncThrowingStream { continuation in
            continuation.onTermination = { reason in
                if case .cancelled=reason {TerminalAction.cancelRelay(process)}
            }
            queue.async {
                defer {try? input.fileHandleForWriting.close()}
                do {try input.fileHandleForWriting.write(contentsOf:body)}
                catch {TerminalAction.cancelRelay(process)}
            }
            queue.async {
                defer {TerminalAction.finishRelay(process)}
                let reader=output.fileHandleForReading
                var buffer=Data(), ended=false
                do {
                    while let packet=try reader.read(upToCount:65536), !packet.isEmpty {
                        buffer.append(packet)
                        while let n=buffer.firstIndex(of:10) {
                            let line=String(decoding:buffer[..<n],as:UTF8.self)
                            buffer.removeSubrange(...n)
                            if line.isEmpty {continue}
                            guard !ended, line.hasPrefix("data: ") else {throw failed}
                            if line=="data: [DONE]" {ended=true}
                            else {continuation.yield(line)}
                        }
                        guard buffer.count<=4_194_320 else {throw failed}
                    }
                    // The grace period begins at EOF, never during generation.
                    guard termination.wait(timeout:.now()+5) == .success else {throw failed}
                    // No tool dispatch until the authenticated relay closed cleanly.
                    guard ended, buffer.isEmpty, process.terminationReason == .exit, process.terminationStatus==0 else {throw failed}
                    continuation.yield("data: [DONE]")
                    continuation.finish()
                } catch {
                    TerminalAction.cancelRelay(process)
                    _=termination.wait(timeout:.now()+2)
                    continuation.finish(throwing:failed)
                }
            }
        }
    }
}
