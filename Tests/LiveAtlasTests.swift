import Foundation

@main @MainActor struct LiveAtlasTests {
    // Exercise the real line reader and Studio event dispatch. This temporary
    // bundle contains only our fixture, no CLI, model or credential helper.
    static let worker="""
    import sys,json,time
    def emit(kind, **values):
        print(json.dumps(dict(type=kind,**values)),flush=True)
    job=json.loads(sys.stdin.buffer.readline())
    assert job["model"]=="synthetic/Qwen-Team" and job["provider"]=="unsloth" and job["agent"] is True
    assert job["specialists"]==dict(mode='manual',roles=['developer','qa'])
    emit('agent_start',id='dev',task='Kaynak incelemesi',specialist='developer')
    emit('agent_tool',id='dev',name='read_file',path='src/A.ts',line=1,toolID='a')
    if job['messages'][-1]['content'].endswith('Durdurma sınaması'):
        time.sleep(12)
        sys.exit()
    emit('agent_start',id='test',task='Test incelemesi',specialist='qa')
    emit('agent_tool',id='test',name='list_files',path='.',toolID='a')
    emit('agent_tool_end',id='dev',name='read_file',toolID='a',status='done',detail='ATLAS_PRIVATE_BODY')
    emit('agent_tool_end',id='test',name='list_files',toolID='a',status='done')
    emit('agent_tool',id='dev',name='read_file',path='src/A.ts',line=9,toolID='b')
    emit('agent_tool_end',id='dev',name='read_file',toolID='b',status='failed')
    emit('agent_tool',id='test',name='search_text',path='tests',query='AtlasProbe',toolID='c')
    emit('agent_tool_end',id='test',name='search_text',toolID='c',status='done')
    emit('agent_tool',id='test',name='search_text',path='tests',query='AtlasProbe')
    emit('agent_tool',id='test',name='search_text',query='password=HIDE_ME')
    emit('agent_tool',id='dev',name='blocked',path='private.txt',query='HIDE_ME')
    emit('agent_tool',id='dev',name='read_file',path='src/B.ts',toolID='missing')
    emit('agent_end',id='dev',ok=True,summary='ATLAS_DEV_REPORT',ms=42)
    emit('agent_tool_end',id='dev',name='read_file',toolID='missing',status='done')
    emit('agent_end',id='test',ok=True,summary='ATLAS_QA_REPORT',ms=58)
    emit('tool_start',name='edit_file',path='unverified.ts')
    emit('tool_end',name='edit_file',status='denied')
    emit('result',result='Görev bitti.')
    """

    static func writes() {
        func proposal(_ name:String,_ path:String,_ status:String)->AtlasWrite? {
            AtlasWrite(Activity(id:UUID().uuidString,name:name,label:name,status:status,relativePath:path))
        }
        precondition(proposal("run_command","src/A.ts","done")==nil)
        precondition(proposal("edit_file","../unsafe.ts","done")==nil)
        precondition(proposal("create_file",".env","done")==nil)
        let edits=[proposal("edit_file","src/A.ts","done")!,
                   proposal("create_file","src/New.ts","done")!,
                   proposal("edit_file","src/Z.ts","approval")!,
                   proposal("create_file","src/Denied.ts","denied")!,
                   proposal("create_file","src/Gone.ts","undone")!]
        let inventory=AtlasInventory(project:"Atlas",paths:["src/A.ts","src/Z.ts","src/B.ts"],limited:true)
        let helper=Activity(id:"dev",name:"delegate_task",label:"Dev",inventory:inventory)
        let map=AtlasOverview(helpers:[helper],writes:edits)
        precondition(map.limited && map.count==4 && map.changed==["src/A.ts","src/New.ts"])
        precondition(map.orderedPaths("src")==["src/Z.ts","src/A.ts","src/New.ts","src/B.ts"])
        precondition(map.write?.live==true && map.write?.path=="src/Z.ts")
        precondition(map.edits["src/Denied.ts"]?.label=="Reddedildi" && map.edits["src/Gone.ts"]?.changed==false)
    }

    static func wait(_ ready:()->Bool) async throws {
        for _ in 0..<400 {
            if ready() {return}
            try await Task.sleep(for:.milliseconds(20))
        }
        throw Problem("Canlı atlas testi zaman aşımı")
    }

