import Foundation

@main @MainActor struct SpecialistSessionTests {
    static let target=UnslothTarget(address:"http://127.0.0.1:8888/v1",model:"synthetic/Qwen-Team")
    static let worker="""
    import sys,json,time
    def emit(kind, **values):
        print(json.dumps(dict(type=kind,**values)),flush=True)
    job=json.loads(sys.stdin.buffer.readline())
    assert job["model"]=="synthetic/Qwen-Team" and job["provider"]=="unsloth" and job["agent"] is True
    route=job['specialists']
    prompt=job['messages'][-1]['content']
    if route['mode']=='manual':
        assert route==dict(mode='manual',roles=['game','qa'])
        assert 'Yardımcı kullanma' in prompt  # profile only, never the visible request
        emit('agent_start',id='two',task='İnceleme',specialist='qa')
        emit('agent_start',id='one',task='İnceleme',specialist='game')
        emit('agent_tool',id='two',name='read_file')
        emit('agent_end',id='one',ok=True,summary='LOCAL_GAME_REPORT',ms=42)
        if prompt.endswith('Durdurma sınaması'):
            time.sleep(12)
        emit('agent_end',id='two',ok=True,summary='LOCAL_TEST_REPORT',ms=99)
        if prompt.endswith('Kapalı sınaması'):
            assert 'peerReview' not in job
            emit('agent_start',id='blocked',task='Geçersiz',specialist='game',reviewOf='qa')
            emit('peer_review',stage='edited')
        else:
            assert job['peerReview'] is True
            emit('agent_start',id='revA',task='İnceleme',specialist='game',reviewOf='qa')
            emit('agent_start',id='revB',task='İnceleme',specialist='qa',reviewOf='game')
            emit('agent_tool',id='revA',name='read_file')
            emit('agent_end',id='revB',ok=True,summary='LOCAL_REVIEW_B',ms=14)
            if prompt.endswith('İncelemeyi durdur'):
                time.sleep(12)
            emit('agent_end',id='revA',ok=True,summary='LOCAL_REVIEW_A',ms=24)
            emit('peer_review',stage='assessing')
            emit('peer_review',stage='invalid')
    else:
        assert route==dict(mode='solo',roles=[]) and prompt.endswith('Yardımcı ajan kullanma.')
        assert 'peerReview' not in job
        emit('peer_review',stage='readback')
    emit('result',result='Görev bitti.')
    """
    static func wait(_ ready:()->Bool) async throws {
        for _ in 0..<400 {
            if ready() {return}
            try await Task.sleep(for:.milliseconds(20))
        }
        throw Problem("Uzman oturum testi zaman aşımı")
    }

