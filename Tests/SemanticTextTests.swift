import Foundation

@main struct SemanticTextTests {
    static func main() {
        typealias Search = SemanticText
        precondition(Search.key("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        precondition(Search.key("Yörünge") != Search.key("yörünge"))
        precondition(Search.chunks("  \n\t\r\n").isEmpty)
        precondition(Search.chunks("  İlk\t  satır \r\n ikinci \n\n\n  Son.  ") == ["İlk satır\nikinci\n\nSon."])
        let long = String(repeating:"x",count:599) + "a" + String(repeating:"b",count:530) + "c"
        let windows = Search.chunks(long)
        precondition(windows.map(\.count) == [600,600,71])
        precondition(windows[0].suffix(70) == windows[1].prefix(70))
        precondition(windows[0] + windows.dropFirst().map { String($0.dropFirst(70)) }.joined() == long)
        let paragraph = String(repeating:"Metin ",count:80) + "son."
        precondition(Search.chunks(paragraph + "\n\n" + long).first == paragraph)

        // Graphemes larger than an entire chunk must not stall the sliding window.
        let fitting = "a" + String(repeating:"\u{0301}",count:1699)
        let excessive = "b" + String(repeating:"\u{0301}",count:5000)
        let unusual = long + fitting + excessive + String(repeating:"👩🏽‍💻",count:2000) + "son"
        let pieces = Search.chunks(unusual)
        precondition(pieces.allSatisfy { !$0.isEmpty && $0.count <= 600 && $0.utf8.count <= 3400 })
        precondition(pieces.contains { $0.contains(fitting) } && pieces.last!.hasSuffix("son"))
        precondition(pieces.count < 30)

        let q: [Float] = [1,0], v: [Float] = [0.6,0.8]
        let entries: [(text:String,vector:[Float])] = [
            ("Işık",v), ("ışık ve izleme",v), ("ışık, izleme planı",v), ("başka",[0.8,0.6]),
            ("ışıksız",v), ("ışık izleme",v), ("",q), ("hatalı",[1]), ("hata",[.nan,0]),
            ("sıfır",[0,0]), ("geçersiz",[.infinity,0]), ("ters",[-1,0])
        ]
        let ranking = Search.rank(query:"IŞIK İZLEME",vector:q,entries:entries)
        precondition(ranking.map(\.index) == [3,2,5,1,0,4,11])
        precondition(abs(ranking[1].score - 0.70) < 0.00001)
        precondition(abs(ranking[3].score - 0.64) < 0.00001)
        precondition(abs(ranking[4].score - 0.62) < 0.00001)
        precondition(ranking[5].score == 0.6 && ranking[6].score == -1)
        precondition(Search.rank(query:"\t\n",vector:q,entries:entries).isEmpty)
        precondition(Search.rank(query:"örnek",vector:[0,0],entries:entries).isEmpty)
        precondition(Search.rank(query:"örnek",vector:[.nan,1],entries:entries).isEmpty)
        let common = Search.rank(query:"nasıl",vector:q,entries:[("nasıl",v),("örnek",v)])
        precondition(common[0].score == common[1].score)
        print("OK search windows, byte limits, fingerprints, Turkish phrase and token bonuses, vector validation and stable ranking")
    }
}
