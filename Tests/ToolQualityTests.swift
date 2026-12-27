import Foundation

/// Build in a fixture directory next to a copy of the real yorunge-factory.
/// No model, application profile, keychain or network service is involved.
@main struct ToolQualityTests {
    private static func recipe(_ name:String,_ labels:[String],_ code:String,
                               _ a:(String,String),_ b:(String,String)) -> FactoryRecipe {
        FactoryRecipe(id:UUID(),name:name,summary:"Denetim için kurmaca örnek.",labels:labels,code:code,
                      tests:[.init(input:a.0,expected:a.1),.init(input:b.0,expected:b.1)])
    }

    private static func reject(_ item:FactoryRecipe,reason:String) async throws {
        do {
            _=try await ToolQuality.verify(item)
            fatalError("Hatalı araç kabul edildi.")
        } catch let problem as Problem {
            precondition(problem.localizedDescription.contains(reason),problem.localizedDescription)
            precondition(!problem.localizedDescription.contains("PRIVATE"))
        }
    }

    private static func potions() async throws {
        let name="Taşıma Kapasitesi İksir Sayısı",labels=["Taşıma kapasitesi","İksir ağırlığı"]
        let a=("50000|250","200 tam iksir sığar, kapasiteden 0 birim boş kalır.")
        let b=("12000|700","17 tam iksir sığar, kapasiteden 100 birim boş kalır.")
        let old=recipe(name,labels,#"""
        const cap=num(0), weight=num(1), n=Math.floor(cap/weight);
        return n + " tam iksir sığar, kapasiteden " + (cap - n * weight) + " birim boş kalır.";
        """#,a,b)
        try await old.verify()
        try await reject(old,reason:"İksir kontrolü")
        guard let fixed=ToolQuality.repair(old) else {fatalError("Kayıtlı tarif düzeltilemedi.")}
        precondition(fixed.id==old.id && fixed.name==old.name && fixed.labels==old.labels)
        precondition(fixed.tests==old.tests && fixed.summary==old.summary && fixed.code != old.code)
        precondition(ToolQuality.repair(fixed)==nil)
        let count=try await ToolQuality.verify(fixed)
        precondition(count==18)
        for (fields,result) in [
            (["0.3","0.1"],"3 tam iksir sığar, kapasiteden 0 birim boş kalır."),
            (["  +.5 ",",125"],"4 tam iksir sığar, kapasiteden 0 birim boş kalır."),
            (["1000000000000000000,010","0,0300"],"33333333333333333333 tam iksir sığar, kapasiteden 0,02 birim boş kalır.")
        ] {
            let actual=try await fixed.run(fields)
            precondition(actual==result,actual)
        }
        for fields in [["3","0,00"],["-0,01","2"],["3","2.0,3"],["3","1e-1"]] {
            do {
                _=try await fixed.run(fields)
                fatalError("Geçersiz iksir girdisi kabul edildi.")
            } catch let error as Problem {
                precondition(error.localizedDescription.contains("Araç çalışırken hata"))
            }
        }
        let noGuard=recipe(name,labels,"if (args[1]==='0') return '0';\n"+fixed.code,a,b)
        try await reject(noGuard,reason:"Negatif kapasite")
        precondition(ToolQuality.repair(recipe(name,labels.reversed(),old.code,a,b))==nil)
        precondition(ToolQuality.repair(recipe(name,labels,old.code,a,(b.0,"PRIVATE")))==nil)
        precondition(ToolQuality.repair(recipe("Başka bir ad",labels,old.code,a,b))==nil)
        var another=recipe(name,labels,old.code,("2|5","0 tam iksir sığar, kapasiteden 2 birim boş kalır."),b)
        another.origins=["örnek"]
        another.regression=[.init(input:"1,5|0,4",expected:"3 tam iksir sığar, kapasiteden 0,3 birim boş kalır.")]
        guard let upgraded=ToolQuality.repair(another) else {fatalError("Ek sınamalar korunmadı.")}
        precondition(upgraded.origins==another.origins && upgraded.allTests==another.allTests)
        let checked=try await ToolQuality.verify(upgraded)
        precondition(checked==19)
    }

    static func main() async throws {
        try await potions()
        let count=recipe("Kutu Adedi",["Kutu","Adet"],"return num(0)*num(1);",("3|7","21"),("8|4","32"))
        let frame=recipe("Çerçeve Çevresi",["En","Boy"],"return 2*(num(0)+num(1));",("3|4","14"),("5|7","24"))
        let area=recipe("Dikdörtgen Alanı",["En","Boy"],"return num(0)*num(1);",("3|4","12"),("5|7","35"))
        for item in [count,frame,area] {
            let passed=try await ToolQuality.verify(item)
            precondition(passed==9)
            var broken=item
            broken.code="return 0;"
            guard let fixed=ToolQuality.repair(broken) else {fatalError("Formül onarılamadı.")}
            let checks=try await ToolQuality.verify(fixed)
            precondition(checks==9 && fixed.allTests==broken.allTests && ToolQuality.repair(fixed)==nil)
        }
        let incorrect=recipe("Dikdörtgen Alanı",["En","Boy"],"return 0;",("3|4","11"),("5|7","35"))
        precondition(ToolQuality.repair(incorrect)==nil)
        let hardcoded=recipe("Kutu Adedi",["Kutu","Adet"],"return num(0)===3 ? 21 : 32;",("3|7","21"),("8|4","32"))
        try await hardcoded.verify()
        try await reject(hardcoded,reason:"Bağımsız hesap")
        let bad=recipe("Çifte Ölçek",["Değer"],"return num(0)*2;",("2","4"),("3","7"))
        try await reject(bad,reason:"2. testte")
        precondition(ToolQuality.repair(bad)==nil)
        let columns=recipe("Metin Ekle",["Metin"],"return args[0]+'!';",("selam","selam!"),("iz","iz!"))
        let limited=recipe("Sınırlı",["Değer"],"if(num(0)<3) throw Error('PRIVATE'); return num(0)+1;",("3","4"),("4","5"))
        for item in [columns,limited] {
            let passed=try await ToolQuality.verify(item)
            precondition(passed==9)
        }
        let invalid=recipe("Yeni Sayı",["Değer"],"return num(0)===0 ? 'NaN' : num(0)+1;",("3","4"),("4","5"))
        try await reject(invalid,reason:"Sayısal sınama")
        let cancelled=Task {
            try await ToolQuality.verify(frame)
        }
        cancelled.cancel()
        do {_=try await cancelled.value;fatalError("Durdurma göz ardı edildi.")}
        catch is CancellationError {}
        print("OK • 18 potion checks, exact decimal repair, independent references, limited domains, text, cancellation")
    }
}
