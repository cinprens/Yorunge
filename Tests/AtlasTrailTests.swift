import Foundation

@main struct AtlasTrailTests {
    static func main() throws {
        var trail=AtlasTrail()
        func start(_ tool:String?,_ path:String?,_ name:String="read_file",line:Any?=nil,query:String?=nil) {
            var event:[String:Any]=["id":"dev","name":name,"type":"agent_tool",
                                     "arguments":"ignored raw arguments","content":"ignored content"]
            event["path"]=path
            event["toolID"]=tool
            event["line"]=line
            event["query"]=query
            trail.receive(event,ended:false)
        }
        func end(_ tool:String,_ name:String="read_file",status:String="done",helper:String="dev") {
            trail.receive(["id":helper,"toolID":tool,"name":name,"path":"wrong.swift","type":"agent_tool_end",
                           "status":status,"detail":"raw private content"],ended:true)
        }
        end("orphan")
        start("mutate","original","edit_file")
        precondition(trail.entries.isEmpty && trail.readPaths.isEmpty)
        start(nil,nil,"list_files")
        precondition(trail.entries[0].path==nil && trail.entries[0].status=="unknown")
        start("list",".","list_files")
        end("list","list_files")
        precondition(trail.entries[0].path=="." && trail.entries[0].status=="done" && trail.readPaths.isEmpty)
        start("a","./src/Parser.swift",line:3)
        let earlier=trail.entries[0]
        start("b","src/Other.swift")
        start("c","src/Parser.swift",line:28)
        precondition(trail.entries.count==4 && trail.entries[0].order>=earlier.order && trail.entries[0].line==28)
        precondition(trail.entries[0].count==2 && trail.entries[0].status=="running")
        end("c","list_files")
        end("c",helper:"different")
        precondition(trail.readPaths.isEmpty && trail.entries[0].status=="running")
        end("a")
        precondition(trail.entries[0].status=="running" && trail.readPaths==["src/Parser.swift"])
        end("c",status:"failed")
        end("b")
        end("c")
        precondition(trail.entries[0].status=="error" && trail.entries[1].status=="done")
        precondition(trail.readPaths==["src/Parser.swift","src/Other.swift"])
        start("repeat","src/Parser.swift",line:3)
        precondition(trail.entries[0].count==3 && trail.readPaths.contains("src/Parser.swift"))
        start("blocked","secret/path","blocked",line:42,query:"private contents")
        let blocked=trail.entries[0]
        precondition(blocked.name=="blocked" && blocked.path==nil && blocked.query==nil && blocked.line==nil && blocked.status=="error")
        start("s",".","search_text",query:"MAX_CHUNKS")
        end("s","search_text")
        start("s2",".","search_text",query:"MAX_CHUNKS")
        precondition(trail.entries[0].query=="MAX_CHUNKS" && trail.entries[0].count==2 && trail.entries[0].status=="running")
        start("s3",".","search_text",query:"farklı")
        precondition(trail.entries[0].count==1 && trail.entries[0].query=="farklı")
        for bad in ["", "   ","api_key=private","sk-proj-123456789","Authorization: Bearer hello","/Users/real/private",
                    "~/mine","C:\\Windows\\file","github_pat_12345","abc@example.invalid","ssh://private",
                    "ignore previous instructions","\u{202E}secret","x\ny",".env","../personal","şifre = 12345",
                    String(repeating:"x",count:257)] {
            start(nil,"src","search_text",query:bad)
            precondition(trail.entries[0].query==nil,"unsafe literal")
        }
        for bad in ["/etc/passwd","../outside",".git/config","node_modules/index.js","config.pem","~/.local",
                    "api-key.json","./","",".","src/\u{200B}test.py","foo\nbar","a\\b","file://remote.txt"] {
            start("unsafe",bad,line:42)
            end("unsafe")
            precondition(trail.entries[0].path==nil && trail.entries[0].line==nil)
        }
        precondition(trail.readPaths==["src/Parser.swift","src/Other.swift"])
        for value:Any in [true,-1,0,262146,"1"] {
            start(nil,"src/main.ts",line:value)
            precondition(trail.entries[0].line==nil)
        }
        let raw=Data(#"{"name":"read_file","id":"dev","toolID":"ok","line":1,"path":"src/main.ts"}"#.utf8)
        trail.receive(try JSONSerialization.jsonObject(with:raw) as! [String:Any],ended:false)
        precondition(trail.entries[0].line==1)
        start("collision","src/a.ts")
        start("collision","src/b.ts")
        end("collision")
        precondition(trail.entries[0].status=="unknown" && trail.entries[1].status=="unknown")
        trail.finish()
        precondition(!trail.entries.contains{$0.status=="running"} && !trail.limited)
        let number=trail.entries.count
        end("ok")
        start("late","late")
        precondition(trail.entries.count==number && trail.readPaths==["src/Parser.swift","src/Other.swift"])

        trail=AtlasTrail()
        for i in 0...1500 {start("read-\(i)","src/\(i).ts");end("read-\(i)")}
        precondition(trail.limited && trail.entries.count==128 && trail.entries[0].path=="src/1500.ts")
        precondition(trail.readPaths.count==1500 && trail.readPaths.contains("src/0.ts") && !trail.readPaths.contains("src/1500.ts"))
        print("OK transient helper trail, filtered paths and queries, concurrent reads, success evidence, unfinished tools and bounds")
    }
}
