import Foundation
import Darwin

/// The persisted definition contains the synthetic checks, never the invocation
/// argument. Model text, file names and shell commands are not executable inputs.
struct FactoryRecipe: Codable, Equatable, Identifiable, Sendable {
    struct Check: Codable, Equatable, Sendable {
        let input:String
        let expected:String
    }
    let id:UUID
    let name:String
    let summary:String
    let labels:[String]
    var code:String
    let tests:[Check]
    // Kept out of the model catalog. An upgrade may add regression cases,
    // never replace the tests that an earlier version already passed.
    var regression:[Check]?
    var audit:Audit?
    var origins:[String]?
    struct Audit:Codable,Equatable,Sendable {
        static let current=1
        var version=Self.current
        var updated=Date()
        var passed:Int
        var repaired:Bool
        var issue:String?
    }
    var allTests:[Check] {tests+(regression ?? [])}
    var testLabel:String {
        guard let audit else {return "İlk iki örnek geçti"}
        if audit.issue != nil {return "Denetim gerekli"}
        return "\(audit.passed) test geçti"
    }

    private static func acceptable(_ text:String,limit:Int,lines:Bool=false)->Bool {
        !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && text.utf8.count<=limit &&
        text.unicodeScalars.allSatisfy { u in
            if lines && (u=="\n" || u=="\t") {return true}
            return !CharacterSet.controlCharacters.contains(u) && !CharacterSet.newlines.contains(u)
                && !u.properties.isDefaultIgnorableCodePoint
        }
    }

    static let malformed=Problem("Araç tanımı geçersiz. Kısa bir ad, alanlar ve farklı sonuç veren iki test gerekiyor.")
    func validate() throws {
        guard Self.acceptable(name,limit:64),name.first?.isLetter==true,
              name.unicodeScalars.allSatisfy({CharacterSet.alphanumerics.contains($0) || " +-&()".unicodeScalars.contains($0)}),
              Self.acceptable(summary,limit:220), (1...6).contains(labels.count),
              labels.joined(separator:"|").utf8.count<=180,
              labels.allSatisfy({Self.acceptable($0,limit:80) && !$0.contains("|") && $0.contains(where:\.isLetter)}),
              Set(labels.map{$0.lowercased()}).count==labels.count,
              Self.acceptable(code,limit:6144,lines:true),tests.count==2,
              tests[0].input.trimmingCharacters(in:.whitespacesAndNewlines) != tests[1].input.trimmingCharacters(in:.whitespacesAndNewlines),
              tests[0].expected.trimmingCharacters(in:.whitespacesAndNewlines) != tests[1].expected.trimmingCharacters(in:.whitespacesAndNewlines)
        else {throw Self.malformed}
        guard allTests.count<=24,(origins ?? []).count<=64 else {throw Self.malformed}
        for test in allTests {
            guard Self.acceptable(test.input,limit:512,lines:true),
                  Self.acceptable(test.expected,limit:512,lines:true) else {throw Self.malformed}
            _=try arguments(test.input)
        }
        // Prefer plain labels over markup, code fragments and resource paths in the model menu.
        let meta=([summary]+labels).joined(separator:" ")
        guard !["<",">","\u{60}","\\","://","/Users/","/Volumes/"].contains(where:meta.contains)
        else {throw Self.malformed}
    }

    var purpose:String {
        let suffix=" Girdi "+labels.joined(separator:"|")
        var prefix=summary
        while prefix.utf8.count+suffix.utf8.count>=240 {prefix.removeLast()}
        return prefix+suffix
    }

    func arguments(_ input:String) throws -> [String] {
        let parts=labels.count==1 ? [input]:input.components(separatedBy:"|")
        try validateArguments(parts)
        return parts
    }

    func validateArguments(_ args:[String]) throws {
        guard args.count==labels.count,args.allSatisfy({!$0.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}),
              args.joined(separator:"|").utf8.count<=8192 else {
            throw Problem("Tüm alanları doldur. Toplam girdi en fazla 8 KiB olabilir.")
        }
    }

    func run(_ args:[String]) async throws -> String {
        try validateArguments(args)
        let bytes=try JSONSerialization.data(withJSONObject:["code":code,"args":args])
        return try await FactoryProcess().run(bytes)
    }