    static func session(_ dir:URL) async throws {
        let store=LocalLibrary(directory:dir.appendingPathComponent("profile"))
        func studio()->Studio {
            let s=Studio(library:store,index:SemanticIndex(embed:{_ in fatalError("no retrieval")}))
            s.applyUnslothProfile(target)
            s.change(.unsloth)
            s.version="fixture"
            return s
        }
        let s=studio()
        precondition(s.teamSettings == .automatic)
        var job=[String:Any]()
        try s.configureAgentJob(&job)
        precondition(job["peerReview"] as? Bool == true)
        s.chooseTeam(.manual,selected:[.game])
        try s.configureAgentJob(&job)
        precondition(job["peerReview"] == nil)
        s.chooseTeam(.auto)
        s.chooseTeam(.manual,selected:[])
        s.chooseTeam(.manual,selected:[.game,.game])
        s.chooseTeam(.manual,selected:[.qa,.game,.performance])
        precondition(s.teamSettings == .automatic)
        s.showConsent=true
        s.chooseTeam(.solo)
        precondition(s.teamSettings == .automatic)
        s.showConsent=false
        s.chooseTeam(.manual,selected:[.game,.qa])
        s.profile.shareWithModel=true
        s.profile.instructions="Yardımcı kullanma"
        let choice=TeamSettings(mode:.manual,selected:[.game,.qa])
        precondition(s.teamSettings == choice)
        let legacy=try JSONDecoder().decode(TeamSettings.self,from:Data(#"{"mode":"manual","selected":["game","qa"]}"#.utf8))
        precondition(legacy==choice && legacy.peerReview)
        s.thread.draft="Ekip çalışmasını incele."
        s.send(confirm:true)
        precondition(s.active)
        s.chooseTeam(.solo)
        try await wait{!s.active}
        let response=s.thread.messages.last!
        precondition(response.problem.isEmpty && response.team?.mode == .manual && response.team?.roles==choice.selected)
        let runs=response.runs.filter{$0.helper && $0.reviewOf==nil}
        precondition(runs.map(\.specialist)==[.qa,.game] && runs.map(\.status)==["done","done"])
        precondition(runs[0].count==1 && runs[0].detail.contains("LOCAL_TEST_REPORT") && runs[1].detail.contains("LOCAL_GAME_REPORT"))
        precondition(runs[0].elapsed==99 && runs[1].elapsed==42 && s.review==nil)
        let reviews=response.runs.filter{$0.reviewOf != nil}
        precondition(response.peerReview == .assessing && reviews.map(\.specialist)==[.game,.qa])
        precondition(reviews.map(\.reviewOf)==[.qa,.game] && reviews.map(\.status)==["done","done"])
        precondition(reviews[0].count==1 && reviews[0].detail.contains("LOCAL_REVIEW_A") && reviews[1].detail.contains("LOCAL_REVIEW_B"))
        s.flush()
        let bytes=try Data(contentsOf:dir.appendingPathComponent("profile/library.json"))
        let text=String(decoding:bytes,as:UTF8.self)
        precondition(!text.contains("LOCAL_GAME_REPORT") && !text.contains("LOCAL_TEST_REPORT") && !text.contains("İnceleme"))
        precondition(!text.contains("LOCAL_REVIEW") && !text.contains("reviewOf") && !text.contains("assessing"))
        let restored=studio()
        precondition(restored.teamSettings==choice && restored.thread.messages.last?.team==nil && restored.thread.messages.last?.runs.isEmpty==true)
        restored.thread.draft="Yardımcı ajan kullanma."
        restored.send(confirm:true)
        try await wait{!restored.active}
        let solo=restored.thread.messages.last!
        precondition(solo.problem.isEmpty && solo.team?.mode == .solo && solo.runs.filter(\.helper).isEmpty)
        precondition(restored.teamSettings==choice && solo.peerReview == nil)
        restored.thread.draft="Durdurma sınaması"
        restored.send(confirm:true)
        try await wait{restored.thread.messages.last?.runs.contains(where:{$0.id=="one" && $0.status=="done"})==true || !restored.active}
        precondition(restored.active)
        restored.stop()
        precondition(restored.thread.messages.last!.runs.filter(\.helper).map(\.status)==["stopped","done"])
        restored.thread.draft="İncelemeyi durdur"
        restored.send(confirm:true)
        try await wait{restored.thread.messages.last?.runs.contains(where:{$0.id=="revB" && $0.status=="done"})==true || !restored.active}
        precondition(restored.active)
        restored.stop()
        let stopped=restored.thread.messages.last!
        precondition(stopped.runs.filter(\.helper).map(\.status)==["done","done","stopped","done"] && stopped.peerReview==nil)
        restored.setAgentMode(true,direct:true)
        precondition(restored.teamSettings == .automatic)
        job.removeAll()
        do {
            try restored.configureAgentJob(&job)
            preconditionFailure("Direct session received EVREN options")
        } catch {precondition(job.isEmpty)}
        restored.setAgentMode(true)
        precondition(restored.teamSettings==choice)
        restored.chooseTeam(.manual,selected:choice.selected,peerReview:false)
        restored.thread.draft="Kapalı sınaması"
        restored.send(confirm:true)
        try await wait{!restored.active}
        let off=restored.thread.messages.last!
        precondition(off.problem.isEmpty && off.peerReview == nil && off.runs.filter(\.helper).count==2)
        restored.flush()
        precondition(!studio().teamSettings.peerReview)
        restored.new()
        precondition(restored.teamSettings == .automatic)
        restored.flush()
    }

    static func eventBoundary() {
        let request=TeamRoute(mode:.manual,roles:[.design],reason:"Test")
        var post=Post(user:false,body:"",runs:[Activity(id:"ticket",name:"edit_file",label:"Dosya")],team:request)
        post.startHelper(key:"ticket",title:"İncele",roleID:"design")
        post.updateHelper(key:"ticket",event:["ok":true],ended:true)
        precondition(post.runs.count==1 && post.runs[0].status=="running")
        post.startHelper(key:"h",title:"Uygulama",roleID:"unsupported")
        post.startHelper(key:"h",title:"Yine",roleID:"qa")
        post.updateHelper(key:"h",event:["ok":true,"summary":" "],ended:true)
        post.updateHelper(key:"h",event:["ok":true,"summary":"Geçersiz"],ended:true)
        precondition(post.runs.count==2 && post.runs[1].status=="empty" && post.runs[1].specialist==nil)
        post.startHelper(key:"single",title:"Tek",roleID:"design",reviewOf:"qa")
        post.team=TeamRoute(mode:.manual,roles:[.design,.qa],reason:"Test")
        post.startHelper(key:"self",title:"Kendi",roleID:"qa",reviewOf:"qa")
        post.startHelper(key:"other",title:"Başka ekip",roleID:"game",reviewOf:"qa")
        post.startHelper(key:"bad",title:"Bilinmeyen",roleID:"qa",reviewOf:"unknown")
        precondition(post.runs.count==2)
    }

    static func main() async throws {
        if CommandLine.arguments.last=="--fixture" {
            guard let script=Bundle.main.url(forResource:"evren_agent",withExtension:"py"),
                  try String(contentsOf:script,encoding:.utf8)==worker else {fatalError("Missing temporary fixture")}
            try await session(script.deletingLastPathComponent())
            return
        }
        eventBoundary()
        let fm=FileManager.default
        let dir=fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("Yorunge-team-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer {try? fm.removeItem(at:dir)}
        try worker.write(to:dir.appendingPathComponent("evren_agent.py"),atomically:false,encoding:.utf8)
        let exe=dir.appendingPathComponent("SpecialistSessionTests")
        try fm.copyItem(at:Bundle.main.executableURL!,to:exe)
        let proc=Process()
        proc.executableURL=exe
        proc.arguments=["--fixture"]
        try proc.run()
        proc.waitUntilExit()
        precondition(proc.terminationStatus==0)
        print("OK EVREN team settings, prompt isolation, solo override, peer reviews, cancellation and archive privacy")
    }
}