    static func session(_ dir:URL) async throws {
        let root=dir.appendingPathComponent("AtlasDemo",isDirectory:true)
        let fm=FileManager.default
        for name in ["src","tests","build"] {
            try fm.createDirectory(at:root.appendingPathComponent(name),withIntermediateDirectories:true)
        }
        for path in ["README.md","src/A.ts","src/B.ts","tests/Parser.test.ts",".env","build/ignored.ts","photo.png"] {
            try Data("ATLAS_PRIVATE_BODY".utf8).write(to:root.appendingPathComponent(path))
        }
        try fm.createSymbolicLink(at:root.appendingPathComponent("outside.py"),withDestinationURL:dir.appendingPathComponent("evren_agent.py"))
        let store=LocalLibrary(directory:dir.appendingPathComponent("profile"))
        let cache=dir.appendingPathComponent("cache")
        let s=Studio(library:store,index:SemanticIndex(embed:{_ in fatalError("Unexpected retrieval")}),brainDirectory:cache)
        s.applyUnslothProfile(UnslothTarget(address:"http://127.0.0.1:8888/v1",model:"synthetic/Qwen-Team"))
        s.change(.unsloth)
        s.version="fixture"
        s.folder(root)
        s.chooseTeam(.manual,selected:[.developer,.qa])
        s.thread.draft="Ekip çalışmasını incele."
        s.send(confirm:true)
        precondition(s.active)
        try await wait{!s.active}
        await s.atlasTask?.value
        let result=s.thread.messages.last!
        precondition(result.problem.isEmpty && result.body=="Görev bitti.")
        let helpers=result.runs.filter(\.helper)
        precondition(helpers.map(\.specialist)==[.developer,.qa] && helpers.map(\.status)==["done","done"])
        precondition(helpers.map(\.count)==[4,4] && helpers.map(\.elapsed)==[42,58])
        precondition(helpers[0].detail.contains("ATLAS_DEV_REPORT") && helpers[1].detail.contains("ATLAS_QA_REPORT"))
        precondition(helpers[0].inventory != nil && helpers[1].inventory==nil && !fm.fileExists(atPath:cache.path))
        let edits=result.runs.compactMap(AtlasWrite.init)
        precondition(result.runs.contains{$0.name=="edit_file" && $0.status=="denied"} && edits.isEmpty)
        let map=AtlasOverview(helpers:helpers,writes:edits)
        precondition(map.project=="AtlasDemo" && map.count==4 && !map.limited)
        precondition(map.files==[".":["README.md"],"src":["src/A.ts","src/B.ts"],"tests":["tests/Parser.test.ts"]])
        precondition(map.focused.isEmpty && map.changed.isEmpty && map.read==["src/A.ts"])
        let reread=map.visits["src/A.ts"]!.entry
        precondition(reread.count==2 && reread.line==9 && reread.status=="error")
        precondition(map.visits["src/B.ts"]?.entry.status=="unknown")
        precondition(map.actions["."]?.entry.name=="list_files" && map.searches==3)
        let search=map.actions["tests"]!.entry
        precondition(search.count==2 && search.query=="AtlasProbe" && search.status=="unknown")
        let blocked=helpers[0].trail!.entries.first{$0.name=="blocked"}!
        precondition(blocked.status=="error" && blocked.path==nil && blocked.query==nil)
        let hidden=helpers[1].trail!.entries.first!
        precondition(hidden.name=="search_text" && hidden.query==nil && hidden.path==nil)

        let encoded=try JSONEncoder().encode(helpers)
        let decoded=try JSONDecoder().decode([Activity].self,from:encoded)
        precondition(decoded.allSatisfy{$0.inventory==nil && $0.trail==nil})
        s.flush()
        let bytes=try Data(contentsOf:dir.appendingPathComponent("profile/library.json"))
        for data in [encoded,bytes] {
            let text=String(decoding:data,as:UTF8.self)
            for needle in ["A.ts","Parser.test.ts","AtlasProbe","HIDE_ME","ATLAS_PRIVATE_BODY","inventory","trail"] {
                precondition(!text.contains(needle))
            }
        }
        let restored=try store.load()
        precondition(restored?.current.messages.last?.runs.isEmpty==true)
        precondition(!String(decoding:bytes,as:UTF8.self).contains("ATLAS_DEV_REPORT"))

        s.thread.draft="Durdurma sınaması"
        s.send(confirm:true)
        try await wait{!s.active || s.thread.messages.last?.runs.contains{$0.trail?.entries.first?.status=="running"}==true}
        precondition(s.active)
        let live=AtlasOverview(helpers:s.thread.messages.last!.runs.filter(\.helper),writes:[])
        precondition(live.focused["src"]?.specialist == .developer && live.read.isEmpty)
        s.stop()
        let stopped=s.thread.messages.last!.runs.filter(\.helper)
        precondition(stopped.count==1 && stopped[0].status=="stopped" && stopped[0].trail?.entries.first?.status=="unknown")
        let final=AtlasOverview(helpers:stopped,writes:[])
        precondition(final.focused.isEmpty && final.read.isEmpty)
    }

    static func main() async throws {
        if CommandLine.arguments.last=="--fixture" {
            guard let script=Bundle.main.url(forResource:"evren_agent",withExtension:"py"),
                  try String(contentsOf:script,encoding:.utf8)==worker else {fatalError("Missing temporary fixture")}
            try await session(script.deletingLastPathComponent())
            return
        }
        writes()
        let fm=FileManager.default
        let dir=fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("Yorunge-atlas-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer {try? fm.removeItem(at:dir)}
        try worker.write(to:dir.appendingPathComponent("evren_agent.py"),atomically:false,encoding:.utf8)
        let exe=dir.appendingPathComponent("LiveAtlasTests")
        try fm.copyItem(at:Bundle.main.executableURL!,to:exe)
        let proc=Process()
        proc.executableURL=exe
        proc.arguments=["--fixture"]
        proc.environment=["PATH":"/usr/bin:/bin","HOME":dir.path,"TMPDIR":dir.path]
        try proc.run()
        proc.waitUntilExit()
        precondition(proc.terminationStatus==0)
        print("OK live atlas dispatch, inventory, counters, verified reads, writes, privacy and cancellation")
    }
}
