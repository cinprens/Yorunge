import SwiftUI

/// The keypad and keyboard edit the same ASCII expression. Only the local
/// arithmetic parser evaluates it, including when continuing a chat result.
private struct CalculatorEntry {
    var expression:String
    var answer:LocalCalculation?
    var issue:String?

    init(_ calculation:LocalCalculation? = nil) {
        expression=calculation?.expression ?? ""
        answer=calculation?.rawResult == nil ? nil:calculation
        issue=calculation?.error
    }

    var formula:String {
        expression.replacingOccurrences(of:".",with:",")
            .replacingOccurrences(of:"*",with:"×").replacingOccurrences(of:"/",with:"÷")
            .replacingOccurrences(of:"-",with:"−")
    }

    mutating func press(_ key:String) {
        issue=nil
        if key=="AC" { self=CalculatorEntry();return }
        if key=="⌫" {
            answer=nil
            _=expression.popLast()
            return
        }
        if key=="=" {
            guard !expression.isEmpty,answer==nil else {return}
            guard let calc=LocalCalculation.evaluate(expression) else {issue="İşlemi tamamla.";return}
            if let error=calc.error {issue=error}
            else {answer=calc}
            return
        }

        guard key.count==1,let c=key.first else {return}
        var text=expression
        if let value=answer?.rawResult {
            text=c.isNumber || c=="." || c=="(" ? "":value
        }
        let last=text.last ?? " "
        let postfix=last=="%" && !Self.prefixPercent(text[...])
        let operand=last.isNumber || last=="." || postfix || last==")"
        switch c {
        case "0"..."9",".":
            if last==")" || postfix {text.append("*")}
            let number=text.reversed().prefix { $0.isNumber || $0=="." }
            if c=="." {
                guard !number.contains(".") else {return}
                if number.isEmpty {text.append("0")}
            } else if number.count==1 && number.first=="0" {text.removeLast()}
            text.append(c)
        case "(":
            guard text.filter({$0=="("}).count-text.filter({$0==")"}).count<32 else {
                issue="En fazla 32 iç içe parantez kullanabilirsin."
                return
            }
            if operand {text.append("*")}
            text.append(c)
        case ")":
            guard operand,text.filter({$0=="("}).count>text.filter({$0==")"}).count else {return}
            text.append(c)
        case "%":
            guard last != "%" else {return}
            text.append(c)
        case "+","-","*","/":
            if last=="%" && !postfix {return}
            if !operand && !(c=="-" && (last=="*" || last=="/")) {
                while let previous=text.last,"+-*/".contains(previous) {text.removeLast()}
                if (text.isEmpty || text.last=="(") && c != "-" {return}
            }
            text.append(c)
        case "±":
            Self.toggleSign(&text)
        default:return
        }
        guard text.utf8.count<=512 else {issue="İşlem çok uzun.";return}
        expression=text
        answer=nil
    }

    // Both 200+%10 and 200+10% use the parser's percentage semantics.
    private static func prefixPercent(_ text:Substring)->Bool {
        guard text.last=="%" else {return false}
        return text.dropLast().last.map { "+-*/(".contains($0) } ?? true
    }

    // Toggle just the final operand, including a parenthesized expression.
    private static func toggleSign(_ text:inout String) {
        var prefix=text[...]
        if prefix.last=="%" {prefix=prefix.dropLast()}
        if prefix.last==")" {
            var depth=0
            repeat {
                if prefix.last==")" {depth+=1}
                if prefix.last=="(" {depth-=1}
                prefix=prefix.dropLast()
            } while depth>0 && !prefix.isEmpty
        } else {
            while let c=prefix.last,c.isNumber || c=="." {prefix=prefix.dropLast()}
        }
        if prefixPercent(prefix) {prefix=prefix.dropLast()}
        if prefix.last=="-" {
            let before=prefix.dropLast()
            let binary=before.last.map { $0.isNumber || ".%)".contains($0) } ?? false
            text.replaceSubrange(before.endIndex..<prefix.endIndex,with:binary ? "+":"")
        } else if prefix.last=="+" {
            text.replaceSubrange(prefix.dropLast().endIndex..<prefix.endIndex,with:"-")
        } else {
            text.insert("-",at:prefix.endIndex)
        }
    }
}

struct ToolCalculator:View {
    @State private var entry:CalculatorEntry
    @State private var copied=false
    @FocusState private var focused:Bool

    init(calculation:LocalCalculation?) {
        _entry=State(initialValue:CalculatorEntry(calculation))
    }

    private func press(_ key:String) {
        focused=true
        copied=false
        entry.press(key)
    }

    private func keyboard(_ event:KeyPress)->KeyPress.Result {
        guard event.modifiers.intersection([.command,.control,.option]).isEmpty else {return .ignored}
        let text=event.characters.lowercased()
        if event.key == .return || text=="\u{3}" {press("=")}
        else if event.key == .delete || event.key == .deleteForward {press("⌫")}
        else if text=="c" || text=="\u{c}" {press("AC")}
        else if text=="x" || text=="×" {press("*")}
        else if text=="÷" {press("/")}
        else if text=="," {press(".")}
        else if text.count==1,"0123456789.+-*/%=()".contains(text) {press(text)}
        else {return .ignored}
        return .handled
    }

