import Foundation
import CryptoKit
import Combine

struct BrainRequest:Identifiable {
    let id=UUID()
    var report:String?
}

struct ProjectNote:Codable,Identifiable,Sendable {
    enum Category:String,Codable,CaseIterable,Sendable {
        case decision="Karar", issue="Açık sorun", attempt="Başarısız deneme", solution="Çözüm"
    }
    let id:UUID
    let date:Date
    let category:Category
    let text:String
    let path:String?
    let digest:String?
    func outdated(in snapshot:ProjectBrain.Snapshot)->Bool {
        guard let path else {return false}
        return snapshot.files.first{$0.path==path}?.digest != digest
    }
}

// Notes are the user's private observations. They never enter the model context
// or the facts reported by the citation checker.
extension ProjectBrain {
    private var notesAAD:Data {Data(("project-notes-v1:"+scope).utf8)}
    private var notesFile:CheckedDataFile {
        CheckedDataFile(directory:directory,name:scope+".notes",maxBytes:512*1024,localOnly:true)
    }
    private func readNotes(_ file:CheckedDataFile) throws -> [ProjectNote] {
        try checkRoot()
        guard let bytes=try file.load() else {return []}
        let clear=try AES.GCM.open(AES.GCM.SealedBox(combined:bytes),using:key(create:false),authenticating:notesAAD)
        return try JSONDecoder().decode([ProjectNote].self,from:clear)
    }
    func notes() throws -> [ProjectNote] {try readNotes(notesFile)}
    func eraseNotes() throws {
        try checkRoot()
        let file=notesFile
        // Allow an explicit reset even when the old ciphertext fails authentication.
        if try file.load() != nil {try saveNotes([],to:file)}
    }
    private func saveNotes(_ notes:[ProjectNote],to file:CheckedDataFile) throws {
        let plain=try JSONEncoder().encode(notes)
        try checkRoot()
        guard let bytes=try AES.GCM.seal(plain,using:key(create:true),authenticating:notesAAD).combined,
              file.save(bytes) else {throw Problem("Proje notları kaydedilemedi.")}
    }
    func editNotes(_ edit:(inout [ProjectNote]) throws -> Void) throws -> [ProjectNote] {
        let file=notesFile
        var notes=try readNotes(file)
        try edit(&notes)
        guard notes.count<=100,notes.allSatisfy({!$0.text.isEmpty && $0.text.utf8.count<=2048 &&
            MemoryPrivacy.eligible($0.text) && (try? ProjectTools.validateText(Data($0.text.utf8))) != nil})
        else {throw Problem("En fazla 100 kısa not saklanabilir. Gizli bilgileri ve uzun metinleri çıkar.")}
        try saveNotes(notes,to:file)
        return notes
    }
}

struct BrainOptions:Codable,Equatable,Sendable {
    let scope:String
    var audit=true
    var receiver:String?
}

struct BrainHint:Sendable {
    let brain:ProjectBrain
    let receiver:String
    let text:String
}

// Serialize map reads and writes, including a refresh that was already in
// flight when a conversation was changed or a task was stopped.
actor BrainWorker {
    func refresh(_ brain:ProjectBrain) throws -> ProjectBrain.Snapshot {try brain.refresh()}
    func clear(_ brain:ProjectBrain) throws {
        try brain.clear()
        try brain.eraseNotes()
    }
    func hint(root:URL,directory:URL,scope:String,receiver:String,query:String) throws -> BrainHint {
        let brain=try ProjectBrain(root:root,directory:directory)
        guard brain.scope==scope else {throw Problem("Klasör değişti. Proje haritasını yeniden oluştur.")}
        let snapshot=try brain.refresh()
        return BrainHint(brain:brain,receiver:receiver,text:snapshot.context(query))
    }
    func inspect(_ text:String,brain:ProjectBrain,indexed:Bool) throws -> EvidenceCheck.Report {
        try review(text,brain:brain,indexed:indexed,includeExcerpts:false).report
    }
    func review(_ text:String,brain:ProjectBrain,indexed:Bool,includeExcerpts:Bool) throws
        -> (report:EvidenceCheck.Report, map:ProjectBrain.Snapshot?) {
        try brain.checkRoot()
        let map=indexed ? try brain.refresh():nil
        try Task.checkCancellation()
        let report=EvidenceCheck.inspect(text,root:brain.root,projectVersion:map?.version,
                                        testPaths:map?.files.filter{$0.kind == .test}.map(\.path) ?? [],
                                        projectPaths:map.flatMap{$0.limited ? nil:$0.files.map(\.path)} ?? [],
                                        includeExcerpts:includeExcerpts)
        try brain.checkRoot()
        return (report,map)
    }
}

