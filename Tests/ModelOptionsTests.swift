import Foundation

@main @MainActor struct ModelOptionsTests {
    static func parsing() throws {
        func features(_ fields:String) throws -> ModelFeatures {
            try ModelFeatures.parse(Data(("{\"data\":[{\"id\":\"other\",\"context_length\":4096},"
                + "{\"id\":\"q\",\"loaded\":false,\"context_length\":65536},{\"id\":\"q\"," + fields + "}]}").utf8),model:"q")
        }
        let f=try features(#""loaded":true,"context_length":8192,"native_context_length":262144,"max_context_length":131072,"capabilities":{"vision":true,"reasoning":true,"reasoning_always_on":false,"reasoning_effort_levels":["high","low","high","ignored","xhigh"]}"#)
        precondition(f.contextLength==8192 && f.vision==true && f.reasoning==true && f.alwaysOn==false)
        precondition(f.levels==["low","high","xhigh"])
        for fields in [#""native_context_length":262144,"max_context_length":131072"#,
                       #""context_length":511"#, #""context_length":16777217"#] {
            let missing=try features(fields)
            precondition(missing.contextLength==nil && missing.vision==nil && missing.levels.isEmpty)
        }
        for fields in [#""loaded":false"#, #""context_length":true"#, #""capabilities":{"vision":"true"}"#] {
            precondition((try? features(fields))==nil)
        }
        precondition((try? ModelFeatures.parse(Data(repeating:32,count:2_097_153),model:"q"))==nil)
        precondition(ThinkingMode.allCases.map(\.rawValue)==["quick","balanced","max","ultra"])
        precondition(ThinkingMode.allCases.map(\.budget)==[8192,8192,16384,24576])
        precondition(ThinkingMode.allCases.map(\.effort)==[nil,"low","high","xhigh"])
        func tokens(_ json:String,_ capacity:Int?=8192)->TokenUse? {
            TokenUse.parse(Data(json.utf8),capacity:capacity)
        }
        let usage=tokens(#"{"prompt_tokens":25,"completion_tokens":4,"context_length":4096}"#)
        precondition(usage?.capacity==4096 && usage?.total==29)
        precondition(tokens(#"{"prompt_tokens":1,"completion_tokens":0,"context_length":-1}"#)?.capacity==8192)
        precondition(tokens(#"{"prompt_tokens":25,"completion_tokens":4}"#,nil)?.capacity==nil)
        for bad in ["{}",#"{"prompt_tokens":1}"#,#"{"prompt_tokens":0,"completion_tokens":1}"#,
                    #"{"prompt_tokens":1,"completion_tokens":-1}"#,#"{"prompt_tokens":true,"completion_tokens":4}"#,
                    #"{"prompt_tokens":16777217,"completion_tokens":0}"#,#"{"prompt_tokens":1,"completion_tokens":16777217}"#,
                    #"{"prompt_tokens":1.5,"completion_tokens":4}"#] {
            precondition(tokens(bad)==nil)
        }
    }

    // Only these temporary, offline stand-ins can receive the synthetic image.
    static let metadata="""
    #!/usr/bin/python3 -I
    import json, sys
    assert sys.argv[1:3] == ["model-info", "http://127.0.0.1:8888/v1"]
    model=sys.argv[3]
    print(json.dumps(dict(contextLength=8192,vision=model!="blind",reasoning=model!="plain",
                          alwaysOn=model=="always",levels=["low","high"])))
    """
    static let agent="""
    import json, sys, base64
    job=json.loads(sys.stdin.buffer.readline())
    assert job["model"]=="synthetic" and job["thinking"]=="ultra" and job["effortLevels"]==["low","high"]
    assert len(job["images"])==1 and base64.b64decode(job["images"][0]).startswith(bytes([255,216]))
    assert job["images"][0] not in str(job["messages"])
    assert job["messages"][-1]["content"].strip()
    print(json.dumps(dict(type="context_usage",prompt_tokens=200,completion_tokens=30)))
    print(json.dumps(dict(type="context_usage",prompt_tokens=305,completion_tokens=25)))
    print(json.dumps(dict(type="context_usage",prompt_tokens=-1,completion_tokens=0)))
    print(json.dumps(dict(type="result",result="OK",usage=dict(completion_tokens=55))))
    """
    static let png=Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO++pO8AAAAASUVORK5CYII=")!
    static func wait(_ ready:()->Bool) async throws {
        for _ in 0..<500 {
            if ready() {return}
            try await Task.sleep(for:.milliseconds(10))
        }
        throw Problem("Offline fixture timed out")
    }
    static func studio(_ model:String="synthetic") -> Studio {
        let s=Studio(index:SemanticIndex(embed:{_ in fatalError("Unexpected model request")}))
        s.change(.unsloth)
        s.applyUnslothProfile(UnslothTarget(address:"http://127.0.0.1:8888/v1",model:model))
        s.version="test"
        return s
    }
    static func session(_ dir:URL) async throws {
        let s=studio()
        precondition(s.evrenAgentMode && s.canAttachImages && s.thinkingMode == .balanced)
        precondition(s.currentPrompt.isEmpty && s.draftImages.isEmpty)
        await s.refreshModelFeatures()
        precondition(s.modelFeatures?.vision==true && s.modelFeatures?.contextLength==8192)
        s.addImageData(Data("invalid".utf8))
        try await wait{!s.importingImages}
        precondition(!s.note.isEmpty && s.draftImages.isEmpty)
        let file=dir.appendingPathComponent("private-name.png")
        try png.write(to:file)
        s.addImageFiles(Array(repeating:file,count:4))
        precondition(!s.importingImages && s.draftImages.isEmpty && !s.note.isEmpty)
        s.addImageFiles([file,file,file])
        precondition(s.importingImages && !s.canAttachImages)
        s.send()
        precondition(!s.showConsent && !s.active)
        try await wait{!s.importingImages}
        precondition(s.draftImages.count==3 && !s.canAttachImages)
        s.addImageData(png)
        precondition(!s.importingImages && s.draftImages.count==3)
        for image in s.draftImages.dropFirst() {s.removeImage(image.id)}
        let picture=s.draftImages[0]
        precondition(s.canAttachImages && s.draftImages.count==1)
        let fallback=s.currentPrompt
        precondition(!fallback.isEmpty && fallback.contains("incele"))
        s.thread.draft="  Test  "
        precondition(s.currentPrompt=="Test")
        s.thread.draft=""
        s.chooseThinking(.ultra)
        var job=[String:Any]()
        try s.configureAgentJob(&job)
        let base64=picture.data.base64EncodedString()
        precondition(job["images"] as? [String]==[base64] && job["thinking"] as? String=="ultra")
        precondition(job["effortLevels"] as? [String]==["low","high"])
        s.send()
        precondition(s.showConsent && !s.active)
        s.chooseThinking(.quick)
        s.removeImage(picture.id)
        precondition(s.thinkingMode == .ultra && s.draftImages==[picture])
        s.showConsent=false
        s.send(confirm:true)
        precondition(s.active && s.draftImages.isEmpty && !s.canAttachImages)
        try await wait{!s.active}
        let posts=s.thread.messages
        precondition(posts.count==2 && posts[0].body==fallback && posts[0].imageCount==1)
        precondition(posts[1].body=="OK" && posts[1].thinking == .ultra && posts[1].tokens==55)
        precondition(posts[1].contextUsage==TokenUse(prompt:305,completion:25,capacity:8192))
        precondition(s.images(for:posts[0].id)==[picture])
        var next=[String:Any]()
        try s.configureAgentJob(&next)
        precondition(next["images"]==nil && !s.requestMessages("Next").description.contains(base64))
        let store=LocalLibrary(directory:dir.appendingPathComponent("archive"))
        try store.save(LibraryState(current:s.thread))
        let bytes=try Data(contentsOf:dir.appendingPathComponent("archive/library.json"))
        let text=String(decoding:bytes,as:UTF8.self).replacingOccurrences(of:"\\/",with:"/")
        precondition(!text.contains(base64) && !text.contains("private-name") && !text.contains("data:image"))
        let restored=try store.load()!.current
        precondition(restored.messages[0].imageCount==1 && restored.messages[1].contextUsage==posts[1].contextUsage)
        precondition(restored.thinking == .ultra)
        s.thread.messages[1].problem="Test"
        s.addImageFiles([file,file])
        s.recoverRequest(posts[1].id)
        precondition(s.importingImages && s.thread.draft.isEmpty && s.draftImages.isEmpty)
        try await wait{!s.importingImages}
        s.recoverRequest(posts[1].id)
        precondition(s.thread.draft.isEmpty && s.draftImages.count==2)
        for image in s.draftImages {s.removeImage(image.id)}
        s.recoverRequest(posts[1].id)
        precondition(s.draftImages==[picture] && s.thread.draft==fallback)
        s.new()
        precondition(s.draftImages.isEmpty && s.images(for:posts[0].id).isEmpty)
    }
    static func isolation() async throws {
        let s=studio()
        s.addImageData(png)
        precondition(s.importingImages)
        s.thread.projectID=UUID()
        precondition(!s.importingImages && s.draftImages.isEmpty)
        s.addImageData(png)
        try await wait{!s.importingImages}
        precondition(s.draftImages.count==1)
        s.thread.root=FileManager.default.temporaryDirectory
        precondition(s.draftImages.isEmpty)
        s.addImageData(png)
        try await wait{!s.importingImages}
        s.setAgentMode(true,direct:true)
        var job=[String:Any]()
        precondition(s.draftImages.isEmpty && !s.canAttachImages && (try? s.configureAgentJob(&job))==nil)
        s.setAgentMode(false)
        s.addImageData(png)
        precondition(!s.importingImages && !s.imageEnabled)
        s.setAgentMode(true)
        s.addImageData(png)
        try await wait{!s.importingImages}
        s.applyUnslothProfile(nil)
        precondition(s.unslothChanged && s.draftImages.isEmpty && !s.imageEnabled)
        let blind=studio("blind")
        blind.addImageData(png)
        try await wait{!blind.importingImages}
        await blind.refreshModelFeatures()
        precondition(!blind.imageEnabled && !blind.canAttachImages && (try? blind.configureAgentJob(&job))==nil)
        let always=studio("always")
        await always.refreshModelFeatures()
        always.chooseThinking(.quick)
        precondition((try? always.configureAgentJob(&job))==nil)
        let plain=studio("plain")
        await plain.refreshModelFeatures()
        var unsupported=[String:Any]()
        try plain.configureAgentJob(&unsupported)
        precondition(unsupported["thinking"]==nil && unsupported["effortLevels"]==nil)
    }
    static func main() async throws {
        let fm=FileManager.default
        if CommandLine.arguments.last=="--offline" {
            guard let helper=Bundle.main.url(forAuxiliaryExecutable:"yorunge-unsloth"),
                  let launcher=Bundle.main.url(forResource:"evren_agent",withExtension:"py"),
                  try String(contentsOf:helper,encoding:.utf8)==metadata,
                  try String(contentsOf:launcher,encoding:.utf8)==agent else {fatalError("Unexpected fixture")}
            try await session(helper.deletingLastPathComponent())
            try await isolation()
            return
        }
        try parsing()
        let root=fm.temporaryDirectory.appendingPathComponent("Yorunge-ModelTests-"+UUID().uuidString)
        try fm.createDirectory(at:root,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer {try? fm.removeItem(at:root)}
        let helper=root.appendingPathComponent("yorunge-unsloth"), child=root.appendingPathComponent("ModelOptionsTests")
        try metadata.write(to:helper,atomically:false,encoding:.utf8)
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:helper.path)
        try agent.write(to:root.appendingPathComponent("evren_agent.py"),atomically:false,encoding:.utf8)
        try fm.copyItem(at:Bundle.main.executableURL!,to:child)
        let process=Process()
        process.executableURL=child
        process.arguments=["--offline"]
        try process.run()
        process.waitUntilExit()
        precondition(process.terminationStatus==0)
        print("OK model metadata, context usage, effort, image draft isolation, offline delivery and archive privacy")
    }
}