    private var display:some View {
        let calculation=entry.answer ?? LocalCalculation.evaluate(entry.expression)
        let issue=entry.issue ?? calculation?.error
        let value=entry.answer?.result ?? (entry.expression.isEmpty ? "0":entry.formula)
        return VStack(alignment:.trailing,spacing:4) {
            HStack(spacing:10) {
                Button {
                    if let result=calculation?.result {clip(result);copied=true}
                    focused=true
                } label:{
                    Image(systemName:copied ? "checkmark":"doc.on.doc")
                        .font(.system(size:13,weight:.medium)).frame(width:28,height:26)
                        .foregroundStyle(copied ? Color.sea:Color.faint)
                }.buttonStyle(Action()).disabled(calculation?.result==nil)
                    .help("Sonucu kopyala").accessibilityLabel(copied ? "Sonuç kopyalandı":"Sonucu kopyala")
                Spacer(minLength:0)
                Group {
                    if let issue {
                        Text(issue).foregroundStyle(Color.peach).lineLimit(2)
                    } else if entry.answer != nil {
                        Text(verbatim:entry.formula+" =").foregroundStyle(Color.faint)
                    } else if let preview=calculation?.result,preview != value {
                        Text(verbatim:"= "+preview).foregroundStyle(Color.sea)
                    } else {
                        Text("İŞLEM").smallTitle()
                    }
                }.font(.system(size:14,weight:.medium,design:.rounded)).monospacedDigit()
                    .multilineTextAlignment(.trailing).lineLimit(1).truncationMode(.head).minimumScaleFactor(0.8)
            }
            Text(verbatim:value).font(.system(size:40,weight:.medium,design:.rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.35).truncationMode(.head)
                .foregroundStyle(entry.answer == nil ? Color.bright:Color.sea)
                .frame(maxWidth:.infinity,alignment:.trailing).help(value)
        }.padding(.horizontal,16).padding(.vertical,10)
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomTrailing)
            .surface(Color.ink,15,edge:issue == nil ? .rule:Color.peach.opacity(0.45))
    }

    var body:some View {
        GeometryReader { area in
            let gap:CGFloat=8
            let w=max(1,(area.size.width-3*gap)/4)
            let h=max(29,min(76,(area.size.height-5*gap-112)/6))
            VStack(spacing:12) {
                display
                VStack(spacing:gap) {
                    ForEach([["AC","(",")","⌫"],["±","%","/","*"],["7","8","9","-"],["4","5","6","+"]],id:\.self) {row in
                        HStack(spacing:gap) {
                            ForEach(row,id:\.self) {key in pad(key,w,h)}
                        }
                    }
                    HStack(spacing:gap) {
                        VStack(spacing:gap) {
                            HStack(spacing:gap) {
                                ForEach(["1","2","3"],id:\.self) {key in pad(key,w,h)}
                            }
                            HStack(spacing:gap) {pad("0",2*w+gap,h);pad(".",w,h)}
                        }
                        pad("=",w,2*h+gap)
                    }
                }
            }
        }.padding(16).background(Color.rail)
            .focusable().focusEffectDisabled().focused($focused)
            .onKeyPress(phases:[.down,.repeat],action:keyboard)
            .onAppear {focused=true}
    }

    private func pad(_ key:String,_ width:CGFloat,_ height:CGFloat)->some View {
        CalculatorKey(key:key,width:width,height:height) {press(key)}
    }
}

private struct CalculatorKey:View {
    let key:String
    let width:CGFloat
    let height:CGFloat
    let action:()->Void
    @State private var hover=false

    private var tint:Color {
        switch key {
        case "AC","⌫":return .peach
        case "+","-","*","/","=":return .sea
        case "(",")","%","±":return .lilac
        default:return .bright
        }
    }

    var body:some View {
        let title=["AC":"Tümünü temizle (C)","⌫":"Geri sil","(":"Parantez aç",")":"Parantez kapat",
                   "±":"İşareti değiştir","%":"Yüzde","/":"Böl","*":"Çarp","-":"Çıkar","+":"Topla",
                   ".":"Ondalık virgül","=":"Hesapla (Return)"][key] ?? key
        let label=["/":"÷","*":"×","-":"−",".":","][key] ?? key
        return Button(action:action) {
            Group {
                if key=="⌫" {Image(systemName:"delete.left").font(.system(size:18,weight:.medium))}
                else {Text(verbatim:label).font(.system(size:key=="AC" ? 16:22,weight:.medium,design:.rounded))}
            }.foregroundStyle(key=="=" ? Color.ink:tint)
                .frame(width:width,height:height)
                .surface(key=="=" ? tint.opacity(hover ? 1:0.9):tint.opacity(hover ? 0.16:0.065),
                         12,edge:tint.opacity(hover ? 0.28:0.065))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover {hover=$0}
            .accessibilityLabel(title).help(title)
    }
}
