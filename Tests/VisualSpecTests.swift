import Foundation

@main struct VisualSpecTests {
    static func main() {
        let valid = #"{"type":"line","title":"İşler","unit":"adet","labels":["Pzt","Sal"],"series":[{"name":"A","values":[0,-7.5]},{"name":"B","values":[12,18]}]}"#
        let line = VisualSpec.parse(valid)!
        precondition(line.series.count==2 && line.dataRows[2]==["Sal","-7,5","18"] && !line.canDonut)
        for (before,after) in [("0,-7.5","1"),("0,-7.5","1,1e16"),("0,-7.5","0,1e-9"),("0,-7.5","null,true"),("Sal","Pzt"),("line","donut"),("line","video"),("line","flow"),("adet","a\\nb"),("adet",String(repeating:"a",count:200))] {
            precondition(VisualSpec.parse(valid.replacingOccurrences(of:before,with:after))==nil, "Invalid input accepted \(before) -> \(after)")
        }
        let pie = #"{"type":"donut","title":"Süre","labels":["A","B"],"series":[{"name":"Süre","values":[2,4]}]}"#
        precondition(VisualSpec.parse(pie)?.canDonut==true)
        precondition(VisualSpec.parse(pie.replacingOccurrences(of:"2,4",with:"0,0"))==nil)
        let flow = #"{"type":"flow","title":"Akış","nodes":["Plan","Test","Bitir"],"edges":[[0,1],[1,2],[1,0]],"edgeLabels":["","Evet","Hayır"]}"#
        precondition(VisualSpec.parse(flow)?.dataRows.last==["Test","Plan","Hayır"])
        for after in ["1,-1","1,3","1,1","1","1,2","true,false"] {
            precondition(VisualSpec.parse(flow.replacingOccurrences(of:"1,0",with:after))==nil)
        }
        let timeline = #"{"type":"timeline","title":"Aşamalar","events":[{"date":"2026","label":"Yayın"}]}"#
        precondition(VisualSpec.parse(timeline)?.events.count==1)
        let table = #"{"type":"table","title":"Test","columns":["Kişi","İş"],"rows":[["=demo()",37]]}"#
        precondition(VisualSpec.parse(table)?.tableText=="Kişi\tİş\n'=demo()\t37")
        precondition(VisualSpec.parse(table+String(repeating:" ",count:25000))==nil)
        precondition(VisualSpec.parse(table.replacingOccurrences(of:",37",with:""))==nil)
        let plain=["Nasılsın?", "Semantik arama nedir?", "Ekran kartı ve grafik kartı", "Mermaid şeması yaz", "Python ile grafik çiz", "Bugün ne yapıyoruz?"]
        for prompt in plain {precondition(VisualRequest.automatic.instruction(for:prompt)==nil,prompt)}
        for (prompt,kind) in [("Akış şeması","flow"), ("Çizgi grafiğiyle göster","line"),("ZAMAN ÇİZELGESİ","timeline"),("Sütun grafiği","bar"),("Halka grafik","donut"),("Tablo halinde listele","table")] {
            precondition(VisualRequest.automatic.instruction(for:prompt)?.contains("\"type\":\""+kind+"\"")==true,prompt)
        }
        precondition(VisualRequest.kind(.bar).instruction(for:"A 4 B 3") != nil)
        precondition(VisualRequest.automatic.instruction(for:"görselleştir") != nil)
        print("OK valid charts, flows, timelines, numeric limits, table export, Turkish intent")
    }
}
