import Foundation

@main struct ToolIdentityTests {
    static func main() throws {
        func recipe(_ name:String,_ fields:String,_ code:String,_ answers:[String]=["21","32"])->FactoryRecipe {
            FactoryRecipe(id:UUID(),name:name,summary:"Sentetik örnek.",labels:fields.components(separatedBy:"|"),
                code:code,tests:[.init(input:"3|7",expected:answers[0]),.init(input:"8|4",expected:answers[1])])
        }
        var tools=LocalTools()
        let pots=try tools.addFactory(recipe("Taşıma Kapasitesi İksir Sayısı","Taşıma kapasitesi|İksir ağırlığı",
                                          "return Math.floor(num(0)/num(1));",["0","2"]))
        let boxes=try tools.addFactory(recipe("Kutu Adedi","Kutu|Adet","return num(0)*num(1);"))
        let area=try tools.addFactory(recipe("Kutu Alanı","En|Boy","return num(0)*num(1);"))
        let frame=try tools.addFactory(recipe("Kutu Çevresi","En|Boy","return 2*(num(0)+num(1));",["20","24"]))
        let volume=try tools.addFactory(FactoryRecipe(id:UUID(),name:"Kutu Hacmi",summary:"Kutu hacmini bulur.",
            labels:["En","Boy","Yükseklik"],code:"return num(0)*num(1)*num(2);",
            tests:[.init(input:"3|4|5",expected:"60"),.init(input:"6|7|8",expected:"336")]))
        let hidden=LocalTool(id:UUID(),name:"Yolculuk Yakıt Gideri",aliases:["Yakıt maliyeti"],root:nil,
                            path:"gun-yakit.html",category:"Günlük",numberCount:3)
        let kdv=LocalTool(id:UUID(),name:"KDV Hesabı",aliases:["KDV"],root:nil,
                          path:"gun-kdv.html",category:"Günlük",numberCount:2)
        let all=tools.items+[hidden,kdv]
        func match(_ text:String,_ target:LocalTool?,line:UInt = #line) {
            precondition(ToolIdentity.matches(text,items:all)==target,text,line:line)
        }
        func duplicate(_ proposal:FactoryRecipe,_ target:LocalTool?,line:UInt = #line) {
            precondition(ToolIdentity.equivalent(proposal,items:all)==target,proposal.name,line:line)
        }
        match("Çantaya kaç pot sığar?",pots)
        match("taşıma · kapasitesi · iksir · sayısı · hesapla",pots)
        match("kaç · iksir · taşıyabilirim",pots)
        let capacityHints=[
            "oyunda boş taşıma kapasitesi ve bir iksirin ağırlığı değiştikçe kaç tam iksir sığacağını hesaplıyorum. Aşağı yuvarlama formülünü sayısal örnek kullanmadan tek cümlede açıkla.",
            "1037 boş yerim var, tanesi 12 ağırlık olan iksirden kaç tane sığar?",
            "oyunda kalan taşıma kapasitesini bir iksirin ağırlığına bölüp aşağı yuvarlayarak kaç tam iksir sığacağını nasıl hesaplarım?",
            "boş · yerim · tanesi · ağırlık · iksirden · kaç · tane · sığar"
        ]
        for hint in capacityHints {
            match(hint,pots)
            precondition(ToolIdentity.hintKey(hint)==ToolIdentity.hintKey("Çantaya kaç pot sığar?"))
        }
        match("7 kolide 12 parça toplam kaç eder?",boxes)
        match("Kutunun hacmini hesapla",volume)
        match("Koli çevresi",frame)
        match("Kutu alanını hesapla",area)
        match("KDV hesaplayıcı",kdv)
        match("benzin masrafını hesapla",hidden)
        match("Benzin masrafı hesabı",hidden)
        for text in ["kaç iksir kaldı","iksir süresi","pot maliyeti","iksir ağırlığı","kutu",
                     "Çantaya farklı ağırlıklarda kaç iksir sığar?", "kaç pot sığar ve toplam fiyatı kaç olur?",
                     "iki farklı pot ağırlığı ile kaç adet iksir taşıyabilirim?",
                     "kutu hacmi ve çevresi","kutu adedi maliyeti","kutu başına parça adedi","kutunun fiyatı","KDV değişim oranı"] {
            match(text,nil)
        }
        duplicate(recipe("Çantaya Kaç Pot Sığar","Boş kapasite|Birim ağırlık",
                         "const x=num(0)/num(1); return Math.floor(x);",["0","2"]),pots)
        duplicate(recipe("Koli İçeriği","Koli|Sayı","return   num ( 0 ) *\n num ( 1 ) "),boxes)
        duplicate(recipe("Koli İçeriği","Koli miktarı|Ürün adedi","return num(1) * num(0);"),boxes)
        duplicate(recipe("Paket Çarpımı","Kutu|Adet","return num(0) * num(1);"),boxes)
        duplicate(recipe("Koli Başına Ürün","Kutu|Adet","return Math.floor(num(0)/num(1));",["0","2"]),nil)
        duplicate(recipe("Pot Maliyeti","Adet|Fiyat","return num(0)*num(1);"),nil)
        duplicate(recipe("İksir Süresi","Stok|Tüketim","return Math.floor(num(0)/num(1));",["0","2"]),nil)
        duplicate(recipe("Birim Fiyat","Toplam|Adet","return num(0)/num(1);",["0.42857142857142855","2"]),nil)
        duplicate(recipe("KDV hesaplama","Tutar|Oran","return num(0)*num(1)/100;",["0.21","0.32"]),kdv)
        let html=LocalTool(id:UUID(),name:"Metin Ölçer",aliases:["Kelime Sayacı"],root:nil,path:"sayac.html")
        precondition(ToolIdentity.matches("Sözcük Sayacı",items:[html])==html)
        precondition(ToolIdentity.matches("Sözcük Sıklığı",items:[html])==nil)
        let words=try tools.addFactory(recipe("Çift Boşluk","Sol|Sağ","return args.join('  ');",["3  7","8  4"]))
        let single=recipe("Tek Boşluk","Sol|Sağ","return args.join(' ');",["3 7","8 4"])
        precondition(ToolIdentity.equivalent(single,items:[words])==nil)
        let key=ToolIdentity.hintKey("çanta · kaç · pot · sığar")
        precondition(key.count==64 && key==ToolIdentity.hintKey("taşıma kapasitesi iksir sayısı"))
        precondition(key != ToolIdentity.hintKey("iksir süresi"))
        precondition(ToolIdentity.hintKey("Kutu Hacmi") != ToolIdentity.hintKey("Kutu Adedi"))
        precondition(ToolIdentity.hintKey("csv json dönüştür") != ToolIdentity.hintKey("json csv dönüştür"))
        print("OK • Tool identity, synthetic traces, packaged tools and distinct intents")
    }
}
