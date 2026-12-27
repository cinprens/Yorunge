import Foundation

@main struct LocalCalculationTests {
    static func main() {
        let examples = [
            ("2+2", "2+2", "4"),
            ("7 × 8 =", "7*8", "56"),
            ("hesapla 12 x 9", "12*9", "108"),
            ("0 x 9", "0*9", "0"),
            ("2000/2", "2000/2", "1000"),
            ("2000-5", "2000-5", "1995"),
            ("7+8 kaçtır?", "7+8", "15"),
            ("HESAPLA: 1.000.000 + 2", "1000000+2", "1000002"),
            ("100 artı 20", "100+20", "120"),
            ("100 eksi 30 çarpı 2 kaç eder?", "100-30*2", "40"),
            ("(1,25 + 2,75) ÷ -2", "(1.25+2.75)/-2", "-2"),
            ("-5 × (-4 + 1) =", "-5*(-4+1)", "15"),
            ("10/2*3", "10/2*3", "15"),
            ("1.250,50 - 25,75", "1250.50-25.75", "1224,75"),
            ("0.1+0.2", "0.1+0.2", "0,3"),
            ("0,5 bölü 2", "0.5/2", "0,25"),
            ("1/3", "1/3", "0,3333333333333333"),
            ("1 / 3 * 3", "1/3*3", "1"),
            ("1250’nin %18’i kaç?", "1250*18%", "225"),
            ("2500 TL’nin yüzde 20’si ne kadar", "2500*20%", "500"),
            ("1.250 TL’nin %18’i kaç TL?", "1250*18%", "225"),
            ("0.125 TL'nin %50'si", "0.125*50%", "0,0625"),
            ("100'ün yüzde 5'ini hesapla", "100*5%", "5"),
            ("200 + 10%", "200+10%", "220"),
            ("200 − %10", "200-10%", "180"),
            ("18%", "18%", "0,18"),
            ("100 * %2,5", "100*2.5%", "2,5")
        ]
        for (input, expression, expected) in examples {
            guard let calc = LocalCalculation.parse(input) else { fatalError("Missed \(input)") }
            precondition(calc.expression == expression, "\(input) → \(calc.expression)")
            precondition(calc.result == expected && calc.error == nil, "\(input) → \(String(describing: calc))")
            precondition(LocalCalculation.evaluate(expression)?.result == expected)
            precondition(LocalCalculation.evaluate(calc.rawResult!)?.result == expected)
        }
        for input in ["1/0", "12 ÷ (2-2)", "0 bölü 0", "1" + String(repeating: "0", count: 40) + "+5",
                      "0." + String(repeating: "0", count: 128) + "1+1", String(repeating: "9", count: 38) + "+1"] {
            guard let calc = LocalCalculation.parse(input) else { fatalError("Missed error on \(input)") }
            precondition(calc.error != nil && calc.result == nil && calc.rawResult == nil)
        }
        for input in [
            "", " ", "42", "+42", "-1,25", "(5)", "hesapla 5", "5 kaç?", "abc", "2 3 + 1",
            "2026-12-26", "26/12/2026", "11.05.2025", "22/03/24", "2024-2025", "0555-123-45-67",
            "+90 555 123 45 67", "+90-555-123-45-67", "+90-5551234567", "555-1234", "(555) 123-4567",
            "2025/02/03", "12/25/2026", "0x10", "0x1234", "2026-05",
            "bir hesap makinesi yap", "Bana 2+2 işlemini açıkla.", "src/a.swift:42", "let n = 2+2",
            "12*2 sonucunu README.md'ye yaz", "1/0 nedir? sonra projeyi oku", "1/0;pwd", "12 + 3\nls",
            "5 +", "2..5 + 1", "1,2,3+2", "1//2", "2**3", "2+3=5", "2(3+4)", "7 % 2", "3%%",
            String(repeating: "(", count: 33) + "1+2" + String(repeating: ")", count: 33),
            String(repeating: "1+", count: 300) + "2"
        ] {
            precondition(LocalCalculation.parse(input) == nil, "Intercepted \(input)")
        }
        precondition(LocalCalculation.evaluate("-1,25")?.rawResult == "-1.25")
        precondition(LocalCalculation.evaluate("2024-2025")?.result == "-1")
        precondition(LocalCalculation.evaluate("2+2 yaz") == nil)
        print("OK local calculator, Turkish requests, percentages, precedence, readback and chat exclusions")
    }
}