@MainActor final class BrainModel:ObservableObject {
    let directory:URL?
    private let defaults:UserDefaults?
    let worker=BrainWorker()
    @Published private var settings:[String:BrainOptions]
    private static let key="local.yorunge.brain.v1"
    @Published private(set) var checking:UUID?
    @Published private(set) var result:(post:UUID,report:EvidenceCheck.Report)?
    @Published private(set) var issue:(post:UUID,text:String)?
    private var task:Task<Void,Never>?
    private var ticket=UUID()
    init(directory:URL?,defaults:UserDefaults?) {
        self.directory=directory
        self.defaults=defaults
        settings=defaults?.data(forKey:Self.key).flatMap{try? JSONDecoder().decode([String:BrainOptions].self,from:$0)} ?? [:]
    }
    private func key(_ url:URL)->String {SemanticText.key(url.standardizedFileURL.path.precomposedStringWithCanonicalMapping)}
    func options(_ root:URL?)->BrainOptions? {
        guard directory != nil,let root else {return nil}
        return settings[key(root)]
    }
    func configure(_ root:URL,options:BrainOptions?) {
        reset()
        settings[key(root)]=options
        if let bytes=try? JSONEncoder().encode(settings) {defaults?.set(bytes,forKey:Self.key)}
    }
    func reset() {
        task?.cancel()
        task=nil
        ticket=UUID()
        checking=nil
        result=nil
        issue=nil
    }
    func audit(_ post:Post,root:URL) {
        reset()
        guard let directory,let options=options(root),options.audit,!post.user,post.ready,
              post.problem.isEmpty,!post.body.isEmpty else {return}
        checking=post.id
        let id=ticket,body=post.body,postID=post.id
        task=Task { [weak self,worker] in
            defer {if self?.ticket==id {self?.checking=nil;self?.task=nil}}
            do {
                let brain=try ProjectBrain(root:root,directory:directory)
                guard brain.scope==options.scope else {throw Problem("Klasör değişti. Haritayı yenile.")}
                let report=try await worker.inspect(body,brain:brain,indexed:true)
                guard self?.ticket==id,!Task.isCancelled else {return}
                self?.result=(postID,report)
            } catch {
                guard self?.ticket==id,!Task.isCancelled else {return}
                self?.issue=(postID,error.localizedDescription)
            }
        }
    }
}

extension Studio {
    func openBrain(report:String?=nil) {
        guard !active,!showConsent,!showTimeMachine,undoReview==nil,settingsPage==nil,
              historyScope==nil,projectEditor==nil,!showVisuals,!showSemanticSearch else {return}
        brainRequest=BrainRequest(report:report)
    }
    // Bind the optional hint to the selected agent, exact private model endpoint
    // and model. Neither a cloud destination nor a text-only chat can opt in.
    var brainTarget:String? {
        guard thread.root != nil,agentMode,!thread.model.isEmpty else {return nil}
        if local,let endpoint=try? Endpoint(thread.host) {return endpoint.url.absoluteString}
        guard unslothAgentMode,let target=thread.unsloth,target==unslothProfile,target.model==thread.model,
              let bytes=try? JSONEncoder().encode(target),
              (try? UnslothTarget.parse(String(decoding:bytes,as:UTF8.self)))==target else {return nil}
        return target.address
    }
    var brainReceiver:String? {
        guard let target=brainTarget else {return nil}
        let values=[thread.mode.rawValue,thread.cli?.rawValue ?? "",nativeAgentMode ? "native":"direct",target,thread.model]
        return SemanticText.key(values.joined(separator:"\u{0}"))
    }
    var brainAccess:String? {
        guard let options=brain.options(thread.root),let receiver=options.receiver,
              receiver==brainReceiver else {return nil}
        return "brain-v1|"+options.scope+"|"+receiver
    }
    func currentHint(_ hint:BrainHint?)->String? {
        guard let hint,!hint.text.isEmpty,brainAccess != nil,thread.root?.standardizedFileURL.path==hint.brain.root.path,
              hint.receiver==brainReceiver,brain.options(thread.root)?.scope==hint.brain.scope,
              (try? hint.brain.checkRoot()) != nil else {return nil}
        return hint.text
    }
}
