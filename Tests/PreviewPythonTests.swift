import Foundation

@MainActor @main struct PreviewPythonTests {
    static func main() async throws {
        let runner=PreviewPython()
        let files=FileManager.default
        let test=files.temporaryDirectory.appendingPathComponent("PreviewFixture-"+UUID().uuidString)
        try files.createDirectory(at:test,withIntermediateDirectories:false)
        defer {try? files.removeItem(at:test)}
        let outside=test.appendingPathComponent("outside.txt")
        try Data("PRIVATE_FIXTURE".utf8).write(to:outside)
        let encoder=JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let literal=String(decoding:try encoder.encode(outside.path),as:UTF8.self)
        setenv("YORUNGE_PREVIEW_FIXTURE","PRIVATE_FIXTURE",1)
        func run(_ source:String) async throws -> String {
            runner.runApproved(Data(source.utf8))
            for _ in 0..<500 {
                if !runner.running {return runner.output}
                try await Task.sleep(for:.milliseconds(20))
            }
            runner.stop()
            fatalError("Python preview stalled")
        }
        precondition(PreviewPython.command == "python3 -I -B main.py")
        let result=try await run("""
        import os, socket, sys, pathlib
        assert sys.flags.isolated and sys.dont_write_bytecode
        assert os.stat('.').st_mode & 0o777 == 0o700
        assert os.listdir('.') == ['main.py']
        assert os.getenv('YORUNGE_PREVIEW_FIXTURE') is None
        try:
            open(\(literal)).read()
            raise AssertionError('read outside preview')
        except PermissionError:
            pass
        try:
            socket.socket().bind(('127.0.0.1',0))
            raise AssertionError('network access')
        except PermissionError:
            pass
        print('Merhaba', 6*7)
        print(pathlib.Path.cwd())
        """)
        precondition(!runner.failed && result.contains("Merhaba 42"),result)
        let path=String(result.split(separator:"\n").last!)
        precondition(path.contains("Yorunge-Python-") && !files.fileExists(atPath:path))
        let failure=try await run("raise ValueError('Örnek hata')")
        precondition(runner.failed && failure.contains("Örnek hata"),failure)
        for bad in [Data([0xff]), Data([0]), Data(repeating:65,count:256*1024+1)] {
            runner.runApproved(bad)
            precondition(!runner.running && runner.failed)
        }
        let clipped=try await run("print('z'*10000)")
        precondition(!runner.failed && clipped.contains("sınırlandı") && clipped.count < 8400)
        runner.runApproved(Data("import time; time.sleep(2); print('late')".utf8))
        try await Task.sleep(for:.milliseconds(250))
        precondition(runner.running)
        runner.stop()
        precondition(!runner.running && runner.output=="Durduruldu.")
        let replacement=try await run("print('Yeni çalışma')")
        try await Task.sleep(for:.milliseconds(250))
        precondition(!runner.failed && runner.output==replacement && replacement.contains("Yeni çalışma"))
        print("OK Python preview, copy isolation, no network, error, limits, cleanup and cancellation")
    }
}
