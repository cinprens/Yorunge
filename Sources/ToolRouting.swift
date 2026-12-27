import Foundation

/// Ephemeral UI intents. These are intentionally separate from Post, tool
/// approvals, history, and every worker request.
struct ToolRequest:Identifiable {
    enum Destination {
        case catalog(String)
        case run(LocalTool, String, LocalCalculation?)
        case edit(LocalTool?, URL?, String)
    }
    let id=UUID()
    let destination:Destination
    init(_ destination:Destination) {self.destination=destination}

    var hint:String {
        switch destination {
        case .catalog(let warning): return warning.isEmpty ? "Araçlar":warning
        case .edit: return "Araç ekle"
        case .run(let tool,_,let calculation):
            return tool.name + (calculation?.result.map {"  ·  "+$0} ?? "")
        }
    }

    static func match(_ prompt:String,tools:LocalTools)->ToolRequest? {
        let text=prompt.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty else {return nil}
        if text.utf8.count>8192 {
            return text.hasPrefix("/") ? ToolRequest(.catalog("Araç girdisi 8 KiB sınırını aşıyor.")):nil
        }
        let key=ChatProject.nameKey(text)
        if ["araclar","araclarim","araclari ac","/araclar","/arac","/tools"].contains(key) {
            return ToolRequest(.catalog(""))
        }
        if let calc=LocalCalculation.parse(text) {
            return ToolRequest(.run(tools.calculator,calc.expression,calc))
        }
        let exact=tools.resolve(text)
        switch exact == .none ? ToolPhrases.explicit(prompt,items:tools.items) : exact {
        case .open(let tool,let input):
            let calc=tool.calculator ? (LocalCalculation.parse(input) ?? LocalCalculation.evaluate(input)):nil
            return ToolRequest(.run(tool,calc?.expression ?? input,calc))
        case .unknown:
            return ToolRequest(.catalog("Bu kısayolu bulamadım. Bir araç seç veya yeni araç ekle."))
        case .none: return nil
        }
    }
}

extension Studio {
    var pendingTool:ToolRequest? {
        guard !active,!importingImages else {return nil}
        return ToolRequest.match(thread.draft,tools:localTools)
    }

    func offerTool(root:URL,path:String) {
        let existing=localTools.items.first{$0.root==root && $0.path==path}
        let calculator=localTools.calculator
        let knownCalculator=calculator.root==nil && calculatorProject==root && Self.calculatorFiles.contains(path)
        toolRequest=ToolRequest(.edit(existing ?? (knownCalculator ? calculator:nil),root,path))
    }

    // Only the saved calculator project has a default association. Never
    // execute code discovered in another project's files or in chat history.
    var calculatorProject:URL? {
        let matches=projects.filter{["hesap makinesi","hesap makinasi"].contains(ChatProject.nameKey($0.name))}
        return matches.count==1 ? matches[0].root:nil
    }
    nonisolated static var calculatorFiles:[String] {["hesap_makinesi_pro.html","hesap_makinesi.html"]}
}

struct ToolPage {
    let root:URL
    let path:String
    let data:Data

    static func load(_ item:LocalTool,calculatorProject:URL?) throws -> ToolPage? {
        if let root=item.root {
            return try ToolPage(root:root,path:item.path,data:LocalTools.read(item))
        }
        guard item.calculator,let project=calculatorProject else {return nil}
        for path in Studio.calculatorFiles {
            var candidate=item
            candidate.root=project
            candidate.path=path
            if let data=try? LocalTools.read(candidate) {
                return ToolPage(root:project,path:path,data:data)
            }
        }
        throw Problem("Projedeki hesap makinesi açılamadı. Yerleşik makine hazır.")
    }
}

/// IDs are request-scoped. Never trust a model-supplied filename, alias,
/// application URL or a previously displayed tool list.
struct ToolCatalog {
    let entries:[LocalTool]
    var wire:[[String:String]] {
        entries.enumerated().map {index,tool in
            ["id":"t\(index+1)","name":tool.name,"description":tool.purpose]
        }
    }

    func selection(_ event:[String:Any],current:LocalTools)->ToolRequest? {
        guard Set(event.keys)==["type","toolID","input"],event["type"] as? String=="local_tool",
              let id=event["toolID"] as? String,
              let i=entries.indices.first(where:{"t\($0+1)"==id}),
              current.items.contains(entries[i]),let input=event["input"] as? String,
              input.utf8.count<=1024,input.unicodeScalars.allSatisfy({
                  !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0) &&
                  !$0.properties.isDefaultIgnorableCodePoint
              }) else {return nil}
        let tool=entries[i]
        let calc=tool.calculator ? (LocalCalculation.parse(input) ?? LocalCalculation.evaluate(input)):nil
        return ToolRequest(.run(tool,calc?.expression ?? input,calc))
    }
}

extension ToolRequest {
    var announcement:String {
        guard case .run(let tool,let input,let calc)=destination else {return ""}
        if let calc {
            let expression=calc.expression.replacingOccurrences(of:"*",with:"×")
                .replacingOccurrences(of:"/",with:"÷").replacingOccurrences(of:".",with:",")
            if let result=calc.result {return "\(tool.name) · \(expression) = \(result)"}
            if let error=calc.error {return "\(tool.name) · \(error)"}
        }
        if tool.calculator && !input.isEmpty {return "İşlem doğrulanamadı. Hesap makinesinde kontrol edebilirsin."}
        return "\(tool.name) aracını çağırdım."
    }
}
