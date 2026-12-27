import Foundation
import Combine

/// One local Python preview per explicit user decision. Neither the project
/// location nor the chat session is part of the execution interface.
@MainActor final class PreviewPython: ObservableObject {
    nonisolated static let command = "python3 -I -B main.py"
    @Published private(set) var running = false
    @Published private(set) var output = ""
    @Published private(set) var failed = false
    private var current: PreviewPythonJob?

    func runApproved(_ code:Data) {
        guard !running else {return}
        guard code.count <= 256 * 1024, !code.contains(0), String(data:code,encoding:.utf8) != nil else {
            failed=true
            output="Python için en fazla 256 KiB boyutunda bir UTF-8 metni seç."
            return
        }
        let job=PreviewPythonJob()
        current=job
        output=""
        failed=false
        running=true
        Task.detached(priority:.userInitiated) { [weak self] in
            let result: (String, Bool)
            do {result=try job.execute(code)}
            catch {result=("Python önizlemesi başlatılamadı. Yerel çalıştırıcıyı kontrol et.",true)}
            await self?.finish(job,result)
        }
    }

    private func finish(_ job:PreviewPythonJob,_ result:(String,Bool)) {
        guard current === job else {return}
        current=nil
        output=result.0
        failed=result.1
        running=false
    }

    func stop() {
        guard let job=current else {return}
        current=nil
        job.cancel()
        output="Durduruldu."
        failed=false
        running=false
    }

    deinit {current?.cancel()}
}

private final class PreviewPythonJob: @unchecked Sendable {
    private let process=Process()
    private let lock=NSLock()
    private var cancelled=false
    private enum Failure:Error {case invalid}

    func cancel() {
        lock.withLock {
            cancelled=true
            if process.isRunning {process.terminate()}
        }
    }

    private struct Event:Decodable {
        let type:String
        let id,name,root,path,preview,status,detail,text:String?
    }

    func execute(_ code:Data) throws -> (String,Bool) {
        let fm=FileManager.default
        guard let worker=Bundle.main.url(forAuxiliaryExecutable:"yorunge-local"),
              (try worker.resourceValues(forKeys:[.isSymbolicLinkKey])).isSymbolicLink == false else {
            throw Failure.invalid
        }
        let dir=fm.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("Yorunge-Python-"+UUID().uuidString,isDirectory:true).standardizedFileURL
        try fm.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer {try? fm.removeItem(at:dir)}
        let file=dir.appendingPathComponent("main.py")
        try code.write(to:file,options:.withoutOverwriting)

        let input=Pipe(),output=Pipe()
        let writer=input.fileHandleForWriting
        func send(_ message:[String:Any]) throws {
            var data=try JSONSerialization.data(withJSONObject:message)
            data.append(10)
            try lock.withLock {
                guard !cancelled,process.isRunning else {throw Failure.invalid}
                try writer.write(contentsOf:data)
            }
        }
        let command=PreviewPython.command
        let arguments=String(decoding:try JSONEncoder().encode(["command":command]),as:UTF8.self)
        try lock.withLock {
            guard !cancelled else {throw Failure.invalid}
            process.executableURL=worker
            process.arguments=["--evren-tool"]
            process.currentDirectoryURL=dir
            process.environment=["PATH":"/usr/bin:/bin","LANG":"en_US.UTF-8"]
            process.standardInput=input
            process.standardOutput=output
            process.standardError=FileHandle.nullDevice
            try process.run()
        }
        defer {
            try? writer.close()
            if process.isRunning {process.terminate()}
            process.waitUntilExit()
        }
        try send(["name":"run_command","root":dir.path,"arguments":arguments])
        var pending=Data(),approved=false,executing=false
        let decoder=JSONDecoder()
        while true {
            let chunk=output.fileHandleForReading.availableData
            guard !chunk.isEmpty else {break}
            pending.append(chunk)
            guard pending.count<=131072 else {throw Failure.invalid}
            while let newline=pending.firstIndex(of:10) {
                let event=try decoder.decode(Event.self,from:pending[..<newline])
                pending.removeSubrange(...newline)
                switch event.type {
                case "approval":
                    // The user already inspected this exact script and command.
                    // Forward that one-use decision only to this matching worker.
                    guard !approved, event.name=="run_command", event.preview==command,
                          event.root==dir.path, event.path=="", let id=event.id, UUID(uuidString:id) != nil,
                          try Data(contentsOf:file)==code else {throw Failure.invalid}
                    try send(["type":"decision","id":id,"allow":true])
                    approved=true
                    try writer.close()
                case "executing":
                    guard approved,!executing,event.name=="run_command" else {throw Failure.invalid}
                    executing=true
                case "tool_result":
                    guard approved,executing, let text=event.text else {throw Failure.invalid}
                    let prefix=command+"\n\n"
                    let detail=event.detail ?? ""
                    if event.status=="done", detail.hasPrefix(prefix) {
                        return (String(detail.dropFirst(prefix.count)),false)
                    }
                    return (detail.isEmpty ? text : detail,true)
                default: throw Failure.invalid
                }
            }
        }
        throw Failure.invalid
    }
}
