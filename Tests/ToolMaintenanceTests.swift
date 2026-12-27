import Foundation

// Real production router, store, scheduler and JavaScriptCore runner. This
// fixture has neither a chat helper nor an embedding client.
@main @MainActor struct ToolMaintenanceTests {
    static func main() async throws {
        let fm=FileManager.default
        let directory=fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString,isDirectory:true)
        defer {try? fm.removeItem(at:directory)}
        let old=FactoryRecipe(id:UUID(),name:"Taşıma Kapasitesi İksir Sayısı",summary:"Çantaya sığan iksirleri hesaplar.",
                             labels:["Taşıma kapasitesi","İksir ağırlığı"],code:"const n=Math.floor(num(0)/num(1)); return n+' tam iksir sığar, kapasiteden '+(num(0)-n*num(1))+' birim boş kalır.';",
                             tests:[.init(input:"60|12",expected:"5 tam iksir sığar, kapasiteden 0 birim boş kalır."),
                                    .init(input:"25|4",expected:"6 tam iksir sığar, kapasiteden 1 birim boş kalır.")])
        let file=CheckedDataFile(directory:directory,name:"tools.json",maxBytes:102400,localOnly:true)
        let data=try JSONEncoder().encode([old])
        guard file.save(data) else {throw Problem("İlk örnek kaydedilemedi.")}
        let app=Studio(kitchenDirectory:directory)
        try await exercise(app,old:old,directory:directory)
        precondition(!ToolMaintenance.requested("Kutu Adedi hatasız çalışıyor"))
        precondition(!ToolMaintenance.requested("Kutu Adedi aracını geliştirmeni istemiyorum"))
        precondition(ToolMaintenance.requested("Kutu Adedi aracını genişlet"))
    }

    static func exercise(_ app:Studio,old:FactoryRecipe,directory:URL) async throws {
        defer {app.shutdown()}
        let k=app.kitchen
        guard k.automatic,!app.ready,!app.serverUp,!app.toolAgent.canRank("örnek"),
              Bundle.main.url(forAuxiliaryExecutable:"yorunge-local")==nil,
              Bundle.main.url(forAuxiliaryExecutable:"yorunge-unsloth")==nil else {throw Problem("İzole deneme gerekiyor.")}
        app.localTools.toggleFavorite(old.id)
        precondition(k.recipes==[old] && old.audit==nil)
        for _ in 0..<400 {
            if k.recipes.first?.audit != nil && !k.busy {break}
            try await Task.sleep(for:.milliseconds(50))
        }
        guard let updated=k.recipes.first,updated.audit?.passed==18,updated.audit?.repaired==true,updated.audit?.issue==nil
        else {throw Problem("Denetim tamamlanmadı. "+k.status+" "+k.warning)}
        precondition(updated.tests==old.tests && updated.labels==old.labels && updated.id==old.id && updated.code != old.code)
        precondition(k.feed.last?.toolID==old.id && k.recipes.count==1 && app.localTools.favorites.contains(old.id))
        print("Idle correction:",k.status,"id preserved:",updated.id==old.id)
        let fresh=Studio(kitchenDirectory:directory)
        defer {fresh.shutdown()}
        precondition(fresh.kitchen.recipes==[updated] && !ToolMaintenance.due(updated))
        guard let entry=fresh.localTools.items.first(where:{$0.id==old.id}),entry.factory==updated else {throw Problem("Araç bulunamadı")}
        let phrases=[
            ("1037 boş yerim var, tanesi 12 ağırlık olan iksirden kaç tane sığar?","1037|12","86","5"),
            ("İksirin tanesi 12 ağırlık, çantamda 1037 boş yer var, kaç pot alırım?","1037|12","86","5"),
            ("abi 0,3 kapasiteye 0,1 ağırlığında kaç iksir sığar?","0,3|0,1","3","0"),
            ("1037 12 ile iksir sayısını hesapla","1037|12","86","5"),
            ("Çantamda 1037 boş yer var, bir iksir 12 ağırlığında, kaç tane sığar?","1037|12","86","5")
        ]
        for (text,args,number,left) in phrases {
            fresh.toolRequest=nil
            fresh.thread.draft=text
            fresh.send()
            guard !fresh.active,!fresh.recalling,fresh.thread.messages.isEmpty,
                  case .run(let item,let value,nil)=fresh.toolRequest?.destination,item==entry,args==value
            else {throw Problem(text)}
            let output=try await updated.run(updated.arguments(value))
            print(text,"→",value,"→",output)
            precondition(output=="\(number) tam iksir sığar, kapasiteden \(left) birim boş kalır.")
        }
        for args in [["-3","2"],["5","0"],["1","-3"]] {
            let rejected=try? await updated.run(args)
            precondition(rejected==nil)
        }
        print("OK • reloaded, deterministic direct inputs, negative and zero checks; messages:",fresh.thread.messages.count)
    }
}
