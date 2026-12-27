import Foundation

@main struct VisualConversionsTests {
    static func main() {
        typealias Convert = VisualConversions
        let one = Convert.table([["Ay", "Satış"],["Ocak","0"],["Şubat","-4"]])
        precondition(one?.labels == ["Ocak","Şubat"] && one?.unit == "")
        precondition(one?.series.count == 1 && one?.series[0].values == [0,-4])
        let mixed = Convert.table([["Ay","Gelir (TL)","Gider (TL)"],
                                   ["Nisan","1.234,50","250,20 TL"],["Mayıs","-15","1 000,5"]])
        precondition(mixed?.unit == "TL" && mixed?.series.map(\.name) == ["Gelir","Gider"])
        precondition(mixed?.series.map(\.values) == [[1234.50,-15.0],[250.20,1000.5]])
        let dollar = Convert.table([["Ay","Fiyat"],["A","$1,234.56"],["B","$1,234,567"]])
        precondition(dollar?.unit == "$" && dollar?.series.first?.values == [1234.56,1234567])
        let percent = Convert.table([["Model","Başarı"],["A","%80"],["B","92,5 %"]])
        precondition(percent?.unit == "%" && percent?.series.first?.values == [80,92.5])
        let small = Convert.table([["Süre","Hız (token/sn)"],["A","0.125"],["B","3.25"]])
        precondition(small?.unit == "token/sn" && small?.series.first?.values == [0.125,3.25])
        let maxRows = [["Küme","Bir","İki","Üç","Dört"]] + (0..<36).map {["Gün \($0)","1","2","3","4"]}
        precondition(Convert.table(maxRows)?.series.count == 4)
        precondition(Convert.table(maxRows + [["Fazla","5","6","7","8"]]) == nil)
        let invalidTables = [
            [["Ay","A"],["Ocak","1"]], [["Ay",""],["A","1"],["B","2"]],
            [["Ay","Hız"],["A","1","2"],["B","3"]], [["Ay","Hız"],["A","1"],["A","2"]],
            [["Ay","Hız"],["A","3 kg"],["B","6 g"]], [["Ay","Hız"],["A","3"],["B","6 kg"]],
            [["Ay","Süre (ms)"],["A","2 s"],["B","300 ms"]],
            [["Ay","Süre (ms) (s)"],["A","1"],["B","3"]],
            [["Ay","Süre (s)","Oran (%)"],["A","2","3"],["B","4","5"]],
            [["Ay","A","B"],["A","3,14","2.45"],["B","4","6"]],
            [["Ay","A","B","C","D","E"],["A","1","2","3","4","5"],["B","6","7","8","9","10"]]
        ]
        for rows in invalidTables {precondition(Convert.table(rows) == nil)}
        for bad in ["1,234","1.234","1,,2","1 2","2-3","-","12.","3,2.1","12.34.567",
                    "1.23,4","0,123,456","1 234,5.67","","?","NaN","1e10","2±3","12\n9","=SUM(12)","%23%",
                    "1000000000001","0.0000001"] {
            precondition(Convert.table([["Test","Değer"],["A",bad],["B","3"]]) == nil,"Bad number: \(bad)")
        }

        let flow = Convert.mermaid("""
        flowchart TD
          A[Başla] --> B{Uygun mu?}
          B -->|Evet| C["Son aşama"]
          B -- Hayır --> D(Bekle)
        """)
        precondition(flow?.nodes == ["Başla","Uygun mu?","Son aşama","Bekle"])
        precondition(flow?.edges == [[0,1],[1,2],[1,3]] && flow?.edgeLabels == ["","Evet","Hayır"])
        let chain = Convert.mermaid("graph LR; A->B --> C; C[Çıkış];")
        precondition(chain?.nodes == ["A","B","Çıkış"] && chain?.edges == [[0,1],[1,2]])
        let arrows = (0..<19).map { "A\($0/5) --> B\($0%5)" }
        precondition(Convert.mermaid("graph TB;" + arrows.prefix(18).joined(separator:";"))?.edges.count == 18)
        precondition(Convert.mermaid("graph TB;" + arrows.joined(separator:";")) == nil)
        for bad in ["graph","flowchart ZZ\nA --> B","sequenceDiagram\nA->B","graph TD\nA[Merhaba]",
                    "graph LR;A->B;click A href \"https://example.org\"",
                    "graph LR;A->B;style A fill:red","graph LR;A->B;classDef foo",
                    "graph TD;A[<script>]-->B","graph TD;A[https://example.org]-->B",
                    "graph TD;A[www.example.com]-->B","graph TD;A-->B;unsupported",
                    "graph TD;A-->B;B[Bir];B[İki]","graph TD;A[Aynı]-->B[Aynı]",
                    "graph LR;A-->|uzun kenar başlığı 123| B","graph TD;A-->B;A-->B",
                    "graph TD;A->A","graph TD;A-->B===C","graph LR; A --> B; %% comment",
                    "graph LR; A --> B; style","graph TD;A-->|tamam|B;B-->C[Eksik",
                    "graph LR;A->B->C->D->E->F->G->H->I->J->K->L->M"] {
            precondition(Convert.mermaid(bad) == nil,"Unsupported diagram: \(bad)")
        }
        print("OK exact Markdown table conversion, units, decimal conventions and inert Mermaid subset")
    }
}
