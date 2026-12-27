import Foundation

// Loopback-only test executable. Never included in Yörünge.app.
@main struct Probe {
    static func main() async {
        do {
            let args = Array(CommandLine.arguments.dropFirst())
            let location = URL(fileURLWithPath:CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("port")
            let port = try String(contentsOf:location,encoding:.utf8)
            let endpoint=try UnslothAddress("http://127.0.0.1:\(port)/v1")
            let model="unsloth/fixture"
            let secret="dummy-local-key-for-automated-tests"
            let api=try UnslothAPI(server:endpoint,key:secret)
            if args==["status"] {
                try FileHandle.standardOutput.write(contentsOf:JSONEncoder().encode(UnslothProfile(address:endpoint.address,model:model)))
                return
            }
            if args==["validate"] {
                for bad in ["https://example.org:443/v1","http://8.8.8.8:8888/v1","http://localhost:8888/v1?a=b","127.0.0.1:0","127.0.0.1:8888//","http://user:pass@127.0.0.1:8888","http://127.0.0.1:8888/v1#dummy"] {
                    precondition((try? UnslothAddress(bad)) == nil)
                }
                precondition((try? UnslothAddress("http://192.168.1.123:8888/v1"))?.insecureLAN==true)
                precondition((try? UnslothAddress("https://192.168.1.123:8888/v1"))?.insecureLAN==false)
                precondition((try? UnslothAPI(server:endpoint,key:"test\r\nAuthorization: x"))==nil)
                return
            }
            guard args.count==3, args[1]==endpoint.address, args[2]==model else {exit(1)}
            if args[0]=="models" {
                guard try await api.models()==[model] else {exit(2)}
                print("{\"object\":\"list\",\"data\":[{\"id\":\"unsloth/fixture\",\"object\":\"model\"}]}")
            } else {
                let body=FileHandle.standardInput.readDataToEndOfFile()
                try await api.chat(body,model:model) {chunk in try FileHandle.standardOutput.write(contentsOf:chunk)}
            }
        } catch {exit(1)}
    }
}