    /// Compare the child's actual primitive return values in the parent. The
    /// isolated process sees neither expected results nor other invocations.
    func verify() async throws {
        try validate()
        for (i,check) in allTests.enumerated() {
            try Task.checkCancellation()
            let actual=try await run(arguments(check.input))
            guard actual.utf8.elementsEqual(check.expected.utf8) else {
                throw Problem("\(i+1). testte sonuç beklenen değerle eşleşmedi.")
            }
        }
    }
}

struct FactoryDraft:Sendable {
    let recipe:FactoryRecipe
    let input:String

    init(event:[String:Any]) throws {
        guard Set(event.keys)==["type","recipe"],event["type"] as? String=="local_factory",
              let row=event["recipe"] as? [String:String], row.count==9,
              let title=row["name"],let summary=row["description"],let fields=row["fields"],let code=row["code"],
              let a=row["test_a"],let b=row["test_b"],let x=row["expect_a"],let y=row["expect_b"],
              let input=row["input"],input.utf8.count<=1024,fields.utf8.count<=180,
              input.unicodeScalars.allSatisfy({$0=="\n" || $0=="\t" || (!CharacterSet.controlCharacters.contains($0) && !$0.properties.isDefaultIgnorableCodePoint)}) else {
            throw FactoryRecipe.malformed
        }
        recipe=FactoryRecipe(id:UUID(),name:title,summary:summary,
                             labels:fields.components(separatedBy:"|").map{$0.trimmingCharacters(in:.whitespaces)},
                             code:code,tests:[.init(input:a,expected:x),.init(input:b,expected:y)])
        try recipe.validate()
        if !input.isEmpty {_=try recipe.arguments(input)}
        self.input=input
    }
}

/// One helper per evaluation, no model credentials, project folder, shell or
/// inherited environment. A child also installs its own mandatory OS sandbox.
private final class FactoryProcess: @unchecked Sendable {
    private let process=Process()
    private let lock=NSLock()
    private var cancelled=false
    private var expired=false
    private static let workers=DispatchQueue(label:"local.yorunge.factory.engine",qos:.userInitiated)

    private func stop(timeout:Bool) {
        lock.withLock {
            if timeout {expired=true} else {cancelled=true}
            if process.isRunning {kill(process.processIdentifier,SIGKILL)}
        }
    }

    func run(_ data:Data) async throws -> String {
        try Task.checkCancellation()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {continuation in
                Self.workers.async {continuation.resume(with:Result {try self.execute(data)})}
            }
        } onCancel:{self.stop(timeout:false)}
    }

    private func execute(_ data:Data) throws -> String {
        guard let engine=Bundle.main.url(forAuxiliaryExecutable:"yorunge-factory"),
              (try? engine.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink)==false
        else {throw Problem("Korumalı araç çalıştırıcısı bulunamadı.")}
        let input=Pipe(),output=Pipe()
        let writer=input.fileHandleForWriting,reader=output.fileHandleForReading
        process.executableURL=engine
        process.arguments=[]
        process.environment=[:]
        process.currentDirectoryURL=URL(fileURLWithPath:"/",isDirectory:true)
        process.standardInput=input
        process.standardOutput=output
        process.standardError=FileHandle.nullDevice
        let watchdog=DispatchWorkItem { [weak self] in self?.stop(timeout:true) }
        try lock.withLock {
            guard !cancelled else {throw CancellationError()}
            try process.run()
        }
        DispatchQueue.global(qos:.userInitiated).asyncAfter(deadline:.now()+3,execute:watchdog)
        defer {
            watchdog.cancel()
            try? writer.close()
            try? reader.close()
            if process.isRunning {kill(process.processIdentifier,SIGKILL)}
            process.waitUntilExit()
        }
        try writer.write(contentsOf:data)
        try writer.close()
        var reply=Data()
        while let chunk=try reader.read(upToCount:16384),!chunk.isEmpty {
            reply.append(chunk)
            guard reply.count<=131072 else {throw Problem("Araç çıktısı çok büyük.")}
        }
        process.waitUntilExit()
        watchdog.cancel()
        try lock.withLock {
            if cancelled {throw CancellationError()}
            if expired {throw Problem("Araç zaman sınırını aştı.")}
        }
        guard process.terminationStatus==0,let row=try? JSONDecoder().decode([String:String].self,from:reply),
              row.count==1 else {throw Problem("Araç korumalı süreçte tamamlanamadı.")}
        if let value=row["result"],!value.isEmpty,value.utf8.count<=16384 {return value}
        throw Problem(row["error"].map{String($0.prefix(180))} ?? "Araç sonucu okunamadı.")
    }
}
