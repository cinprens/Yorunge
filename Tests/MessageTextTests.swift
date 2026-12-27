import SwiftUI

@main struct MessageTextTests {
    static func main() {
        let sample = """
        ## Başlangıç
        İlk satır
        ikinci satır.

        - **Önce**
          + İçerik
        12) Sonra
        * [x] Bitti
        - [ ] Bekliyor
        ---
        > Kısa bir
        > alıntı.
        """
        precondition(ReplyBlock.parse(sample) == [
            .heading(2,"Başlangıç"), .paragraph("İlk satır\nikinci satır."),
            .item(0,"•","**Önce**"), .item(2,"•","İçerik"), .item(0,"12)","Sonra"),
            .item(0,"[x]","Bitti"), .item(0,"[ ]","Bekliyor"), .divider, .quote("Kısa bir\nalıntı.")
        ])
        let source = "  print(\"Merhaba 👋\")\n\n\t**metin**  "
        precondition(ReplyBlock.parse("```swift\n" + source) == [.code("swift",source)])
        precondition(ReplyBlock.parse("```swift\n" + source + "\n```\nBitti") == [.code("swift",source), .paragraph("Bitti")])
        precondition(ReplyBlock.parse("~~~~c++\r\n~~~\r\n~~~~") == [.code("c++","~~~")])
        precondition(ReplyBlock.parse("```") == [.code("","")])
        precondition(ReplyBlock.parse("#etiket\n-42\n2.718") == [.paragraph("#etiket\n-42\n2.718")])
        precondition(ReplyBlock.parse("Dil | Süre\n:---|---:\nSwift | 2 sn\nDevam") ==
                     [.table([["Dil","Süre"],["Swift","2 sn"]]), .paragraph("Devam")])
        let rich = ReplyBlock.inline("**Adım** `evren` [metin](custom://run) ![resim](file:///private/data) https://example.invalid")
        precondition(String(rich.characters) == "Adım evren metin resim https://example.invalid")
        precondition(rich.runs.allSatisfy { $0.link == nil && $0.imageURL == nil })
        precondition(rich.runs.contains { $0.inlinePresentationIntent?.contains(.code) == true && $0.foregroundColor == Color.sea })
        precondition(rich.runs.contains { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true })
        let many = ReplyBlock.parse(String(repeating:"- deneme\n", count:1000) + "Son satır")
        guard case let .paragraph(tail) = many.last, tail.hasSuffix("Son satır"), many.count < 190 else {
            fatalError("Beklenmeyen uzun yanıt düzeni")
        }
        let data = #"{"type":"flow","title":"Süreç","nodes":["A","B"],"edges":[[0,1]]}"#
        let fence = "```yorunge\n" + data
        precondition(ReplyBlock.parse(fence,streaming:true) == [.preparing])
        precondition(ReplyBlock.parse(fence) == [.invalid(data)])
        let expected = ReplyBlock.graphic(VisualSpec.parse(data)!,nil)
        precondition(ReplyBlock.parse(fence+"\n```") == [expected])
        precondition(ReplyBlock.parse(data,requested:true) == [expected])
        precondition(ReplyBlock.parse("```json\n"+data+"\n```") == [.code("json",data)])
        precondition(ReplyBlock.parse("```json\n"+data+"\n```",requested:true) == [expected])
        let unsafe="flowchart LR\nA --> B\nclick A href https://example.com"
        precondition(ReplyBlock.parse("```mermaid\n"+unsafe+"\n```") == [.code("mermaid",unsafe)])
        let diagram="flowchart LR\nA --> B"
        precondition(ReplyBlock.parse("```mermaid\n"+diagram+"\n```") == [.graphic(VisualConversions.mermaid(diagram)!,diagram)])
        let numeric="Ay | İş\n--- | ---\nOcak | 14\nŞubat | 27"
        guard case .graphic(let spec,_)=ReplyBlock.parse(numeric,requested:true)[0] else {fatalError("Numeric table was not visualized")}
        precondition(spec.series.first?.values==[14,27])
        print("Mesaj biçimlendirme testleri geçti.")
    }
}
