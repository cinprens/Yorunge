import SwiftUI
import AppKit

enum SettingsPage:String, Identifiable, CaseIterable {
    case connections = "Bağlantılar"
    case profile = "Profil ve hafıza"
    case shortcuts = "Kısayollar"
    case updates = "Güncellemeler"
    var id:String {rawValue}
}

enum ExternalCLI:String, Codable, CaseIterable {
    case codex, claude
    var title:String {self == .codex ? "Codex CLI":"Claude Code"}
}

enum Engine: String, CaseIterable, Codable {
    case local = "LM Studio"
    case evrenLocal = "EVREN CLI · Yerel"
    case evren = "EVREN CLI · Bulut"
    case unsloth = "EVREN · Unsloth"
    var usesLMStudio: Bool { self == .local || self == .evrenLocal }
    var symbol: String {
        switch self {
        case .local: return "desktopcomputer"
        case .evrenLocal: return "terminal"
        case .evren: return "cloud"
        case .unsloth: return "server.rack"
        }
    }
}

// A process killed by SIGINT also reports status 2. Check the reason first.
enum UnslothSetupExit: Sendable {
    case saved, cancelled, failed
    init(reason:Process.TerminationReason, status:Int32) {
        switch (reason,status) {
        case (.exit,0): self = .saved
        case (.exit,2): self = .cancelled
        default: self = .failed
        }
    }
}

// Only public metadata crosses the setup helper's process boundary.
struct UnslothTarget: Equatable, Codable {
    let address: String
    let model: String

    static func parse(_ output: String) throws -> Self? {
        let invalid = Problem("Unsloth profili okunamadı. Bağlantı ayarlarını kontrol et.")
        guard let values = try? JSONDecoder().decode([String:String].self,from:Data(output.utf8)) else {throw invalid}
        if values.isEmpty {return nil}
        guard values.count == 2, let address = values["address"], let model = values["model"],
              let url = URLComponents(string:address), let scheme = url.scheme, ["http","https"].contains(scheme),
              let host = url.host, let port = url.port, address == "\(scheme)://\(host):\(port)/v1",
              let endpoint = try? Endpoint("\(host):\(port)"), endpoint.url.host == host,
              (1...180).contains(model.utf8.count), !model.hasPrefix("-"),
              model == model.trimmingCharacters(in:.whitespacesAndNewlines),
              model.unicodeScalars.allSatisfy({!CharacterSet.controlCharacters.contains($0) && !$0.properties.isDefaultIgnorableCodePoint}) else {throw invalid}
        return Self(address:address,model:model)
    }
}

struct ActionReview: Identifiable, Decodable, Equatable {
    let id: String
    let name: String
    let root: String
    let path: String
    let preview: String
    var undoDigest:String?
    var fileArguments:String?
    var safeDigest:String?
    var shell:Bool { name == "run_command" }
    var title: String {
        if shell { return "Terminal komutu" }
        return name == "create_file" ? "Yeni dosya" : "Dosya düzenlemesi"
    }
}
struct Activity: Identifiable, Codable {
    let id: String
    let name: String
    var label: String
    var detail = ""
    var status = "running"
    var elapsed: Int?
    var count = 0
    var relativePath:String?
    var undoID:String?
    var autoApproved:Bool?
    var approvalNote:String?
    var visualTest:Bool?
    var specialist:Specialist?
    var reviewOf:Specialist?
    // Presentation data never belongs in tool details, saved transcripts,
    // model contexts, performance records or the reviewer's relativePath.
    var trail:AtlasTrail?
    var inventory:AtlasInventory?
    enum CodingKeys:String,CodingKey {
        case id,name,label,detail,status,elapsed,count,relativePath,undoID,autoApproved,approvalNote,visualTest,specialist,reviewOf
    }
    var helper: Bool {name == "delegate_task"}
    var requiresDecision:Bool {["create_file","edit_file","run_command"].contains(name)}
    var mutation: Bool {requiresDecision && !(name=="run_command" && autoApproved==true)}
    var icon: String {
        switch name {
        case "controller":return "checkmark.shield"
        case "test_preview":return "checklist"
        case "cli":return "terminal.fill"
        case "skill":return "books.vertical"
        case "brain":return "point.3.connected.trianglepath.dotted"
        case "memory":return "brain.head.profile"
        case "compact":return "arrow.down.right.and.arrow.up.left"
        case "task_note":return "bookmark"
        case "delegate_task":return specialist?.icon ?? "person.2"
        case "run_command": return "terminal"
        case "create_file": return "doc.badge.plus"
        case "edit_file": return "pencil.line"
        case "list_files": return "folder"
        case "search_text": return "magnifyingglass"
        default: return "doc.text"
        }
    }
    static func title(_ name:String) -> String {
        ["test_preview":"Önizleme testi","list_files":"Klasör listeleme","read_file":"Dosya okuma","search_text":"Metin arama",
         "create_file":"Dosya oluşturma","edit_file":"Dosya düzenleme","run_command":"Terminal",
         "blocked":"Yetki dışı istek engellendi"][name] ?? name
    }
}
struct Post: Identifiable, Codable {
    var id = UUID()
    var user: Bool
    var body: String
    var model: String = ""
    var elapsed: Double = 0
    var first: Double?
    var tokens = 0
    var runs = [Activity]()
    var problem = ""
    var ready = false
    var visualRequested:Bool?
    var plan:AgentPlan?
    var imageCount:Int?
    var playReport:PlayReport?
    var contextUsage:TokenUse?
    var team:TeamRoute?
    var peerReview:PeerReviewStage?
    var thinking:ThinkingMode?
    var cli:ExternalCLI?
}
struct ThreadData: Identifiable, Codable {
    var id = UUID()
    var mode: Engine = .local
    var host = "127.0.0.1:1234"
    var model = ""
    var unsloth: UnslothTarget?
    var agent = true
    var root: URL?
    var messages = [Post]()
    var draft = ""
    var modified = Date()
    var pinned = false
    var nickname = ""
    var projectID:UUID?
    var archived:Bool?
    // Legacy Unsloth conversations with messages were opened in EVREN plan
    // mode. Keep that scope until the user switches this conversation.
    var unslothAgent:Bool?
    var directAgent:Bool?
    var cli:ExternalCLI?
    var contextFallback:Int?
    var autoCompact:Bool?
    var taskCheckpoint:TaskCheckpoint?
    var teamSettings:TeamSettings?
    var thinking:ThinkingMode?
    var prefersUnslothAgent:Bool {unslothAgent ?? messages.isEmpty}
    var hasContent: Bool { !messages.isEmpty || !draft.isEmpty || !nickname.isEmpty || pinned }
    var title: String {
        if !nickname.isEmpty {return nickname}
        let prompt = messages.first?.body ?? (draft.isEmpty ? "Yeni sohbet" : draft)
        return String(prompt.replacingOccurrences(of:"\n",with:" ").prefix(65))
    }
}

final class Child: @unchecked Sendable {
    let process = Process()
    private let pipe = Pipe()
    private let input = Pipe()
    private let writer = DispatchQueue(label:"local.yorunge.input")
    private var interactive:Bool {process.arguments?.last == "--interactive"}
    func decide(id:String,allow:Bool,autoDigest:String?=nil,safeDigest:String?=nil) throws {
        var payload:[String:Any]=["type":"decision","id":id,"allow":allow]
        payload["autoDigest"]=autoDigest
        payload["safeDigest"]=safeDigest
        try answer(payload)
    }
    func answer(_ reply:[String:Any]) throws {
        guard interactive, process.isRunning else {throw Problem("İstek artık geçerli değil.")}
        var data = try JSONSerialization.data(withJSONObject:reply)
        data.append(10)
        try writer.sync {try input.fileHandleForWriting.write(contentsOf:data)}
    }
    enum Relay {
        case lmStudio(String,String)
        case unsloth(String)
    }
    init(executable:URL, args:[String], dir:URL, relay:Relay? = nil) {
        process.executableURL = executable
        process.arguments = args
        process.currentDirectoryURL = dir
        process.standardOutput = pipe
        process.standardError = args.last == "--interactive" ? FileHandle.nullDevice as Any : pipe as Any
        process.standardInput = input
        var env = ProcessInfo.processInfo.environment
        if let relay {
            // The bundled launcher must not inherit a cloud endpoint or credentials.
            env = env.filter { !$0.key.hasPrefix("EVREN_") && !$0.key.hasPrefix("YORUNGE_") && !$0.key.hasPrefix("UNSLOTH_") }
            if executable.lastPathComponent=="python3",args.contains(where:{$0.hasSuffix("/evren-yerel.py")}) {env["YORUNGE_DESKTOP_PLAN"]="1"}
            switch relay {
            case let .lmStudio(host,model):
                env["YORUNGE_LM_ADDRESS"] = host
                env["YORUNGE_LM_MODEL"] = model
            case let .unsloth(endpoint):
                env["YORUNGE_UNSLOTH_ENDPOINT"] = endpoint
            }
        }
        env["NO_COLOR"] = "1"
        env.removeValue(forKey:"EVREN_DEV")
        env["PATH"] = NSHomeDirectory() + "/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        process.environment = env
    }
    func stop() {
        if process.isRunning { process.terminate() }
        writer.async { [input] in try? input.fileHandleForWriting.close() }
    }
    func start(data: Data, line: @escaping @Sendable (String)->Void, done: @escaping @Sendable (Int32)->Void) throws {
        try process.run()
        writer.async { [self] in
            do {
                var packet = data
                if interactive {packet.append(10)}
                try input.fileHandleForWriting.write(contentsOf:packet)
                if !interactive {try input.fileHandleForWriting.close()}
            } catch {stop()}
        }
        DispatchQueue.global(qos:.userInitiated).async { [self] in
            var buf = Data()
            while true {
                let d = pipe.fileHandleForReading.availableData
                if d.isEmpty {break}
                buf.append(d)
                while let n = buf.firstIndex(of:10) {
                    let message = String(decoding:buf[..<n],as:UTF8.self)
                    buf = Data(buf[buf.index(after:n)...])
                    if !message.isEmpty { line(message) }
                }
                if buf.count > 8_388_608 {stop();break}
            }
            if !buf.isEmpty {line(String(decoding:buf,as:UTF8.self))}
            process.waitUntilExit()
            done(process.terminationStatus)
        }
    }
    private static func auxiliary(_ executable:URL, _ args:[String]) -> Process {
        let p = Process()
        p.executableURL = executable
        p.arguments = args
        p.currentDirectoryURL = FileManager.default.temporaryDirectory
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        p.environment = ["HOME":NSHomeDirectory(),"PATH":"/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin", "NO_COLOR":"1","LANG":"en_US.UTF-8"]
        return p
    }
    static func setupUnsloth(_ executable:URL) async -> UnslothSetupExit {
        await Task.detached {
            let p = auxiliary(executable,["setup-gui"])
            do {try p.run()} catch {return UnslothSetupExit.failed}
            p.waitUntilExit()
            return UnslothSetupExit(reason:p.terminationReason,status:p.terminationStatus)
        }.value
    }
    enum Capture {case combined, stdout}
    static func info(_ executable: URL,_ args:[String], capture:Capture = .combined) async -> String {
        await Task.detached {
            let p = auxiliary(executable,args), pipe = Pipe()
            p.standardOutput = pipe
            if capture == .combined {p.standardError = pipe}
            do {try p.run()} catch {return ""}
            let out = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            if capture == .stdout && (p.terminationReason != .exit || p.terminationStatus != 0) {return ""}
            return String(decoding:out,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
        }.value
    }
}

@MainActor final class Studio: ObservableObject {
    // Normalized images are transient. They never enter Post, ThreadData, the
    // archive, embeddings or a controller prompt. Even retries are explicit.
    @Published private(set) var draftImages=[ChatImage]()
    @Published private(set) var importingImages=false
    @Published private(set) var modelFeatures:ModelFeatures?
    @Published private(set) var readingFeatures=false
    private var featureID=UUID()
    private(set) var resumingTask=false
    private var imageLoad:Task<Void,Never>?
    private var recentImages=[(UUID,[ChatImage])]()
    var imageEnabled:Bool {nativeAgentMode && !unslothChanged && modelFeatures?.vision != false}
    var canAttachImages:Bool {
        imageEnabled && !importingImages && !active && !showConsent && !settingUpUnsloth && draftImages.count<ChatImage.maxCount
    }
    var thinkingMode:ThinkingMode {thread.thinking ?? .balanced}
    func chooseThinking(_ mode:ThinkingMode) {
        guard nativeAgentMode,!active,!showConsent else {return}
        thread.thinking=mode
    }
    var currentPrompt:String {
        let text=thread.draft.trimmingCharacters(in:.whitespacesAndNewlines)
        guard text.isEmpty,!draftImages.isEmpty else {return text}
        return "Eklediğim görselleri Türkçe açıkla. Yalnızca incele, dosya veya terminal işlemi yapma."
    }

    func images(for id:UUID)->[ChatImage] {
        recentImages.first(where:{$0.0==id})?.1 ?? []
    }
    private func resetImages() {
        imageLoad?.cancel()
        imageLoad=nil
        importingImages=false
        draftImages.removeAll()
        recentImages.removeAll()
        verifyPreview=false
        playEvidence=nil
    }
    func removeImage(_ id:UUID) {
        guard !active,!showConsent else {return}
        draftImages.removeAll{$0.id==id}
    }
    func addImageFiles(_ urls:[URL]) {
        guard !urls.isEmpty else {return}
        importImages(count:urls.count) {
            try urls.map {url in
                try Task.checkCancellation()
                return try ChatImage.load(url:url)
            }
        }
    }
    func addImageData(_ data:Data) {
        importImages(count:1) { [try ChatImage.load(data:data)] }
    }
    private func importImages(count:Int,_ load:@Sendable @escaping ()throws->[ChatImage]) {
        guard !active,!showConsent,!importingImages else {return}
        guard count<=ChatImage.maxCount-draftImages.count else {
            note="Bir mesaja en fazla 3 görsel ekleyebilirsin.";return
        }
        guard canAttachImages else {note="Görsel eklemek için görsel destekli bir model ve CLI ajanı seç.";return}
        importingImages=true
        note=""
        imageLoad=Task { [weak self] in
            let worker=Task.detached(priority:.userInitiated) {try load()}
            let result=await withTaskCancellationHandler(operation:{await worker.result},onCancel:{worker.cancel()})
            guard !Task.isCancelled,let self else {return}
            self.importingImages=false
            self.imageLoad=nil
            guard self.canAttachImages else {return}
            switch result {
            case .success(let images):
                guard self.draftImages.count+images.count<=ChatImage.maxCount else {
                    self.note="Bir mesaja en fazla 3 görsel ekleyebilirsin.";return
                }
                self.draftImages += images
                self.composerFocus=UUID()
            case .failure(let error):
                self.note=(error as? Problem)?.errorDescription ?? "Görsel hazırlanamadı."
            }
        }
    }

    // Query only public model metadata through the exact credential helper.
    // The draft, files, and images never leave this Mac while composing.
    func refreshModelFeatures() async {
        guard nativeAgentMode,let target=thread.unsloth,target==unslothProfile,
              !settingUpUnsloth,let helper=Bundle.main.url(forAuxiliaryExecutable:"yorunge-unsloth") else {return}
        let key=UUID()
        featureID=key
        readingFeatures=true
        let data=await Child.info(helper,["model-info",target.address,target.model],capture:.stdout)
        guard key==featureID else {return}
        readingFeatures=false
        guard target==unslothProfile,!settingUpUnsloth else {return}
        modelFeatures=try? JSONDecoder().decode(ModelFeatures.self,from:Data(data.utf8))
        if modelFeatures?.vision==false && (!draftImages.isEmpty || importingImages) {
            note="Seçili model görsel kabul etmiyor. Görseller gönderilmedi."
        }
    }

    func configureAgentJob(_ job:inout [String:Any],team:TeamRoute?=nil) throws {
        guard nativeAgentMode else {throw Problem("Önce bir CLI ajanı seç.")}
        let route=team ?? routeTeam(currentPrompt)
        job["specialists"]=route.job
        job["peerReview"]=route.allowsPeerReview && teamSettings.peerReview ? true:nil
        if compactionEnabled,let capacity=contextCapacity {
            job["autoCompact"]=true
            job["contextLimit"]=capacity
        }
        if !draftImages.isEmpty {
            guard imageEnabled else {throw Problem("Bu model görsel kabul etmiyor. Görseller gönderilmedi.")}
            job["images"]=draftImages.map{$0.data.base64EncodedString()}
        }
        if canPlayTest {
            job["visualPreview"]=true
            if verifyPreview {job["verifyPreview"]=true}
        } else if verifyPreview {
            throw Problem("Görsel test için bir proje ve görsel destekli Unsloth modeli seç.")
        }
        if modelFeatures?.reasoning != false {
            guard !(modelFeatures?.alwaysOn==true && thinkingMode == .quick) else {
                throw Problem("Bu modelde düşünme kapatılamıyor. Başka bir düzey seç.")
            }
            job["thinking"]=thinkingMode.rawValue
            if let modelFeatures {job["effortLevels"]=modelFeatures.levels}
        }
    }

    @Published var visualRequest:VisualRequest = .automatic
    @Published var showVisuals = false
    @Published var thread = ThreadData() {didSet {
        if oldValue.id != thread.id || oldValue.root != thread.root {
            atlasTask?.cancel()
            atlasTask=nil
            brain.reset()
        }
        if oldValue.id != thread.id {visualRequest = .automatic}
        if oldValue.id != thread.id || oldValue.projectID != thread.projectID || oldValue.root != thread.root ||
            oldValue.mode != thread.mode || oldValue.model != thread.model || oldValue.unsloth != thread.unsloth ||
            oldValue.prefersUnslothAgent != thread.prefersUnslothAgent || oldValue.directAgent != thread.directAgent || oldValue.cli != thread.cli {
            resetImages()
            resetSkillSession()
            if thread.taskCheckpoint?.matches(thread)==false {thread.taskCheckpoint=nil}
        }
        if let scope=autoScope, !scope.matches(thread) {setAutoApproval(false)}
        if let grant=taskApproval,!grant.scope.matches(thread) {cancelTaskApproval()}
        scheduleSave()
    }}
    @Published var saved = [ThreadData]() {didSet {scheduleSave()}}
    @Published var profile = PersonalProfile() {
        didSet {
            if profile != oldValue {approved = nil;resetSkillSession();scheduleSave()}
            if oldValue.rememberChats && !profile.rememberChats {
                thread.taskCheckpoint=nil
                for i in saved.indices {saved[i].taskCheckpoint=nil}
                clearIndex()
            }
        }
    }
    let semanticIndex:SemanticIndex
    @Published var showSemanticSearch = false
    @Published var semanticQuery = ""
    @Published var destinationPost: UUID?
    @Published var indexWarning = ""
    @Published var settingsPage:SettingsPage?
    let skills:SkillBook
    @Published var skillBusy=false
    @Published var skillNotice=""
    var skillTask:Task<Void,Never>?
    var skillJob:UUID?
    var skillRun:SkillRun?
    var lastSkillSample:SkillSample?
    var skillSuggestion:SkillEntry?
    var skillEmbedding:SkillMatch.Embed = {try await EmbeddingClient().embed($0)}
    #if SKILL_TESTS
    var extractOverride:((SkillEvidence) async throws -> SkillRecipe)?
    var auditOverride:((SkillRecipe,SkillEvidence) async throws -> SkillAudit)?
    #endif
    let performance:PerformanceStore
    private var capture:PerformanceCapture?
    @Published var renameID: UUID?
    @Published var deleteID: UUID?
    @Published var projects=[ChatProject]() {didSet {scheduleSave()}}
    @Published var localTools=LocalTools() {
        didSet {toolCatalogStamp=Self.catalogStamp(localTools)}
    }
    @Published var toolRequest:ToolRequest?
    let kitchen:ToolKitchen
    let toolAgent:ToolAgent
    private var rankedTools=[UUID]()
    private var discoveryScope:Destination?
    private var toolCatalogStamp=""
    private var offeredTools:ToolCatalog?
    private var selectedTool:ToolRequest?
    private static func catalogStamp(_ tools:LocalTools)->String {
        let labels=tools.items.map{[$0.name,$0.purpose]}
        return SemanticText.key(String(decoding:(try? JSONEncoder().encode(labels)) ?? Data(),as:UTF8.self))
    }
    @Published var projectEditor:ProjectEditorRequest?
    @Published var historyScope:ProjectScope?
    @Published var historyArchived=false
    @Published var semanticScope:ProjectScope = .all
    @Published var composerFocus = UUID()
    @Published private(set) var storageIssue = ""
    private(set) var libraryBlocked = false
    private var isFirstLaunch = false
    private var library: LocalLibrary?
    private let writes = DispatchQueue(label:"local.yorunge.history",qos:.utility)
    private var pending: Task<Void,Never>?
    private var revision = 0
    @Published var active = false
    @Published var review: ActionReview? {
        didSet { capture?.waiting(review != nil || invitation != nil) }
    }
    @Published private(set) var reviewReason=""
    @Published private(set) var manualAdvice:ManualAdvice?
    @Published private(set) var advicePending=false
    private var adviceTask:Task<Void,Never>?
    private var adviceDeadline:Task<Void,Never>?
    private var adviceID:UUID?
    private var previewStamp:String?
    @Published private(set) var checkingPrompt=false
    @Published private(set) var autoApprovalCount=0
    @Published private(set) var safeTerminalEnabled=true
    private static let safeTerminalKey="terminal.safeReads.v1"
    private var terminalScope:(destination:Destination,project:UUID?,anchor:FileHandle)?
    func setSafeTerminal(_ enabled:Bool) {
        guard !showConsent,!enabled || !active else {return}
        safeTerminalEnabled=enabled
        consentDefaults?.set(enabled,forKey:Self.safeTerminalKey)
    }
    // Turning off the switch vetoes subsequent reads immediately. Keep the
    // initial sending scope stable until the current request finishes.
    private var safeTerminalAccess:Bool {
        agentMode && thread.root != nil && (terminalScope?.destination.safeTerminal ?? safeTerminalEnabled)
    }
    var terminalPolicy:String {
        safeTerminalEnabled
            ? "Güvenli terminal basit proje okumalarını otomatik yapar. Diğer komutlar için sana sorulur."
            : "Her terminal komutu için sana sorulur."
    }
    @Published private var autoScope:ApprovalScope?
    private var approvedHTML=[String:String]()
    @Published private var taskApproval:TaskApproval?
    @Published private var offer:TaskApproval?
    @Published var trustNextSteps=false
    @Published private(set) var taskAutoCount=0
    @Published private(set) var reviewStep=""
    private var currentIntent:ControllerRequest?
    private var controllerTask:Task<Void,Never>?
    private var controllerDeadline:Task<Void,Never>?
    private var controllerID:UUID?
    private var controllerReply:((ControllerVerdict)->Void)?
    private var seenDecisions=Set<String>()
    #if APPROVAL_TESTS
    var controllerOverride:ReviewController.Check?
    var adviceOverride:ManualReviewer.Explain?
    #endif
    let undoStore=UndoStore()
    let brain:BrainModel
    var atlasTask:Task<Void,Never>?
    @Published var brainRequest:BrainRequest?
    let timeDirectory:URL?
    @Published var showTimeMachine=false
    private var recordingRevision=false
    func recordRevision(_ kind:TimeVault.Kind,title:String="") {
        guard let timeDirectory,let root=thread.root else {return}
        do {
            try TimeVault(root:root,directory:timeDirectory).checkpoint(kind,title:title)
        } catch {
            note="Zaman Makinesi kaydedemedi. "+error.localizedDescription
        }
    }
    func invalidateAfterRestore(_ root:URL) {
        guard thread.root==root else {return}
        undoStore.clear(root:root)
        brain.reset()
        resetSkillSession()
        setAutoApproval(false)
        approvedHTML.removeAll()
        trial=nil
        playEvidence=nil
        thread.taskCheckpoint=nil
        for i in saved.indices where saved[i].root==root {saved[i].taskCheckpoint=nil}
        revertedPath=""
        undoRevision=UUID()
    }
    @Published var undoReview:UndoReview?
    @Published var undoRevision=UUID()
    var revertedPath=""
    private var pendingUndo:(run:String,snapshot:UndoStore.Pending)?
    @Published private(set) var invitation:TestInvitation? {
        didSet { capture?.waiting(review != nil || invitation != nil) }
    }
    @Published private(set) var trial:Trial?
    private var testDeadline:Task<Void,Never>?
    private var seenTests=Set<String>()
    @Published private(set) var verifyPreview=false
    @Published private(set) var playEvidence:PlayEvidence?
    private var visualChecks=0
    private var visualScope:ApprovalScope?
    private var visualReviewTask:Task<Void,Never>?
    private var visualRequested=false
    private var lastVisualPage:(path:String,stamp:String)?
    private var editedPages=Set<String>()
    var canPlayTest:Bool {imageEnabled && thread.root != nil}
    func requestPlayTest(_ enabled:Bool) {
        guard !active,!showConsent,!enabled || canPlayTest else {return}
        verifyPreview=enabled
    }
    #if APPROVAL_TESTS
    var visualReviewOverride:((String,PreviewTest,Bool,Int,[Data],UnslothTarget) async throws -> VisualReview)?
    #endif
    var testing:Bool {trial != nil && trial?.passed == nil}
    @Published var phase = ""
    @Published private(set) var evrenTurn = 0
    @Published private(set) var modelPulse:Date?
    var startedAt:Date {begun}
    @Published var localModels = [String]()
    @Published var remoteModels = [String]()
    @Published var serverUp = false
    @Published var checking = false
    @Published var checkIssue = ""
    @Published var version = ""
    @Published var updates = CLIUpdates()
    private var cliCheckID=UUID()
    @Published var key = false
    @Published private(set) var unslothProfile: UnslothTarget?
    @Published private(set) var settingUpUnsloth = false
    @Published private(set) var unslothIssue = ""
    @Published var showConsent = false
    @Published var startBusy = false
    @Published var note = ""
    private let cli = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/evren")
    private let lms = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".lmstudio/bin/lms")
    private var current: Child?
    private var requestID: UUID?
    private var begun = Date()
    private var bufferedText = ""
    private var paint: Task<Void,Never>?
    private var success = false
    private var err = ""
    private struct Destination: Equatable {
        let threadID: UUID
        let mode: Engine
        let model: String
        let endpoint: String
        let root: URL?
        let recall: Bool
        let agent: Bool
        let evrenAgent: Bool
        let cli:ExternalCLI?
        let cliVersion:String?
        let taskNotes: Bool
        let skillAccess:String?
        let brainAccess:String?
        let safeTerminal:Bool
        let localTools:String?
    }
    private var destination:Destination {
        Destination(threadID:thread.id,mode:thread.mode,model:thread.model,
                    endpoint:isUnsloth ? thread.unsloth?.address ?? "" : thread.host,
                    root:thread.root,recall:autoRecallActive,agent:agentMode,evrenAgent:evrenAgentMode,
                    cli:externalCLI,cliVersion:externalVersion,taskNotes:keepsTaskNotes,skillAccess:skillAccess,brainAccess:brainAccess,
                    safeTerminal:safeTerminalAccess,localTools:agentMode ? toolCatalogStamp + (kitchen.automatic ? ".kitchen":""):nil)
    }
    private var approved: Destination?
    private let consentDefaults: UserDefaults?
    private static let grantsKey = "unsloth.rememberedDestinations.v1"
    @Published private(set) var unslothGrants = Set<String>()

    // The remembered grant is narrower than a blanket network permission.
    // Omit the conversation ID, but bind the exact destination and data scope.
    private var grantID: String? {
        guard isUnsloth, !settingUpUnsloth, let target=thread.unsloth,
              target==unslothProfile, target.model==thread.model else {return nil}
        // v0.23 grants covered a text relay. An isolated native agent session
        // with MCP needs a new consent, tied to its client and installed version.
        let mode:String
        if let cli=externalCLI {
            guard let release=externalVersion else {return nil}
            mode=["unsloth-native-cli-v2",cli.rawValue,release,keepsTaskNotes ? "notes":"no-notes"].joined(separator:"|")
        } else {
            mode=keepsTaskNotes ? "evren-unsloth-agent-notes-v1" : evrenAgentMode ? "evren-unsloth-agent-v1" : unslothAgentMode ? "unsloth-agent-v1":"unsloth-plan-v1"
        }
        var scope = [mode,target.address,target.model,
                     thread.root?.standardizedFileURL.path ?? "",
                     autoRecallActive ? "recall":"no-recall",
                     profile.shareWithModel ? "profile":"no-profile"]
        if let skillAccess {scope.append(skillAccess)}
        if let brainAccess {scope.append(brainAccess)}
        if safeTerminalAccess {scope.append("safe-terminal-v1")}
        if agentMode {scope.append("local-tools-v1:"+toolCatalogStamp)}
        if agentMode && kitchen.automatic {scope.append("kitchen-discovery-v2")}
        guard let bytes = try? JSONEncoder().encode(scope) else {return nil}
        return SemanticText.key(String(decoding:bytes,as:UTF8.self))
    }
    var canRememberUnsloth:Bool {grantID != nil}
    var remembersUnsloth:Bool {
        guard let grantID else {return false}
        return unslothGrants.contains(grantID)
    }
    var needsConsent:Bool {thread.mode == .evren || (external && approved != destination && !remembersUnsloth)}
    func rememberUnsloth() {
        guard !active, let grantID else {return}
        unslothGrants.insert(grantID)
        consentDefaults?.set(unslothGrants.sorted(),forKey:Self.grantsKey)
    }
    func forgetUnsloth(currentOnly:Bool = false) {
        guard !active else {return}
        if approved?.mode == .unsloth {approved=nil}
        if currentOnly {
            if let grantID {unslothGrants.remove(grantID)}
            consentDefaults?.set(unslothGrants.sorted(),forKey:Self.grantsKey)
            return
        }
        unslothGrants.removeAll()
        consentDefaults?.removeObject(forKey:Self.grantsKey)
    }
    var consentScope: String {
        let prefix = isUnsloth ? connectionLabel + (externalVersion.map{" "+$0} ?? "") + " · ":""
        if let url=thread.root {return prefix + url.path}
        return prefix + "Klasör seçilmemiş sohbetler"
    }
    private var retrieval:Task<Void,Never>?
    private var retrievalID: UUID?
    var recalling: Bool {retrievalID != nil}
    var autoRecallActive:Bool {
        profile.autoRecall && profile.rememberChats && !libraryBlocked && thread.supportsRecall
    }
    private var refreshID = UUID()
    private var unslothRefreshID = UUID()
    private var lastHost = "127.0.0.1:1234"
    private var temp: URL?
    init(library: LocalLibrary? = nil, index:SemanticIndex = SemanticIndex(), consentDefaults:UserDefaults? = nil,
         performance:PerformanceStore? = nil,skills:SkillBook? = nil,timeDirectory:URL?=nil,brainDirectory:URL?=nil,
         kitchenDirectory:URL?=nil,toolSemantics:ToolSemantics?=nil) {
        let factory=ToolKitchen(directory:kitchenDirectory,defaults:consentDefaults)
        kitchen=factory
        toolAgent=ToolAgent(semantics:toolSemantics,defaults:consentDefaults)
        brain=BrainModel(directory:brainDirectory,defaults:consentDefaults)
        self.timeDirectory=timeDirectory
        self.skills = skills ?? SkillBook()
        self.performance = performance ?? PerformanceStore()
        self.consentDefaults=consentDefaults
        let registeredTools=LocalTools(defaults:consentDefaults,
            sample:Bundle.main.url(forResource:"MetinOlcer",withExtension:"html",subdirectory:"Araclar"),
            manifest:Bundle.main.url(forResource:"Katalog",withExtension:"json",subdirectory:"Araclar"),recipes:factory.recipes)
        localTools=registeredTools
        toolCatalogStamp=Self.catalogStamp(registeredTools)
        safeTerminalEnabled=consentDefaults?.object(forKey:Self.safeTerminalKey) as? Bool ?? true
        updates=CLIUpdates(consentDefaults)
        semanticIndex=index
        unslothGrants=Set(consentDefaults?.stringArray(forKey:Self.grantsKey) ?? [])
        signal(SIGPIPE,SIG_IGN)
        if let value = UserDefaults.standard.string(forKey:"lmAddress"), (try? Endpoint(value)) != nil {
            thread.host = value
            lastHost = value
        }
        do {
            if let restored = try library?.load() {
                profile = restored.profile
                if profile.rememberChats {
                    thread = restored.current
                    saved = restored.saved
                    projects = restored.projects ?? []
                    if !usesLMStudio { thread.host = lastHost }
                } else { isFirstLaunch = true }
            } else { isFirstLaunch = true }
        } catch {
            libraryBlocked = true
            storageIssue = "Geçmiş okunamadı. Eski kayıt korunuyor, yeni sohbetler kaydedilmiyor."
        }
        self.library = library
        factory.connect(self)
    }

    private var snapshot: LibraryState {
        var current=thread
        // Save a restart-safe note at the normal archive cadence, even if a
        // process exits during a tool call. Never serialize a pending grant.
        if requestID != nil,keepsTaskNotes {current.taskCheckpoint=noteForCurrentProgress()}
        return LibraryState(profile:profile,current:current,saved:saved,projects:projects)
    }
    // Coalesce typing and stream events. Capture one immutable value on the
    // main actor, then encode it off the UI thread in strict write order.
    private func scheduleSave() {
        guard library != nil, !libraryBlocked, pending == nil else {return}
        let delay:UInt64 = active ? 2_000_000_000 : 350_000_000
        pending = Task { [weak self] in
            do {try await Task.sleep(nanoseconds:delay)} catch {return}
            guard let self, let store = self.library else {return}
            self.pending = nil
            self.revision += 1
            let generation = self.revision
            let state = self.snapshot
            self.writes.async { [weak self] in
                let ok = (try? store.save(state)) != nil
                Task { @MainActor [weak self] in
                    guard let self, self.revision == generation else {return}
                    self.didSave(ok)
                }
            }
        }
    }
    private func didSave(_ ok: Bool) {
        let text = ok ? "" : "Yerel hafıza kaydedilemedi. Disk alanını ve dosya izinlerini kontrol et."
        if text != storageIssue {storageIssue = text}
    }
    func flush() {
        guard let library, !libraryBlocked else {return}
        pending?.cancel()
        pending = nil
        revision += 1
        let state = snapshot
        let ok = writes.sync { (try? library.save(state)) != nil }
        didSave(ok)
    }
    func shutdown() {
        kitchen.shutdown()
        resetSkillSession()
        stop()
        skills.storage.finishPendingWrites()
        flush()
        performance.finishPendingWrites()
    }
    private func edit(_ id: UUID, _ action: (inout ThreadData)->Void) {
        guard !active else {return}
        if id == thread.id { action(&thread) }
        else if let i = saved.firstIndex(where:{$0.id == id}) { action(&saved[i]) }
    }
    func pin(_ id: UUID) {edit(id) {$0.pinned.toggle()}}
    func rename(_ id: UUID, to name: String) {
        let clean = name.trimmingCharacters(in:.whitespacesAndNewlines)
        edit(id) { $0.nickname = String(clean.prefix(80)) }
    }
    func clearIndex() {
        do {try semanticIndex.clear();indexWarning=""}
        catch {indexWarning="Yerel arama dizini temizlenemedi. Dosya izinlerini kontrol et."}
    }
    func openMemory(_ source: MemoryPassage) {
        guard !active, let id=source.threadID, let post=source.postID,
              let target=([thread]+saved).first(where:{$0.id == id}),
              target.messages.contains(where:{$0.id == post}) else {return}
        select(target)
        destinationPost=post
    }
    func quoteMemory(_ source: MemoryPassage) {
        guard !active else {return}
        // Visible and editable. Never silently append other chats to a request.
        let quoted = source.text.replacingOccurrences(of:"\n",with:"\n> ")
        thread.draft += (thread.draft.isEmpty ? "" : "\n\n") + "Alıntı (yalnızca bağlam):\n> " + quoted + "\n\n"
        composerFocus=UUID()
    }
    func delete(_ id: UUID) {
        guard !active else {return}
        if thread.id == id {new(archiving:false)}
        saved.removeAll {$0.id == id}
        clearIndex()
        flush()
    }
    func clearChats() {
        guard !active else {return}
        new(archiving:false)
        saved = []
        undoStore.clear()
        projects = []
        if libraryBlocked {libraryBlocked = false}
        clearIndex()
        flush()
    }
    var sharesProfile: Bool {
        profile.shareWithModel && thread.mode != .evren &&
        (!profile.name.isEmpty || !profile.instructions.isEmpty)
    }
    var unslothAgentMode:Bool {isUnsloth && thread.unsloth != nil && thread.prefersUnslothAgent}
    var agentMode: Bool {(local && thread.agent) || unslothAgentMode}
    @Published private(set) var cliVersions:[ExternalCLI:String]=[:] {didSet {
        if let cli=externalCLI,oldValue[cli] != cliVersions[cli] {
            approved=nil
            resetSkillSession()
            setAutoApproval(false)
            cancelTaskApproval()
        }
    }}
    @Published private(set) var checkingCLIs=false
    func refreshCLIs() async {
        guard !checkingCLIs,!active else {return}
        checkingCLIs=true
        defer {checkingCLIs=false}
        guard let file=Bundle.main.url(forResource:"cli_bridge",withExtension:"py") else {cliVersions=[:];return}
        let raw=await Child.info(URL(fileURLWithPath:"/usr/bin/python3"),["-I","-B",file.path,"status"],capture:.stdout)
        guard !active else {return}
        let data=(try? JSONDecoder().decode([String:String].self,from:Data(raw.utf8))) ?? [:]
        var versions:[ExternalCLI:String]=[:]
        for cli in ExternalCLI.allCases {
            if let v=data[cli.rawValue],v.utf8.count<=80,
               v.range(of:"^[0-9]+[.][0-9]+[.][0-9]+[a-zA-Z0-9.+_-]*$",options:.regularExpression) != nil {
                versions[cli]=v
            }
        }
        cliVersions=versions
    }
    var externalCLI:ExternalCLI? {unslothAgentMode ? thread.cli:nil}
    private var externalVersion:String? {externalCLI.flatMap{cliVersions[$0]}}
    var nativeAgentMode:Bool {unslothAgentMode && thread.directAgent != true}
    var evrenAgentMode:Bool {nativeAgentMode && thread.cli==nil}
    var nativeAgentTitle:String {externalCLI?.title ?? "EVREN CLI"}
    private var directAgentMode:Bool {unslothAgentMode && thread.cli==nil && thread.directAgent == true}
    var connectionLabel:String {
        guard isUnsloth else {return thread.mode.rawValue}
        if let externalCLI {return externalCLI.title}
        return evrenAgentMode ? "EVREN · Ajan" : directAgentMode ? "Yörünge · Ajan" : "EVREN · Plan"
    }
    func setAgentMode(_ enabled:Bool,direct:Bool=false,cli:ExternalCLI?=nil) {
        guard !active,!showConsent,!settingUpUnsloth,local || isUnsloth else {return}
        if let cli, !isUnsloth || !enabled || direct || cliVersions[cli]==nil {return}
        if isUnsloth {
            var next=thread
            next.unslothAgent=enabled
            next.directAgent=enabled && direct
            next.cli=cli
            thread=next
        } else {thread.agent=enabled}
        approved=nil
    }
    var local: Bool { thread.mode == .local }
    var usesLMStudio: Bool { thread.mode.usesLMStudio }
    var isUnsloth: Bool { thread.mode == .unsloth }
    var unslothChanged: Bool {
        isUnsloth && thread.unsloth != nil && thread.unsloth != unslothProfile
    }
    var onMac: Bool { (try? Endpoint(thread.host).onThisMac) == true }
    var external: Bool { !usesLMStudio || !onMac }
    func connected(_ mode: Engine) -> Bool {
        switch mode {
        case .local: return serverUp
        case .evrenLocal: return serverUp && !version.isEmpty
        case .evren: return !version.isEmpty && key
        case .unsloth:
            guard !settingUpUnsloth,unslothProfile != nil else {return false}
            if let externalCLI {return cliVersions[externalCLI] != nil}
            return directAgentMode || !version.isEmpty
        }
    }
    var connected: Bool { connected(thread.mode) }
    var models:[String] {
        if isUnsloth {
            guard let target = thread.unsloth, target == unslothProfile else {return []}
            return [target.model]
        }
        return usesLMStudio ? localModels : remoteModels
    }
    var ready: Bool { connected && models.contains(thread.model) }
    var status: String {
        if active { return phase }
        if isUnsloth {
            if settingUpUnsloth {return "Kurulum bekleniyor"}
            if unslothProfile == nil {return "Kurulum gerekiyor"}
            if unslothChanged {return "Yeni sohbet gerekli"}
            if let externalCLI {
                if let v=cliVersions[externalCLI] {return externalCLI.title+" "+v}
                return checkingCLIs ? "CLI aranıyor":externalCLI.title+" bulunamadı"
            }
            if directAgentMode || !version.isEmpty {return "Profil kayıtlı"}
        }
        if !local && version.isEmpty {return updates.unverified ? "Uyum testi gerekli":"CLI bulunamadı"}
        if usesLMStudio {
            if checking && !serverUp {return "Bağlanıyor…"}
            if !serverUp {return "Sunucuya ulaşılamıyor"}
            return ready ? "Bağlı" : "Sohbet modeli bekleniyor"
        }
        return key ? "Anahtar kayıtlı" : "Giriş gerekiyor"
    }
    var helper: String {
        if isUnsloth {
            if settingUpUnsloth {return "Açılan pencerede Unsloth bağlantısını tamamla."}
            if !unslothIssue.isEmpty {return unslothIssue}
            if unslothProfile == nil {return "Unsloth Studio adresini ve API anahtarını ayrı pencerede gir, ardından yüklü modeli seç."}
            if unslothChanged {return "Unsloth adresi veya modeli değişti. Eski konuşma bu sunucuya gönderilmez."}
            if externalCLI != nil && externalVersion == nil {return "Çalışma modu menüsünden CLI kurulumunu yenile veya başka bir mod seç."}
            if nativeAgentMode && (externalCLI != nil || !version.isEmpty) {
                if teamSettings.mode == .solo {return "Yalnızca ana ajan çalışır. Dosya ve terminal için onay ayarların geçerlidir."}
                if thread.root == nil {return nativeAgentTitle+" iki salt okunur uzmana danışabilir. Dosya ve terminal için klasör seç."}
                if autoApprovalEnabled {return "Kontrolcü uygun dosya ve test önerilerini denetler. "+terminalPolicy}
                return nativeAgentTitle+" dosya değişikliklerinde onayını bekler. "+terminalPolicy
            }
            if directAgentMode {
                return thread.root == nil ? "Ana ajan iki yardımcıyı paralel çağırabilir. Dosya ve terminal işlemleri için klasör seç." :
                    "Yardımcılar yalnızca okur. Dosya değişiklikleri için onayın gerekir. "+terminalPolicy
            }
            if !version.isEmpty {return "EVREN CLI, Unsloth Studio’daki modeli salt okunur plan modunda kullanır. Bağlantıyı Ayarlar’dan test edebilirsin."}
        }
        if !local && updates.unverified {return "Kurulu EVREN CLI değişti. Ayarlar → Güncellemeler üzerinden uyumluluğu doğrula."}
        if !local && version.isEmpty {return "EVREN CLI kurulumu bulunamadı. Kurulumdan sonra bağlantıyı yenile."}
        if usesLMStudio {
            if !serverUp {return "LM Studio sunucusunu başlat veya bağlantı adresini kontrol et."}
            if !ready {return "Qwen’i LM Studio’ya eklediğinde burada görünecek."}
            if thread.mode == .evrenLocal {
                return "EVREN CLI, LM Studio modelini salt okunur plan modunda kullanır. Onaylı işlemler için Terminal’de evren-yerel çalıştır."
            }
            if agentMode {
                return thread.root == nil ? "Ana ajana bir görev ver. Dosya ve terminal için bir proje klasörü seç." : "Yardımcılar araştırır. Dosya değişikliklerinde onayını isterim. "+terminalPolicy
            }
            return onMac ? "Bu konuşma yalnızca Mac’inde işlenir." : "Mesajların \(thread.host) adresine gönderilir."
        }
        return key ? "EVREN sunucusu kullanılır. CLI yalnızca plan modunda çalışır." : "Terminal’de evren login çalıştırıp bağlantıyı yenile."
    }
    var consentTitle: String {
        if isUnsloth {return "Unsloth Studio’ya gönderilsin mi?"}
        return usesLMStudio ? "Yerel ağ sunucusuna gönderilsin mi?" : "EVREN API’ye gönderilsin mi?"
    }
    var consentText: String {
        let extra = sharesProfile ? " Profilindeki adın ve kişisel notların da gönderilir." : ""
        let memory = autoRecallActive ?
            " Qwen hafızası açık. Bu Mac’te BGE-M3 ile arama yapılabilir. Adın ve aynı proje, sunucu ve modeldeki ilgili eski konuşma parçaları da gönderilir." : ""
        let scope = canRememberUnsloth ? "\n\n" + consentScope + ". Gönderim izni yalnızca bu çalışma modu, sunucu, model ve paylaşım ayarları için geçerli." : ""
        let photos=draftImages.isEmpty ? "" : " Eklediğin görseller yalnızca bu görevde ana modele iletilir. Görsel dosyaları sohbet arşivine kaydedilmez."
        let tests=verifyPreview ? " Onaylanan görsel testlerde sağ panelin ilk ve son karesi aynı modele ve Muşmula denetimine iletilir.": ""
        let notes=keepsTaskNotes ? " Bu sohbetin eski mesajlarından kısa alıntılar ve devam isteklerinde görev notu da gönderilebilir." : ""
        let map=brainAccess == nil ? "" : " Proje Beyni ilgili dosya yollarını, adları, bağımlılıkları ve sürüm bilgisini kısa bir dizin olarak ekleyebilir. Özel proje notları eklenmez."
        let tools=agentMode ? " Ajan, uygun yerel aracı seçmek için araç adlarını ve açıklamalarını görebilir. Araçların kodu ve dosya yolları bu listeye eklenmez." : ""
        let discovery=agentMode && kitchen.automatic ? " Araç Mutfağı, görevden sonra bu modele süzülmüş anahtar sözcüklerle yerel araç önerisi sorabilir. Yerel sınamaları geçen yeni araçlar ve uyumlu iyileştirmeler bu Mac’e kaydedilir." : ""
        return connectionConsent + tools + discovery + photos + tests + extra + memory + notes + skillConsent + map + scope
    }
    private var connectionConsent: String {
        if isUnsloth {
            guard let target = thread.unsloth else {return "Önce Unsloth bağlantısını ayarla."}
            let transport = target.address.hasPrefix("http://")
                ? "HTTP bağlantısı şifresizdir. Ağ trafiğini görebilen kişiler API anahtarını ve içerikleri okuyabilir."
                : "Bağlantı HTTPS kullanır."
            if unslothAgentMode {
                let route = externalCLI.map { $0.title+" bu Mac’te ayrı bir ajan oturumunda isteği, konuşma bağlamını ve araç sonuçlarını işler. Kendi talimatlarını da modele iletir. Proje işlemleri ve onayları Yörünge yönetir. " } ?? (evrenAgentMode ? "EVREN CLI, varsa seçili projenin filtrelenmiş geçici metin kopyasını okur. " : "")
                let policy = autoApprovalEnabled
                    ? "Kontrolcü aynı modele ayrı isteklerle son konuşmayı, görevi, planı ve uygun işlem önerilerini gönderir. İsteği yeniden yazabilir."
                    : "Her dosya değişikliği için ayrıca onay istenir."
                return route + "İletiler, okunan dosyalar, yardımcı raporları ve komut çıktıları \(target.address) adresindeki \(target.model) modeline gönderilebilir. \(transport) Yardımcılar yalnızca okur. \(policy) \(terminalPolicy) Muşmula aynı modele güncel mesajı, işlem önerisini, bu sohbetin son kısmını, planı ve adımların durumunu ayrıca yorumlatabilir."
            }
            return "İletilerin ve okunan dosya içerikleri \(target.address) adresindeki \(target.model) modeline gönderilebilir. \(transport) Yalnızca güvendiğin sunucu ve ağda devam et. Dosyalar salt okunur."
        }
        if !usesLMStudio {
            return "Bu istek için internete bağlanılır. İletilerin ve seçtiğin klasörden okunan dosya içerikleri EVREN sunucularına gönderilebilir. API kredisi kullanılır. Yalnızca güvendiğin, paylaşılabilir projeleri kullan."
        }
        let access = agentMode ? "İletilerin, okunan dosyalar ve komut çıktıları" : "İletilerin ve okunan dosya içerikleri"
        let policy = agentMode ? "Dosya değişikliği için ayrıca onay istenir. "+terminalPolicy : "Bu modda dosyalar salt okunur."
        return "\(access) \(thread.host) adresindeki LM Studio’ya HTTP üzerinden şifrelenmeden gidebilir. \(policy)"
    }
    var canStart: Bool { thread.host == "127.0.0.1:1234" && !serverUp && FileManager.default.isExecutableFile(atPath:lms.path) }
    func activate() async {
        async let cliCheck: Void = checkCLI()
        await refreshUnsloth()
        if isFirstLaunch && !active && !thread.hasContent && thread.root == nil && thread.mode == .local && unslothProfile != nil {
            new(.unsloth)
        }
        isFirstLaunch = false
        if usesLMStudio {await refreshModels()}
        await cliCheck
        if isUnsloth || saved.contains(where:{$0.cli != nil}) {await refreshCLIs()}
        if nativeAgentMode && !readingFeatures && modelFeatures==nil {await refreshModelFeatures()}
    }
    func applyUnslothProfile(_ target:UnslothTarget?) {
        if unslothProfile != target {
            resetSkillSession()
            setAutoApproval(false);cancelTaskApproval()
            resetImages();featureID=UUID();readingFeatures=false;modelFeatures=nil
        }
        unslothProfile = target
        // Bind only an unconfigured, unused conversation. Never retarget history.
        if isUnsloth, thread.unsloth == nil, thread.messages.isEmpty, let target {
            thread.unsloth = target
            thread.model = target.model
        }
    }
    func refreshUnsloth(afterSetup:Bool = false) async {
        guard !settingUpUnsloth || afterSetup else {return}
        let id = UUID()
        unslothRefreshID = id
        guard let executable = Bundle.main.url(forAuxiliaryExecutable:"yorunge-unsloth") else {
            applyUnslothProfile(nil)
            unslothIssue = "Unsloth bağlantı aracı uygulamada bulunamadı."
            return
        }
        // 'status' is offline. Only the separate setup process accepts credentials.
        let output = await Child.info(executable,["status"],capture:.stdout)
        guard id == unslothRefreshID else {return}
        do {
            applyUnslothProfile(try UnslothTarget.parse(output))
            unslothIssue = ""
        } catch {
            applyUnslothProfile(nil)
            unslothIssue = error.localizedDescription
        }
    }
    func setupUnsloth() {
        guard !active, !settingUpUnsloth else {return}
        guard let executable = Bundle.main.url(forAuxiliaryExecutable:"yorunge-unsloth") else {
            unslothIssue = "Unsloth bağlantı aracı uygulamada bulunamadı."
            return
        }
        unslothRefreshID = UUID()
        settingUpUnsloth = true
        Task {
            defer {settingUpUnsloth = false}
            let result = await Child.setupUnsloth(executable)
            await refreshUnsloth(afterSetup:true)
            switch result {
            case .saved:
                if unslothProfile == nil && unslothIssue.isEmpty {
                    unslothIssue = "Unsloth kaydı doğrulanamadı. Anahtar Zinciri erişimini kontrol edip yeniden dene."
                }
            case .cancelled:
                return
            case .failed:
                unslothIssue = "Unsloth kurulumu tamamlanamadı. Bağlantı ayarlarından tekrar dene."
            }
        }
    }
    // The setup helper checks the exact saved target and keeps the key out of the GUI.
    func verifyUnsloth(_ target:UnslothTarget) async throws {
        guard target == unslothProfile, !settingUpUnsloth,
              let executable = Bundle.main.url(forAuxiliaryExecutable:"yorunge-unsloth")
        else {throw Problem("Önce Unsloth bağlantısını kaydet.")}
        let output = await Child.info(executable,["models",target.address,target.model],capture:.stdout)
        struct Catalog:Decodable {
            struct Model:Decodable {let id:String}
            let data:[Model]
        }
        guard target == unslothProfile, !settingUpUnsloth,
              let catalog = try? JSONDecoder().decode(Catalog.self,from:Data(output.utf8)),
              catalog.data.contains(where:{$0.id == target.model})
        else {throw Problem("Model doğrulanamadı. Sunucuyu, yüklü modeli ve anahtarı kontrol et.")}
    }
    func cliHelper(_ args:[String]) async -> CLIReport {
        let failed=CLIReport(ok:false,error:"Güncelleme aracı çalıştırılamadı. Python 3 kurulumunu kontrol et.")
        guard let script=Bundle.main.url(forResource:"evren_update",withExtension:"py") else {return failed}
        let data=await Child.info(URL(fileURLWithPath:"/usr/bin/python3"),["-I","-B",script.path]+args,capture:.stdout)
        return (try? JSONDecoder().decode(CLIReport.self,from:Data(data.utf8))) ?? failed
    }
    func checkCLI(discoverCloud:Bool=false) async {
        guard !updates.blocking else {return}
        let id=UUID()
        cliCheckID=id
        let report=await cliHelper(["status"])
        guard id==cliCheckID, !updates.blocking else {return}
        if report.fingerprint != updates.installed?.fingerprint {key=false;remoteModels=[]}
        updates.observe(report)
        version=updates.current
        guard !version.isEmpty else {key = false;remoteModels=[];return}
        guard discoverCloud,!active else {return}
        let doctor = await Child.info(cli,["doctor"])
        let listing = await Child.info(cli,["models"])
        guard id==cliCheckID, !updates.blocking else {return}
        key = doctor.components(separatedBy:.newlines).contains { $0.contains("anahtar") && $0.contains("✔") }
        remoteModels = listing.components(separatedBy:.newlines).compactMap { line -> String? in
            guard line.contains("bağlam") else {return nil}
            return line.replacingOccurrences(of:"●",with:"").split(whereSeparator:{$0.isWhitespace}).first.map(String.init)
        }
        if thread.mode == .evren && thread.model.isEmpty { thread.model = remoteModels.first ?? "" }
    }
    func refreshModels() async {
        let id = UUID()
        refreshID = id; checking = true
        let address = thread.host
        defer {if id == refreshID {checking=false}}
        do {
            let list = try await Endpoint(address).models()
            guard id == refreshID, address == thread.host else {return}
            serverUp = true; localModels = list; checkIssue = ""
            if usesLMStudio && !active && !list.contains(thread.model) && (thread.model.isEmpty || thread.messages.isEmpty) {
                thread.model = list.first ?? ""
            }
        } catch {
            guard id == refreshID else {return}
            serverUp=false; localModels=[]
            checkIssue = (error as? Problem)?.errorDescription ?? "LM Studio bağlantısını ve portu kontrol et."
        }
    }
    func startServer() {
        guard !startBusy, canStart else {return}
        startBusy=true
        Task {
            _ = await Child.info(lms,["server","start","--bind","127.0.0.1","--port","1234"])
            await refreshModels()
            startBusy=false
        }
    }
    private func archive() {
        if thread.hasContent {
            saved.removeAll { $0.id == thread.id }
            saved.insert(thread,at:0)
        }
        approved = nil
    }
    func new(_ mode: Engine? = nil, archiving:Bool = true) {
        guard !active else {return}
        isFirstLaunch = false
        if archiving {archive()} else {approved = nil}
        let m = mode ?? thread.mode
        let target = m == .unsloth ? unslothProfile : nil
        let model: String
        switch m {
        case .unsloth: model = target?.model ?? ""
        case .evren: model = thread.mode == .evren && remoteModels.contains(thread.model) ? thread.model : remoteModels.first ?? ""
        case .local, .evrenLocal: model = usesLMStudio && localModels.contains(thread.model) ? thread.model : localModels.first ?? ""
        }
        let different = thread.host != lastHost
        let shouldRefresh = different || (!usesLMStudio && m.usesLMStudio && !serverUp)
        let keepAgent = thread.agent
        // A direct comparison is scoped to its chat. Keep an explicit read-only
        // preference when starting another conversation from plan mode.
        let taskMode = m == .unsloth && isUnsloth ? thread.unslothAgent:nil
        let selectedCLI = m == .unsloth && thread.unsloth==target ? externalCLI:nil
        thread = ThreadData(mode:m,host:lastHost,model:model,unsloth:target,agent:keepAgent,unslothAgent:taskMode,cli:selectedCLI)
        if different {
            refreshID=UUID(); checking=false; checkIssue=""
            serverUp=false; localModels=[]
            if m.usesLMStudio {thread.model=""}
        }
        if shouldRefresh && m.usesLMStudio {Task {await refreshModels()}}
        note = ""
    }
    func change(_ mode: Engine) {
        if thread.mode != mode {new(mode)}
    }
    func select(_ item: ThreadData) {
        guard !active, item.id != thread.id else {return}
        saved.removeAll { $0.id == item.id }
        archive()
        let oldHost = thread.host
        thread = item
        revealProject(item.projectID)
        if !usesLMStudio {thread.host=lastHost}
        note = ""
        if thread.host != oldHost {refreshID=UUID(); checking=false; checkIssue=""; serverUp = false; localModels = []}
        if usesLMStudio && !serverUp {Task {await refreshModels()}}
    }
    // Validate the selected provider first. Never redirect an existing conversation.
    func applyConnection(_ mode:Engine,address:String,model:String) throws {
        guard !active, !settingUpUnsloth else {throw Problem("Devam eden işlem tamamlanınca tekrar dene.")}
        if mode == .unsloth {
            guard let target = unslothProfile else {throw Problem("Önce Unsloth’u bağla.")}
            if !isUnsloth || thread.unsloth != target || thread.model != target.model {new(mode)}
            return
        }
        guard !model.hasPrefix("-"), model.rangeOfCharacter(from:.controlCharacters) == nil
        else {throw Problem("Geçerli bir sohbet modeli seç.")}
        let host = mode.usesLMStudio ? String(try Endpoint(address).url.absoluteString.dropFirst(7)) : lastHost
        guard thread.mode != mode || thread.model != model || (mode.usesLMStudio && host != thread.host) else {return}
        if mode.usesLMStudio && host != lastHost {
            lastHost = host
            UserDefaults.standard.set(host,forKey:"lmAddress")
        }
        let needsRefresh = mode.usesLMStudio && (host != thread.host || (!usesLMStudio && !serverUp))
        new(mode)
        if !model.isEmpty {thread.model = model}
        if mode.usesLMStudio && !needsRefresh && (!serverUp || !localModels.contains(thread.model)) {
            Task {await refreshModels()}
        }
    }
    func folder(_ url:URL?) {
        guard !active else {return}
        let group = projectForFolder(url)
        if !thread.messages.isEmpty {
            let previous = thread
            thread.draft = ""
            archive()
            thread = ThreadData(mode:previous.mode,host:previous.host,model:previous.model,unsloth:previous.unsloth,agent:previous.agent,draft:previous.draft,unslothAgent:previous.mode == .unsloth ? previous.prefersUnslothAgent:nil,directAgent:previous.directAgent,cli:previous.cli)
        }
        thread.root = url
        thread.projectID = group
        thread.modified = Date()
        approved = nil
    }
    func pickFolder() {
        let picker = NSOpenPanel()
        picker.title = "Güvendiğin bir proje klasörünü seç"
        picker.prompt = "Klasörü seç"
        picker.canChooseFiles = false; picker.canChooseDirectories = true; picker.allowsMultipleSelection = false
        if picker.runModal() == .OK, let u = picker.url {
            let p = u.resolvingSymlinksInPath().standardizedFileURL
            guard p.path != "/",p.path != NSHomeDirectory() else {note = "Lütfen yalnızca projenin kendi klasörünü seç.";return}
            folder(p)
        }
    }
    func decide(_ item: ActionReview, allow:Bool) {
        guard item == review else {return}
        let grant = allow ? selectedGrant(for:item.id) : nil
        if taskApproval != nil {cancelTaskApproval()}
        if respond(item,allow:allow,automatic:false),let grant {taskApproval=grant}
    }
    @discardableResult private func respond(_ item:ActionReview,allow:Bool,automatic:Bool)->Bool {
        guard active,let child=current,agentMode,item.root==thread.root?.path else {return false}
        let safe=automatic && item.shell
        guard !safe || (allow && item.safeDigest != nil && safeTerminalEnabled) else {return false}
        review=nil
        clearAdvice()
        reviewReason=""
        pendingUndo=nil
        if allow, !item.shell, let digest=item.undoDigest, let root=thread.root,
           let run=thread.messages.last?.runs.last(where:{$0.name==item.name && $0.status=="approval"}) {
            do {
                pendingUndo=(run.id,try undoStore.prepare(root:root,path:item.path,name:item.name,digest:digest))
            } catch {
                // Fail closed if the reviewed bytes can no longer be checkpointed.
                do {
                    try child.decide(id:item.id,allow:false)
                    capture?.decision(allowed:false)
                } catch {stop()}
                note="Geri alma kopyası doğrulanamadı. Dosya işlemi reddedildi."
                return false
            }
        }
        if allow,!safe,!recordingRevision {
            recordingRevision=true
            recordRevision(.before)
        }
        phase=allow ? "Uygulanıyor" : "Reddedildi"
        do {try child.decide(id:item.id,allow:allow,autoDigest:automatic && !safe ? item.undoDigest:nil,
                             safeDigest:safe ? item.safeDigest:nil)}
        catch {stop(); note="Karar iletilemedi. İşlem durduruldu.";return false}
        capture?.decision(allowed:allow,automatic:automatic)
        return true
    }
    func recoverRequest(_ postID:UUID) {
        guard !active, !showConsent, !importingImages, draftImages.isEmpty, thread.draft.isEmpty, thread.messages.count >= 2,
              let last=thread.messages.last, last.id == postID, last.ready, !last.user, !last.problem.isEmpty else {return}
        let previous=thread.messages[thread.messages.count-2]
        guard previous.user else {return}
        thread.draft=previous.body
        if let count=previous.imageCount,count>0 {
            let originals=images(for:previous.id)
            if imageEnabled,originals.count==count {draftImages=originals}
            else {note="Bu istekte görsel vardı. Göndermeden önce tekrar ekle."}
        }
        composerFocus=UUID()
    }
    func send(confirm:Bool = false, remember:Bool = false) {
        // Match only the user's live draft, before consent, readiness checks,
        // prompt rewriting, embeddings, memory, planning or model execution.
        if let request=pendingTool {
            guard draftImages.isEmpty else {note="Yerel aracı açmak için önce ekli görselleri kaldır.";return}
            if case .catalog(let warning)=request.destination,!warning.isEmpty {
                note=warning
            } else {
                note=""
                thread.draft=""
            }
            toolAgent.record(request,reason:"Doğrudan eşleşme")
            toolRequest=request
            return
        }
        guard !active, !updates.blocking, undoReview==nil,!showTimeMachine,brainRequest==nil else {return}
        guard !importingImages else {note="Görseller hazırlanıyor.";return}
        guard draftImages.isEmpty || imageEnabled else {note="Ekli görseller bu modele gönderilemiyor.";return}
        let prompt = currentPrompt
        guard !prompt.isEmpty else {return}
        rankedTools=[]
        if agentMode,draftImages.isEmpty,!verifyPreview,toolAgent.canRank(prompt) {
            kitchen.prioritizeMain()
            let ticket=UUID(),target=destination
            retrievalID=ticket
            active=true
            phase="Araç Ajanı eşleştiriyor"
            note=""
            retrieval=Task { [weak self,toolAgent,localTools] in
                let ranking=await toolAgent.rank(prompt,tools:localTools)
                guard let self,!Task.isCancelled,self.retrievalID==ticket else {return}
                self.retrieval=nil
                self.retrievalID=nil
                self.active=false
                self.phase=""
                guard self.destination==target,self.currentPrompt==prompt,self.draftImages.isEmpty,
                      self.localTools.items==localTools.items,!self.importingImages,!self.verifyPreview,
                      !self.updates.blocking,self.undoReview==nil,!self.showTimeMachine,self.brainRequest==nil
                else {self.note="İstek veya araçlar değişti. Mesaj gönderilmedi.";return}
                if let request=ToolAgent.direct(prompt,ranking:ranking,tools:localTools) {
                    toolAgent.record(request,reason:"BGE-M3 ve komut kalıbı")
                    self.thread.draft=""
                    self.toolRequest=request
                    return
                }
                self.rankedTools=ranking.ids
                self.sendToModel(prompt,confirm:confirm,remember:remember)
            }
            return
        }
        sendToModel(prompt,confirm:confirm,remember:remember)
    }
    private func sendToModel(_ prompt:String,confirm:Bool,remember:Bool) {
        if unslothChanged {note="Unsloth profili değişti. Yeni bir sohbet başlat.";return}
        if let externalCLI,cliVersions[externalCLI]==nil {note=helper;return}
        guard ready else {settingsPage = !local && !directAgentMode && externalCLI==nil && updates.unverified ? .updates : .connections;return}
        guard prompt.utf8.count <= 64000 else {note="İleti 64 KB sınırını aşıyor.";return}
        let target=destination
        if needsConsent && !confirm {showConsent=true;return}
        if confirm {
            if remember && canRememberUnsloth {rememberUnsloth()}
            else if thread.mode != .evren {approved=target}
        }
        kitchen.prioritizeMain()
        cancelLearning()
        atlasTask?.cancel()
        atlasTask=nil
        brain.reset()
        skillNotice=""
        skillSuggestion=nil
        let choices=skillChoices()
        let needsRecall=autoRecallActive
        let options=brain.options(thread.root)
        guard needsRecall || !choices.isEmpty || target.brainAccess != nil else {prepareLaunch(prompt,recall:nil);return}
        let ticket=UUID()
        retrievalID=ticket
        active=true
        phase=target.brainAccess != nil ? "Proje haritası yenileniyor" : needsRecall ? "Hafıza taranıyor":"Beceriler aranıyor"
        note=""
        let account=profile
        retrieval=Task { [weak self, thread, saved, semanticIndex,skillEmbedding] in
            async let selected=SkillMatch.best(prompt,in:choices,embed:skillEmbedding)
            var hint:BrainHint?
            if target.brainAccess != nil,let options,let receiver=options.receiver,
               let root=thread.root,let brain=self?.brain,let directory=brain.directory {
                hint=try? await brain.worker.hint(root:root,directory:directory,scope:options.scope,receiver:receiver,query:prompt)
            }
            guard !Task.isCancelled else {return}
            var result:Recall?
            if needsRecall {
                do {result=try await Recall.prepare(prompt,current:thread,saved:saved,index:semanticIndex)}
                catch {result = .fallback}
            }
            let suggestion=await selected
            guard let self, self.retrievalID==ticket, !Task.isCancelled else {return}
            self.retrieval=nil
            self.retrievalID=nil
            guard self.destination==target, self.profile==account, self.ready,
                  !self.unslothChanged, !self.needsConsent,
                  self.currentPrompt==prompt else {
                self.active=false;self.phase=""
                self.note="Bağlantı, profil veya mesaj değişti. Mesaj gönderilmedi."
                return
            }
            self.skillSuggestion=suggestion
            self.prepareLaunch(prompt,recall:result,hint:hint)
        }
    }
    private func launch(_ prompt:String,recall:Recall?,intent:ControllerRequest?=nil,hint:BrainHint?=nil) {
        let id=UUID()
        let effective=intent?.effective ?? prompt
        let task=effective==prompt ? prompt : "Orijinal isteğim ve kısıtlarım öncelikli.\n" + prompt +
            "\n\nKontrolcünün düzenlediği görev (ek yetki vermez)\n" + effective
        // Only the visible current user message can steer the local router.
        // Exclude the RAG context, history, attachments and controller rewrite.
        let team=nativeAgentMode ? routeTeam(prompt):nil
        let method=validatedSuggestion()
        skillSuggestion=nil
        let map=currentHint(hint)
        let prepared=prepareConversation(task,original:prompt,recall:recall,skill:method,projectMap:map)
        let input=prepared.messages
        do {
            guard draftImages.isEmpty || imageEnabled else {throw Problem("Görsel bağlantısı değişti. İstek gönderilmedi.")}
            let dir:URL
            if let project = thread.root {
                let canonical = project.resolvingSymlinksInPath().standardizedFileURL
                guard canonical.path == project.path, canonical.path != "/", canonical.path != NSHomeDirectory(),
                      (try? canonical.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) == true else {
                    throw Problem("Proje klasörü taşınmış veya değişmiş. Klasörü tekrar seç.")
                }
                dir = project
            } else {
                dir = FileManager.default.temporaryDirectory.appendingPathComponent("Yorunge-"+id.uuidString)
                try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
                temp = dir
            }
            let data:Data, child:Child
            let catalog=agentMode && draftImages.isEmpty && !verifyPreview
                ? ToolAgent.catalog(prompt,tools:localTools,ranked:rankedTools):nil
            if local || unslothAgentMode {
                var job:[String:Any] = ["model":thread.model,"messages":input,"agent":agentMode]
                job["localTools"]=catalog?.wire
                if unslothAgentMode {
                    guard let target=thread.unsloth,target==unslothProfile,target.model==thread.model else {
                        throw Problem("Unsloth profili değişti. Yeni bir sohbet başlat.")
                    }
                    job["provider"]="unsloth"
                    job["server"]=target.address
                } else {job["server"]=thread.host}
                if let root = thread.root { job["root"]=root.path }
                if nativeAgentMode {
                    if thread.root != nil {job["workspaceTools"]=true}
                    try configureAgentJob(&job,team:team)
                }
                if let externalCLI {
                    guard let v=cliVersions[externalCLI] else {throw Problem("Seçtiğin CLI bulunamadı. Çalışma modunu yenile.")}
                    job["cli"]=externalCLI.rawValue
                    job["cliVersion"]=v
                }
                data = try JSONSerialization.data(withJSONObject:job)
                if externalCLI != nil {
                    guard let launcher=Bundle.main.url(forResource:"cli_bridge",withExtension:"py"),let target=thread.unsloth else {
                        throw Problem("Yerel CLI bağlantı dosyası bulunamadı.")
                    }
                    child=Child(executable:URL(fileURLWithPath:"/usr/bin/python3"),
                                args:["-I","-B",launcher.path,"--interactive"],dir:FileManager.default.temporaryDirectory,
                                relay:.unsloth(target.address))
                } else if evrenAgentMode {
                    guard let launcher = Bundle.main.url(forResource:"evren_agent",withExtension:"py"),
                          let target = thread.unsloth, !version.isEmpty else {throw Problem("EVREN ajanı bulunamadı.")}
                    child=Child(executable:URL(fileURLWithPath:"/usr/bin/python3"),
                                args:["-I","-B",launcher.path,"--interactive"],dir:FileManager.default.temporaryDirectory,
                                relay:.unsloth(target.address))
                } else {
                    guard let exec = Bundle.main.url(forAuxiliaryExecutable:"yorunge-local") else { throw Problem("Yerel yardımcı uygulama bulunamadı.") }
                    child = Child(executable:exec,args:["--interactive"],dir:dir)
                }
            } else {
                let transcript = input.map { ($0["role"] == "user" ? "Kullanıcı" : "Asistan") + "\n" + ($0["content"] ?? "") }.joined(separator:"\n\n")
                data = Data(transcript.utf8)
                let args = ["--mode","plan","--no-session","--max-turns","8","--output-format","stream-json","-m",thread.model,"-C",dir.path]
                if thread.mode == .evrenLocal || isUnsloth {
                    guard FileManager.default.isExecutableFile(atPath:"/usr/bin/python3") else {
                        throw Problem("Yerel EVREN CLI için Python 3 gerekli. Apple Command Line Tools kurulumunu kontrol et.")
                    }
                    guard let launcher = Bundle.main.url(forResource:"evren-yerel",withExtension:"py") else {
                        throw Problem("EVREN CLI yerel bağlantı dosyası uygulamada bulunamadı.")
                    }
                    guard !thread.model.hasPrefix("-"), thread.model.rangeOfCharacter(from:.controlCharacters) == nil else {
                        throw Problem("Seçilen model adı geçersiz.")
                    }
                    let relay: Child.Relay
                    var launch = ["-I","-B",launcher.path]
                    if isUnsloth {
                        guard let target = thread.unsloth, target == unslothProfile, target.model == thread.model else {
                            throw Problem("Unsloth profili değişti. Yeni bir sohbet başlat.")
                        }
                        launch.append("unsloth")
                        relay = .unsloth(target.address)
                    } else {
                        _ = try Endpoint(thread.host)
                        relay = .lmStudio(thread.host,thread.model)
                    }
                    child = Child(executable:URL(fileURLWithPath:"/usr/bin/python3"),
                                  args:launch + args,dir:dir,relay:relay)
                } else {
                    child = Child(executable:cli,args:args,dir:dir)
                }
            }
            let anchor=safeTerminalAccess ? (try? ProjectTools.openRoot(dir)):nil
            let handle=anchor.map {FileHandle(fileDescriptor:$0,closeOnDealloc:true)}
            try child.start(data:data,line:{ [weak self] line in
                DispatchQueue.main.async {self?.consume(id,line)}
            },done:{[weak self] status in
                DispatchQueue.main.async {self?.end(id,code:status)}
            })
            if let handle {terminalScope=(destination,thread.projectID,handle)}
            offeredTools=catalog
            discoveryScope=catalog != nil && kitchen.automatic ? destination:nil
            selectedTool=nil
            capture=performance.enabled ? PerformanceCapture(route:PerformanceRoute(self),generation:performance.generation):nil
            seenTests.removeAll()
            visualChecks=0
            visualRequested=verifyPreview
            verifyPreview=false
            visualScope=nil
            lastVisualPage=nil
            playEvidence=nil
            editedPages.removeAll()
            seenDecisions.removeAll()
            currentIntent=intent
            resumingTask=prepared.resumed != nil
            evrenTurn=0;modelPulse=nil
            requestID=id; current=child;active=true;phase=externalCLI.map{$0.title+" hazırlanıyor"} ?? (evrenAgentMode ? "EVREN hazırlanıyor":"Yanıt bekleniyor");success=false;err="";begun=Date();note=""
            if isUnsloth {thread.unslothAgent=unslothAgentMode}
            thread.draft=""
            thread.modified = begun
            let post=Post(user:true,body:prompt,ready:true,imageCount:draftImages.isEmpty ? nil:draftImages.count)
            if !draftImages.isEmpty {
                recentImages.append((post.id,draftImages))
                if recentImages.count>4 {recentImages.removeFirst()}
                draftImages=[]
            }
            thread.messages.append(post)
            var runs=recall.map {[$0.activity(name:profile.name)]} ?? []
            if brainAccess != nil {
                runs.append(Activity(id:UUID().uuidString,name:"brain",
                    label:map==nil ? "Proje Beyni · Dizin eklenmedi":"Proje Beyni · İlgili dosya dizini eklendi",
                    detail:map ?? "Güncel veya uygun harita alınamadı. Önbellekteki eski bilgiler kullanılmadı.",status:"done"))
            }
            runs += prepared.activities
            if let method {
                runs.append(method.activity)
                skills.used(method)
            }
            lastSkillSample=nil
            skillRun=makeSkillRun(using:method)
            if intent != nil {
                runs.append(Activity(id:UUID().uuidString,name:"controller",
                    label:effective==prompt ? "Kontrolcü · İstek doğrulandı":"Kontrolcü · İstek düzenlendi",
                    detail:effective,status:"done"))
            }
            let requested = visualRequest != .text && visualRequest.instruction(for:prompt) != nil
            thread.messages.append(Post(user:false,body:"",model:thread.model,runs:runs,visualRequested:requested ? true:nil,
                team:team,thinking:nativeAgentMode && modelFeatures?.reasoning != false ? thinkingMode:nil,cli:externalCLI))
            visualRequest = .automatic
        } catch {active=false;phase="";note=error.localizedDescription;tidy()}
    }
    // Publish the first token immediately. Coalesce subsequent deltas so a
    // fast model does not trigger a full Markdown layout for every token.
    private func append(_ text:String, to i:Int, request id:UUID) {
        capture?.visible(text)
        if phase != "Yazıyor" {phase="Yazıyor"}
        if thread.messages[i].first == nil {
            thread.messages[i].first=Date().timeIntervalSince(begun)
            thread.messages[i].body += text
            return
        }
        bufferedText += text
        guard paint == nil else {return}
        paint = Task { [weak self] in
            do {try await Task.sleep(for:.milliseconds(32))} catch {return}
            guard let self, self.requestID == id else {return}
            self.drainText(i)
        }
    }
    private func drainText(_ i:Int) {
        paint?.cancel()
        paint=nil
        if !bufferedText.isEmpty {
            thread.messages[i].body += bufferedText
            bufferedText = ""
        }
    }
    private func consume(_ id:UUID, _ line:String) {
        guard id == requestID, let i=thread.messages.indices.last else {return}
        guard let event = try? JSONSerialization.jsonObject(with:Data(line.utf8)) as? [String:Any], let kind=event["type"] as? String else {
            if (thread.mode == .evrenLocal || isUnsloth) && line.hasPrefix("EVREN Yerel · ") {
                err = String(line.prefix(500))
            } else if !isUnsloth && (line.localizedCaseInsensitiveContains("hata") || line.localizedCaseInsensitiveContains("error")) {
                err = String(line.prefix(350))
            }
            return
        }
        switch kind {
        case "local_tool":
            guard agentMode,!needsConsent,!unslothChanged,selectedTool==nil,!success,
                  review==nil,invitation==nil,!testing,evrenTurn<=1,
                  let selection=offeredTools?.selection(event,current:localTools) else {
                stop();note="Yerel araç seçimi doğrulanamadı.";return
            }
            selectedTool=selection
            phase="Yerel araç hazırlanıyor"
        case "plan":
            guard nativeAgentMode,thread.root != nil,
                  let plan=try? JSONDecoder().decode(AgentPlan.self,from:Data(line.utf8)),plan.valid else {return}
            thread.messages[i].plan=plan
        case "preview_test":
            guard nativeAgentMode,review==nil,invitation==nil,!testing,controllerID==nil,
                  let request=try? JSONDecoder().decode(TestInvitation.self,from:Data(line.utf8)),
                  UUID(uuidString:request.id) != nil,request.root==thread.root?.path,
                  PreviewFiles.mimeType(for:request.test.path)=="text/html",
                  let j=thread.messages[i].runs.lastIndex(where:{$0.name=="test_preview" && $0.status=="running"}),
                  seenTests.insert(request.id).inserted else {
                stop();note="Test isteği doğrulanamadı. Görev durduruldu.";return
            }
            if request.test.visual {
                guard canPlayTest,visualChecks<3 else {
                    sendTestResult(request,status:"denied",count:0)
                    note="Görsel test kullanılamıyor veya bu görevde üç denemeye ulaşıldı."
                    return
                }
                visualChecks += 1
                thread.messages[i].runs[j].visualTest=true
                thread.messages[i].runs[j].label="Oyun testi · " + request.test.path
            }
            thread.messages[i].runs[j].status="approval"
            thread.messages[i].runs[j].detail=request.test.steps.map(\.title).joined(separator:"\n")
            assess(.test(request),post:i,run:j)
        case "cli_status":
            guard nativeAgentMode else {return}
            let issue=event["issue"] as? Bool == true
            var message=event["detail"] as? String
            if let cli=externalCLI, event["cli"] != nil || event["version"] != nil {
                guard event["cli"] as? String == cli.rawValue, let v=externalVersion,
                      event["version"] as? String == v else {return}
                if message==nil && !issue {
                    message="Unsloth · "+thread.model+"\nAjan kendi CLI oturumunda çalışıyor. Proje araçlarını ve onayları Yörünge yönetiyor."
                }
            }
            guard let message,!message.isEmpty else {return}
            let label=nativeAgentTitle+(issue ? " · Uyarı":" "+(externalVersion ?? version))
            thread.messages[i].runs.append(Activity(id:UUID().uuidString,name:"cli",
                label:label,detail:String(message.prefix(600)),status:issue ? "failed":"done"))
        case "request":
            capture?.request()
            guard review == nil,invitation==nil,!testing else {return}
            if nativeAgentMode {
                evrenTurn=max(1,event["turn"] as? Int ?? 1)
                modelPulse=Date()
            }
            phase="Yanıt bekleniyor"
        case "context_compacted":
            guard compactionEnabled,let before=event["before"] as? Int,let after=event["after"] as? Int,
                  let groups=event["groups"] as? Int,(1...512).contains(groups),
                  (1...100_000_000).contains(before), (0..<before).contains(after) else {return}
            capture?.compact()
            // One line for the latest upstream request. Never add token
            // savings across rounds with overlapping past tool results.
            let row=Activity(id:"compact-tools",name:"compact",label:"Araç geçmişi · \(groups) grup kısaltıldı",
                             detail:"Son sıkıştırmada yaklaşık \(before) → \(after) girdi tokenı. Kaynak dosyalar değişmedi.",status:"done")
            if let j=thread.messages[i].runs.firstIndex(where:{$0.id==row.id && $0.name=="compact"}) {
                thread.messages[i].runs[j]=row
            } else {thread.messages[i].runs.append(row)}
        case "context_usage":
            guard nativeAgentMode,!thread.messages[i].user,let usage=TokenUse.parse(Data(line.utf8),capacity:modelFeatures?.contextLength) else {return}
            thread.messages[i].contextUsage=usage
        case "progress":
            guard nativeAgentMode,review == nil,invitation==nil,!testing,let stage=event["stage"] as? String,
                  !thread.messages[i].runs.contains(where:{$0.requiresDecision && ["approval","running"].contains($0.status)}) else {return}
            if event["helper"] as? Bool == true {
                phase=thread.messages[i].runs.contains(where:{$0.reviewOf != nil && $0.status=="running"})
                    ? "Karşılıklı inceleme":"Yardımcılar çalışıyor"
            } else {
                switch stage {
                case "waiting":phase="Model bekleniyor"
                case "reasoning":phase="Düşünüyor"
                case "tool":phase="Araç çağrısı hazırlanıyor"
                case "writing":phase="Yazıyor"
                case "finishing":phase=nativeAgentTitle+" işliyor"
                default:return
                }
            }
            modelPulse = stage == "finishing" ? nil : Date()
        case "thinking": phase="Düşünüyor"
        case "text":
            if let text = (event["text"] ?? event["delta"] ?? event["content"]) as? String, !text.isEmpty {
                append(text,to:i,request:id)
            }
        case "agent_start":
            guard agentMode, let key=event["id"] as? String, let task=event["task"] as? String else {return}
            let target=event["reviewOf"] as? String
            guard event["reviewOf"] == nil || (target != nil && nativeAgentMode && teamSettings.peerReview) else {return}
            thread.messages[i].startHelper(key:key,title:task,roleID:event["specialist"] as? String,reviewOf:target)
            if let root=thread.root,thread.messages[i].runs.first(where:\.helper)?.id==key,atlasTask==nil {
                loadAtlas(root:root,postID:thread.messages[i].id,helper:key)
            }
            phase=target != nil ? "Karşılıklı inceleme":nativeAgentMode ? "Uzmanlar çalışıyor":"Yardımcılar çalışıyor"
        case "peer_review":
            guard nativeAgentMode,teamSettings.peerReview,thread.messages[i].team?.allowsPeerReview==true,
                  let raw=event["stage"] as? String,let stage=PeerReviewStage(rawValue:raw) else {return}
            thread.messages[i].peerReview=stage
        case "agent_tool", "agent_tool_end", "agent_end":
            guard agentMode,let key=event["id"] as? String else {return}
            if kind=="agent_tool",capture != nil,let name=event["name"] as? String,
               let run=thread.messages[i].runs.firstIndex(where:{$0.helper && $0.id==key && $0.status=="running"}) {
                capture?.helperTool(name,run:run)
            }
            thread.messages[i].updateHelper(key:key,event:event,ended:kind=="agent_end")
        case "tool_start":
            modelPulse=nil
            let name = (event["name"] ?? event["tool"]) as? String ?? "Araç"
            let summary = event["summary"] as? String ?? ""
            let path = event["path"] as? String ?? (summary.hasPrefix(name + ": ") ? String(summary.dropFirst(name.count + 2)) : summary)
            let label = Activity.title(name) + (path.isEmpty ? "" : " · " + path)
            thread.messages[i].runs.append(Activity(id:UUID().uuidString,name:name,label:label))
            phase=Activity.title(name)
        case "approval":
            guard agentMode, review == nil,invitation==nil,!testing,controllerID==nil,
                  let proposed = try? JSONDecoder().decode(ActionReview.self,from:Data(line.utf8)),
                  UUID(uuidString:proposed.id) != nil, seenDecisions.insert(proposed.id).inserted, !proposed.preview.isEmpty,
                  proposed.root == thread.root?.path,
                  let j=thread.messages[i].runs.lastIndex(where:{$0.requiresDecision && $0.status=="running" && $0.name==proposed.name}) else {
                stop();note="İşlem doğrulanamadı. Görev durduruldu.";return
            }
            thread.messages[i].runs[j].relativePath=proposed.path
            thread.messages[i].runs[j].status="approval"
            thread.messages[i].runs[j].detail=proposed.preview
            assess(.file(proposed),post:i,run:j)
        case "executing":
            if let name=event["name"] as? String,
               let j=thread.messages[i].runs.lastIndex(where:{$0.requiresDecision && $0.status=="approval" && $0.name==name}) {
                thread.messages[i].runs[j].status="running"
                phase=thread.messages[i].runs[j].name == "run_command" ? "Komut çalışıyor" : "Dosya kaydediliyor"
            }
        case "tool_end":
            if nativeAgentMode && review == nil {phase=nativeAgentTitle+" işliyor"}
            let toolName = event["name"] as? String
            if let j=thread.messages[i].runs.firstIndex(where:{
                ($0.status == "running" || $0.status == "approval") && !$0.helper && (toolName == nil || $0.name == toolName)
            }) {
                var run=thread.messages[i].runs[j]
                if run.status == "approval" {
                    cancelController()
                    clearAdvice()
                    reviewReason=""
                    if review?.name == run.name {review=nil}
                }
                if run.name=="test_preview" {
                    cancelVisualReview()
                    testDeadline?.cancel();testDeadline=nil;invitation=nil
                    if testing {trial=nil}
                }
                run.elapsed=(event["ms"] ?? event["elapsed_ms"]) as? Int
                run.status=event["status"] as? String ?? (event["is_error"] as? Bool == true ? "failed" : "done")
                if run.mutation && run.status=="done" {
                    if trial?.test.visual==true,trial?.passed != nil {trial=nil}
                    if let path=run.relativePath,PreviewFiles.mimeType(for:path)=="text/html" {editedPages.insert(path)}
                    if thread.messages[i].playReport != nil {
                        thread.messages[i].playReport=PlayReport(status:.changed,round:visualChecks)
                        playEvidence=nil;lastVisualPage=nil
                    }
                }
                if let waiting=pendingUndo,waiting.run==run.id {
                    pendingUndo=nil
                    if run.status=="done" {
                        do {
                            let id=try undoStore.commit(waiting.snapshot)
                            run.undoID=id
                            if let grant=taskApproval,grant.path==run.relativePath,
                               grant.task==requestID,grant.scope.matches(thread),grant.scope.stillValid() {
                                taskApproval?.stamp=try undoStore.verifiedStamp(id,root:grant.scope.root,path:grant.path)
                            }
                            if autoApprovalEnabled,run.autoApproved==true,let path=run.relativePath,
                               PreviewFiles.mimeType(for:path)=="text/html" {
                                approvedHTML=approvedHTML.filter {undoStore.contains($0.value)}
                                approvedHTML[path]=id
                            }
                        }
                        catch {
                            cancelTaskApproval()
                            note="Dosya kaydedildi ancak geri alma kopyası doğrulanamadı."
                        }
                    } else {cancelTaskApproval()}
                }
                if let detail=(event["detail"] ?? event["output"]) as? String, !detail.isEmpty {
                    if run.name == "run_command" && run.status == "done" {run.detail=detail}
                    else {run.detail += (run.detail.isEmpty ? "" : "\n\n") + String(detail.prefix(32768))}
                }
                thread.messages[i].runs[j]=run
            }
        case "retry":
            capture?.retry()
            phase="Yeniden deneniyor"
        case "permission_denied":
            thread.messages[i].runs.append(Activity(id:UUID().uuidString,name:"denied",label:"İzin verilmedi",detail:nativeAgentMode ? event["reason"] as? String ?? "" : "",status:"denied"))
        case "result":
            drainText(i)
            if let result=selectedTool?.announcement ?? event["result"] as? String, !result.isEmpty {
                capture?.visible(result)
                thread.messages[i].body=result
            }
            if let usage=event["usage"] as? [String:Any] {thread.messages[i].tokens=usage["completion_tokens"] as? Int ?? 0}
            success = (event["is_error"] as? Bool != true) && ((event["outcome"] as? String ?? "done") == "done")
            if let message=event["error"] as? String, !message.isEmpty {err=message}
        default: break
        }
    }
    private func tidy() {
        if let dir=temp { _ = dir.path.withCString { rmdir($0) }; temp=nil }
    }
    private func end(_ id:UUID,code:Int32) {
        guard id == requestID, let i=thread.messages.indices.last else {return}
        let discover=discoveryScope==destination && !needsConsent && !unslothChanged
        discoveryScope=nil
        // Only a complete, successful turn may present a tool. A cancelled
        // task or a stale GUI selection must never trigger a later launch.
        var launchTool:ToolRequest?
        if let selection=selectedTool,code==0,success {
            if case .run(let tool,_,_)=selection.destination,!needsConsent,!unslothChanged,
               localTools.items.contains(tool) {
                launchTool=selection
            } else {
                thread.messages[i].body=""
                success=false
                err="Araç veya izinler değişti. Yerel araç açılmadı."
            }
        }
        selectedTool=nil
        offeredTools=nil
        cancelController()
        clearAdvice()
        cancelTaskApproval()
        currentIntent=nil
        terminalScope=nil
        reviewReason=""
        drainText(i)
        if code == 130 {thread.messages[i].problem="Durduruldu."}
        else if !success || code != 0 || thread.messages[i].body.isEmpty {
            let fallback: String
            switch thread.mode {
            case .unsloth where externalCLI != nil:
                fallback=connectionLabel+" yanıtı tamamlayamadı. Çalışma modunu yenileyip Unsloth bağlantısını kontrol et."
            case .unsloth: fallback = directAgentMode ? "Unsloth ajanı yanıtı tamamlayamadı. Bağlantıyı ve modelin araç desteğini kontrol et." : "EVREN CLI yanıtı tamamlayamadı. Unsloth adresini, anahtarını ve yüklü modeli kontrol et."
            case .evrenLocal: fallback = "EVREN CLI yerel yanıtı tamamlayamadı. Python 3, EVREN CLI sürümü ve LM Studio bağlantısını kontrol et."
            default: fallback = "Yanıt tamamlanamadı. Bağlantıyı ve seçili modeli kontrol et."
            }
            thread.messages[i].problem=err.isEmpty ? fallback : err
            if isUnsloth {Task {await refreshUnsloth()}}
        }
        testDeadline?.cancel();testDeadline=nil;invitation=nil
        cancelVisualReview()
        if testing {trial=nil}
        if let page=lastVisualPage,let root=thread.root,
           let report=thread.messages[i].playReport, report.status == .verified {
            let current=try? PreviewFiles.read(root:root,path:page.path)
            if current.map(FileAction.contentDigest) != page.stamp || !editedPages.isEmpty {
                thread.messages[i].playReport=PlayReport(status:.changed,round:visualChecks)
                playEvidence=nil
                if trial?.test.visual==true {trial=nil}
            }
        }
        if (visualRequested || visualChecks>0) && thread.messages[i].playReport==nil {
            thread.messages[i].playReport=PlayReport(status:.missing,round:visualChecks)
        }
        visualRequested=false
        lastVisualPage=nil
        editedPages.removeAll()
        if let pending=pendingUndo, let j=thread.messages[i].runs.firstIndex(where:{$0.id==pending.run && $0.status=="running"}),
           let checkpoint=try? undoStore.commit(pending.snapshot) {
            thread.messages[i].runs[j].undoID=checkpoint
            thread.messages[i].runs[j].status="done"
        }
        pendingUndo=nil
        review=nil
        for j in thread.messages[i].runs.indices where ["approval","running"].contains(thread.messages[i].runs[j].status) {
            thread.messages[i].runs[j].trail?.finish()
            thread.messages[i].runs[j].status="stopped"
        }
        thread.messages[i].elapsed=Date().timeIntervalSince(begun)
        thread.messages[i].ready=true
        if recordingRevision {
            recordingRevision=false
            let writes=thread.messages[i].runs.filter{$0.mutation && $0.status=="done"}
            let kind:TimeVault.Kind=thread.messages[i].problem.isEmpty ? .after:.stopped
            let title=writes.count==1 ? (writes.first?.relativePath ?? kind.label) : kind.label
            recordRevision(kind,title:title)
        }
        if let capture,performance.enabled,capture.generation==performance.generation {
            performance.record(capture.finish(thread.messages[i],stopped:code==130))
        }
        capture=nil
        if keepsTaskNotes {thread.taskCheckpoint=noteForCurrentProgress()}
        resumingTask=false
        active=false; current=nil; requestID=nil;phase="";modelPulse=nil;evrenTurn=0;tidy()
        if let launchTool {
            skillRun=nil
            toolAgent.record(launchTool,reason:"Sohbet modeli seçti")
            toolRequest=launchTool
            return
        }
        if discover,code==0,success,thread.messages[i].problem.isEmpty,i>0,thread.messages[i-1].user,
           thread.messages[i-1].imageCount==nil {
            kitchen.observe(thread.messages[i-1].body,ranked:rankedTools)
        }
        if let root=thread.root,thread.mode != .evren {brain.audit(thread.messages[i],root:root)}
        collectSkillSample()
    }
    func stop() {
        if checkingPrompt {
            cancelController()
            active=false;phase="";note="İstek kontrolü durduruldu. Taslağın korundu."
            return
        }
        if recalling {
            skillSuggestion=nil
            retrievalID=nil
            retrieval?.cancel()
            retrieval=nil
            active=false
            phase=""
            note="Arama durduruldu. Mesaj gönderilmedi."
            return
        }
        current?.stop()
        if let id=requestID {end(id,code:130)}
    }
}

// Only the request currently awaiting a decision may start a WebKit run.
// No project script or model message can write to the control channel.
extension Studio {
    func answerTest(_ item:TestInvitation,allow:Bool) {
        guard item==invitation else {return}
        let grant = allow ? selectedGrant(for:item.id) : nil
        if taskApproval != nil {cancelTaskApproval()}
        respondTest(item,allow:allow)
        if let grant,testing,trial?.id==item.id {taskApproval=grant}
    }
    private func respondTest(_ item:TestInvitation,allow:Bool,verified:Data?=nil) {
        guard active,nativeAgentMode,!testing,
              let root=thread.root,root.path==item.root,let i=thread.messages.indices.last,
              let j=thread.messages[i].runs.lastIndex(where:{$0.name=="test_preview" && $0.status=="approval"}) else {return}
        let original=previewStamp
        clearAdvice()
        testDeadline?.cancel();testDeadline=nil;invitation=nil
        reviewReason=""
        if !allow {
            capture?.decision(allowed:false)
            return sendTestResult(item,status:"denied",count:0)
        }
        if item.test.visual {
            guard let scope=ApprovalScope(thread),scope.matches(thread),scope.stillValid(),
                  canPlayTest,!needsConsent,scope.target==unslothProfile else {
                note="Görsel test için proje veya model doğrulanamadı."
                capture?.decision(allowed:false)
                return sendTestResult(item,status:"denied",count:0)
            }
            visualScope=scope
            playEvidence=nil
            thread.messages[i].playReport=nil
        }
        do {
            let data=try verified ?? PreviewFiles.read(root:root,path:item.test.path)
            guard verified != nil || original==FileAction.contentDigest(data) else {
                note="Beklerken sayfa değişti. Bu onayla testi başlatmadım. Yeni bir test isteyebilirsin."
                capture?.decision(allowed:false)
                return sendTestResult(item,status:"denied",count:0)
            }
            thread.messages[i].runs[j].status="running"
            capture?.decision(allowed:true,automatic:verified != nil)
            phase="Önizleme testi başlıyor"
            trial=Trial(invitation:item,html:data,automatic:verified != nil)
            testDeadline=Task { [weak self] in
                do {try await Task.sleep(for:.seconds(38))} catch {return}
                self?.finishTest(item.id,ok:false,reason:"Önizleme zaman aşımına uğradı.")
                if self?.trial?.id==item.id {self?.trial=nil}
            }
        } catch {
            note="Test dosyası açılamadı. Klasörü ve dosya yolunu kontrol et."
            sendTestResult(item,status:"failed",count:0)
        }
    }
    func testStep(_ id:String,number:Int) {
        guard testing,let item=trial,!item.reviewing,item.id==id,number==item.step+1,
              number<=item.test.steps.count else {return}
        trial?.step=number
        phase="Önizleme testi · \(number)/\(item.test.steps.count)"
    }
    // Pixels can only originate from the matching mounted WebKit test. They
    // never enter the JSON archive, clipboard, action proposals or CLI tools.
    func testFrames(_ id:String,_ frames:[Data]) {
        guard testing,let value=trial,value.id==id,value.test.visual,!value.reviewing,
              value.frames.isEmpty,frames.count==2,frames.allSatisfy({
                  (4...409600).contains($0.count) && $0.starts(with:[0xff,0xd8]) && $0.suffix(2)==Data([0xff,0xd9])
              }) else {return}
        trial?.frames=frames
    }
    private func cancelVisualReview() {
        visualReviewTask?.cancel();visualReviewTask=nil
        visualScope=nil
    }
    private func matchesPage(_ value:Trial)->Bool {
        guard let scope=visualScope,scope.matches(thread),scope.stillValid(),scope.target==unslothProfile,
              canPlayTest,!needsConsent,
              let page=try? PreviewFiles.read(root:scope.root,path:value.test.path) else {return false}
        return page==value.html
    }
    func finishTest(_ id:String,ok:Bool,reason:String) {
        guard testing,var value=trial,value.id==id,!value.reviewing else {return}
        let passed=ok && value.step==value.test.steps.count
        testDeadline?.cancel();testDeadline=nil
        value.verdict=reason
        guard value.test.visual else {
            value.passed=passed
            trial=value
            sendTestResult(value.invitation,status:passed ? "done":"failed",count:value.count)
            return
        }
        guard matchesPage(value),let target=visualScope?.target,value.frames.count==2 else {
            value.frames=[];value.passed=false
            value.verdict="Sayfa veya görseller doğrulanamadı. Görüntü gönderilmedi."
            trial=value
            recordPlay(.uncertain,feedback:value.verdict,trial:value)
            sendTestResult(value.invitation,status:"failed",count:value.count)
            return
        }
        let count=passed ? value.step : max(0,value.step-1)
        value.reviewing=true;trial=value
        phase="Muşmula görüntüleri inceliyor"
        let task=requestID
        let prompt=thread.messages.dropLast().last?.body ?? ""
        let test=value.test,frames=value.frames
        visualReviewTask=Task { [weak self] in
            let result:VisualReview?
            #if APPROVAL_TESTS
            result=try? await self?.visualReviewOverride?(prompt,test,passed,count,frames,target)
            #else
            result=try? await VisualReviewer.review(request:prompt,test:test,passed:passed,count:count,frames:frames,target:target)
            #endif
            guard !Task.isCancelled,let self,self.active,self.requestID==task,
                  var latest=self.trial,latest.id==id,latest.reviewing else {return}
            self.visualReviewTask=nil
            latest.reviewing=false
            guard self.matchesPage(latest) else {
                latest.passed=false;latest.frames=[]
                latest.verdict="İnceleme sırasında sayfa veya bağlantı değişti. Yeniden test gerekli."
                self.trial=latest
                self.recordPlay(.changed,feedback:latest.verdict,trial:latest)
                self.sendTestResult(latest.invitation,status:"denied",count:0)
                return
            }
            var review=result ?? VisualReview(verdict:.uncertain,feedback:"Muşmula görsel sonucu doğrulayamadı.")
            if !passed && review.verdict == .verified {
                review=VisualReview(verdict:.repair,feedback:"Testin \(count+1). adımı geçmedi. Bu adımı kontrol et.")
            }
            if review.verdict == .verified && !test.steps.contains(where:{["tap","key","click"].contains($0.action)}) {
                review=VisualReview(verdict:.uncertain,feedback:"Sayfa açıldı. Bir etkileşim veya beklenen sonuç henüz sınanmadı.")
            }
            latest.passed=passed
            latest.visualVerdict=review.verdict
            latest.verdict=review.feedback
            let outcome: PlayReport.Status
            switch review.verdict {
            case .verified: outcome = .verified
            case .repair: outcome = .repair
            case .uncertain: outcome = .uncertain
            }
            self.recordPlay(outcome,feedback:review.feedback,trial:latest)
            self.lastVisualPage=(test.path,FileAction.contentDigest(latest.html))
            if outcome == .verified {self.editedPages.remove(test.path)}
            latest.frames=[]
            self.trial=latest
            self.sendTestResult(latest.invitation,status:passed ? "done":"failed",count:count,review:review,frames:frames)
        }
    }
    private func recordPlay(_ status:PlayReport.Status,feedback:String,trial:Trial) {
        guard let i=thread.messages.indices.last,!thread.messages[i].user else {return}
        thread.messages[i].playReport=PlayReport(status:status,round:visualChecks)
        playEvidence=PlayEvidence(post:thread.messages[i].id,feedback:feedback,frames:trial.frames)
    }
    func dismissTrial(_ id:String) {
        guard let item=trial,item.id==id else {return}
        trial=nil
        if item.passed==nil {sendTestResult(item.invitation,status:"denied",count:item.count)}
    }
    private func sendTestResult(_ item:TestInvitation,status:String,count:Int,review:VisualReview?=nil,frames:[Data]=[]) {
        testDeadline?.cancel();testDeadline=nil
        cancelVisualReview()
        guard active,nativeAgentMode,let child=current,thread.root?.path==item.root else {return}
        recordSkillCheck(item,status:status,count:count,review:review)
        phase="Test sonucu iletiliyor"
        var reply:[String:Any]=["type":"preview_result","id":item.id,"status":status,"count":count]
        if let review,item.test.visual,status != "denied",frames.count==2 {
            reply["frames"]=frames.map{$0.base64EncodedString()}
            reply["verdict"]=review.verdict.rawValue
            reply["feedback"]=review.feedback.utf8.count<=1500 ? review.feedback : "Görsel değerlendirme metni uzun."
        }
        do {try child.answer(reply)}
        catch {stop();note="Test sonucu ajana iletilemedi."}
    }
}

// This grant never crosses the native app boundary and is never serialized.
private struct ApprovalScope {
    let threadID:UUID
    let projectID:UUID?
    let cli:ExternalCLI?
    let root:URL
    let identity:FileAction.Identity
    let target:UnslothTarget
    let anchor:FileHandle

    init?(_ thread:ThreadData) {
        guard let root=thread.root,let target=thread.unsloth,
              let fd=try? ProjectTools.openRoot(root) else {return nil}
        let anchor=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        guard let identity=try? FileAction.Identity(fd) else {return nil}
        self.anchor=anchor
        self.identity=identity
        self.root=root
        self.target=target
        threadID=thread.id
        projectID=thread.projectID
        cli=thread.cli
    }
    func matches(_ t:ThreadData)->Bool {
        threadID==t.id && projectID==t.projectID && t.root==root && t.mode == .unsloth &&
            t.unsloth==target && t.model==target.model && t.prefersUnslothAgent && t.directAgent != true && t.cli==cli
    }
    func stillValid()->Bool {
        guard ApprovalPolicy.rootIssue(root)==nil,let fd=try? ProjectTools.openRoot(root) else {return false}
        defer {close(fd)}
        return (try? FileAction.Identity(fd))==identity
    }
}

/// Explicit consent for the remainder of one user request. There is no
/// serializable permission, no wildcard path, and no terminal capability.
private struct TaskApproval {
    let task:UUID
    let firstID:String
    let scope:ApprovalScope
    let path:String
    let testsOnly:Bool
    var stamp:String?

    func matches(_ proposal:Proposal)->Bool {
        guard path.utf8.elementsEqual(proposal.path.utf8) else {return false}
        return proposal.name=="test_preview" || (!testsOnly && proposal.name=="edit_file")
    }
}

private enum Proposal {
    case file(ActionReview), test(TestInvitation)
    var path:String {
        switch self {case .file(let f):return f.path;case .test(let t):return t.test.path}
    }
    var name:String {
        switch self {case .file(let f):return f.name;case .test:return "test_preview"}
    }
    var preview:String {
        switch self {
        case .file(let f):return f.preview
        case .test(let t):return (t.test.visual ? "Görsel test · Önce ve sonra sağ panel görüntüsü aynı modele gönderilir.\n":"") + t.test.steps.map(\.title).joined(separator:"\n")
        }
    }
}

extension Studio {
    var taskApprovalActive:Bool {taskApproval != nil}
    var taskApprovalOffer:String? {
        guard let offer,manualAdvice?.verdict == .suitable else {return nil}
        if offer.testsOnly {return "Kontrolcü aynı modelle yalnızca bu sayfanın çevrimdışı testlerini denetler."}
        if PreviewFiles.mimeType(for:offer.path)=="text/html" {
            return "Kontrolcü aynı modelle sonraki küçük düzenlemeleri ve çevrimdışı testleri denetler."
        }
        return "Kontrolcü aynı modelle yalnızca sonraki küçük düzenlemeleri denetler."
    }
    func cancelTaskApproval() {
        guard taskApproval != nil else {return}
        taskApproval=nil;taskAutoCount=0
        if let key=controllerID {completeCheck(key,.review("Bu görev için otomatik onayı kapattın."))}
    }
    private func selectedGrant(for id:String)->TaskApproval? {
        guard trustNextSteps,taskApprovalOffer != nil,let offer,id==offer.firstID,
              !autoApprovalEnabled,!taskApprovalActive,active,requestID==offer.task,
              !needsConsent,!unslothChanged,offer.scope.matches(thread),offer.scope.stillValid() else {return nil}
        return offer
    }
    private func taskPage(_ path:String,scope:ApprovalScope)throws->(stamp:String,data:Data) {
        guard PreviewFiles.mimeType(for:path)=="text/html" else {throw Problem("Sayfanın otomatik teste uygun olduğunu doğrulayamadım.")}
        let snapshot=try FileAction.Snapshot(root:scope.root,parts:ProjectTools.components(path))
        guard snapshot.chain.first==scope.identity,let file=snapshot.file,file.mode & 0o111==0,
              ApprovalPolicy.locationIssueForExistingFile(scope.root,path:path)==nil,
              ApprovalPolicy.contentIssue(creating:true,old:nil,new:file.data)==nil
        else {throw Problem("Sayfanın otomatik teste uygun olduğunu doğrulayamadım.")}
        return (snapshot.approvalStamp(path:path),file.data)
    }
    var autoApprovalEnabled:Bool {autoScope != nil}
    var autoApprovalIssue:String? {
        guard nativeAgentMode, !unslothChanged,thread.model==thread.unsloth?.model else {
            return "Kayıtlı modeli bir CLI ajanıyla kullan."
        }
        if externalCLI != nil && externalVersion == nil {return "Önce CLI kurulumunu yenile."}
        guard let root=thread.root else {return "Önce bir proje klasörü seç."}
        return ApprovalPolicy.rootIssue(root)
    }
    func setAutoApproval(_ enabled:Bool) {
        if enabled {
            guard !active,!showConsent,!settingUpUnsloth,!autoApprovalEnabled,undoReview==nil else {return}
            if let issue=autoApprovalIssue {note=issue;return}
            guard let scope=ApprovalScope(thread),scope.stillValid() else {note="Klasör kimliği doğrulanamadı.";return}
            autoScope=scope
            note=""
        } else if autoApprovalEnabled {
            autoScope=nil
            autoApprovalCount=0
            approvedHTML.removeAll()
            currentIntent=nil
            if checkingPrompt {stop()}
            else if let id=controllerID {completeCheck(id,.review("Otomatik onay kapatıldı."))}
        }
    }
    private func cancelController() {
        controllerID=nil
        controllerTask?.cancel();controllerTask=nil
        controllerDeadline?.cancel();controllerDeadline=nil
        controllerReply=nil
        checkingPrompt=false
    }
    private func completeCheck(_ id:UUID,_ verdict:ControllerVerdict) {
        guard id==controllerID else {return}
        let reply=controllerReply
        cancelController()
        reply?(verdict)
    }
    private func check(_ input:ControllerRequest,scope:ApprovalScope,reply:@escaping (ControllerVerdict)->Void) {
        let id=UUID()
        controllerID=id
        controllerReply=reply
        checkingPrompt=input.stage == .prompt
        let delay=checkingPrompt ? 35:30
        phase=checkingPrompt ? "Kontrolcü isteği inceliyor":"Kontrolcü işlemi inceliyor"
        controllerDeadline=Task { [weak self] in
            do {try await Task.sleep(for:.seconds(delay))} catch {return}
            self?.completeCheck(id,.review("Kontrolcü zamanında yanıt vermedi."))
        }
        var run:ReviewController.Check = {try await ReviewController.check($0,target:scope.target)}
        #if APPROVAL_TESTS
        if let controllerOverride {run=controllerOverride}
        #endif
        controllerTask=Task { [weak self, run] in
            let verdict:ControllerVerdict
            do {verdict=try await run(input)}
            catch {verdict = .review("Kontrolcü yanıtı doğrulanamadı.")}
            guard !Task.isCancelled else {return}
            self?.completeCheck(id,verdict)
        }
    }

    private func prepareLaunch(_ prompt:String,recall:Recall?,hint:BrainHint?=nil) {
        guard let scope=autoScope else {launch(prompt,recall:recall,hint:hint);return}
        guard scope.matches(thread),scope.stillValid() else {
            setAutoApproval(false)
            active=false;phase="";note="Proje değişti. Gönderim durdu ve otomatik onay kapandı."
            return
        }
        let recent=thread.recentTurns.suffix(6).map {
            ["role":$0.user ? "user":"assistant","content":String($0.body.prefix(1600))]
        }
        let input=ControllerRequest(stage:.prompt,original:prompt,effective:prompt,
                                    project:scope.root.lastPathComponent,recent:recent)
        let account=profile
        active=true
        note=""
        check(input,scope:scope) { [weak self] verdict in
            guard let self else {return}
            self.active=false;self.phase=""
            guard self.autoApprovalEnabled,scope.matches(self.thread),scope.stillValid(),self.ready,
                  self.profile==account,!self.needsConsent,
                  self.currentPrompt==prompt else {
                self.setAutoApproval(false)
                self.note="Kapsam değişti. Gönderim durdu, taslağın korundu."
                return
            }
            var intent=input
            switch verdict {
            case .approve:break
            case .review(let reason):
                self.note="Kontrolcü · " + reason + " Taslağın korundu."
                return
            case .rewrite(let text):
                guard ReviewController.preservesTargets(original:prompt,rewrite:text) else {
                    self.note="Kontrolcü farklı bir dosya adı önerdi. İstek ajana iletilmedi. Dosya adını kontrol et."
                    return
                }
                intent.effective=text
            }
            self.launch(prompt,recall:recall,intent:intent,hint:hint)
        }
    }

    // Return the exact immutable bytes allowed to run in the single-document
    // preview. Independent manual writes do not create this capability.
    private func checkedHTML(_ path:String,scope:ApprovalScope)throws->Data {
        if let grant=taskApproval {
            let page=try taskPage(path,scope:scope)
            guard page.stamp==grant.stamp else {throw Problem("Sayfa onaydan sonra değişti.")}
            return page.data
        }
        guard let key=approvedHTML[path] else {throw Problem("Bu sayfayı bu oturumda otomatik onayla kaydetmedim.")}
        guard PreviewFiles.mimeType(for:path)=="text/html",
              let data=try? undoStore.verifiedHTML(key,root:scope.root,path:path),
              ApprovalPolicy.contentIssue(creating:true,old:nil,new:data)==nil
        else {throw Problem("Sayfanın hâlâ kaydedilen sürümle aynı olduğunu doğrulayamadım.")}
        return data
    }
    private func validatedAction(_ item:ActionReview,scope:ApprovalScope)throws->FileAction {
        guard let args=item.fileArguments,let digest=item.undoDigest else {throw Problem("Dosya kanıtı eksik.")}
        let action=try FileAction(name:item.name,arguments:args,root:scope.root)
        guard action.projectIdentity==scope.identity,action.undoDigest==digest,
              action.path.utf8.elementsEqual(item.path.utf8),action.preview.utf8.elementsEqual(item.preview.utf8)
        else {throw Problem("Dosya önerisi değişti.")}
        return action
    }

    private func clearAdvice() {
        adviceTask?.cancel();adviceTask=nil
        adviceDeadline?.cancel();adviceDeadline=nil
        advicePending=false;adviceID=nil;manualAdvice=nil;previewStamp=nil
        offer=nil;trustNextSteps=false;reviewStep=""
    }

    private func showAdvice(_ proposal:Proposal,reason:String,permissionOnly:Bool) {
        clearAdvice()
        let original=thread.messages.last(where:{$0.user})?.body ?? ""
        let constraint=ReviewController.intentIssue(original,path:proposal.path,operation:proposal.name)
        var why=reason
        let context=ManualContext(thread:thread,effective:currentIntent?.effective)
        reviewStep=context.step
        let eligible = reason.isEmpty && constraint==nil && !taskApprovalActive && !autoApprovalEnabled &&
            !needsConsent && autoApprovalIssue==nil && !original.isEmpty
        var local:ManualAdvice
        let supplied:String
        switch proposal {
        case .file(let item) where item.shell:
            local=ManualReviewer.terminal(item.preview)
            supplied=item.preview
            if why.isEmpty {why="Bu komut için onayın gerekiyor."}
            if Self.terminalRestricted(original) {
                local=ManualAdvice(verdict:.caution,summary:local.summary,reason:"İsteğin bu komuta izin vermiyor olabilir.")
            }
        case .file(let item):
            // Review only the exact proposal. Older direct workers may omit
            // the model arguments, in which case no diff is sent to Qwen.
            var verified=false,policyIssue=false
            if let root=thread.root,let args=item.fileArguments,
               let action=try? FileAction(name:item.name,arguments:args,root:root),
               action.undoDigest==item.undoDigest,action.preview.utf8.elementsEqual(item.preview.utf8),
               action.path.utf8.elementsEqual(item.path.utf8) {
                verified=true
                let issue=action.automaticIssue
                policyIssue=issue != nil
                if let detail=issue ?? constraint {
                    if why.isEmpty {why=detail}
                    else if permissionOnly && why != detail {why=detail + " " + why}
                }
                if eligible,issue==nil,let task=requestID,let scope=ApprovalScope(thread),
                   action.projectIdentity==scope.identity,scope.stillValid() {
                    offer=TaskApproval(task:task,firstID:item.id,scope:scope,path:item.path,testsOnly:false)
                }
            }
            supplied=verified ? item.fileArguments ?? "" : ""
            // An expired or narrower grant is not itself evidence of danger.
            let blocked=policyIssue || (constraint != nil && constraint != ReviewController.explicitReview) ||
                (!permissionOnly && !reason.isEmpty && reason != ReviewController.explicitReview)
            local=ManualReviewer.file(item,blocked:blocked,verified:verified)
        case .test(let item):
            supplied=proposal.preview
            let test=item.test
            let effect=ManualReviewer.describeTest(test)
            if let root=thread.root,let data=try? PreviewFiles.read(root:root,path:test.path) {
                previewStamp=FileAction.contentDigest(data)
                if eligible,let task=requestID,let scope=ApprovalScope(thread),scope.stillValid(),
                   let page=try? taskPage(test.path,scope:scope),page.data==data {
                    offer=TaskApproval(task:task,firstID:item.id,scope:scope,path:test.path,testsOnly:true,stamp:page.stamp)
                }
                if why.isEmpty {why=constraint ?? ""}
                let caution = (constraint != nil && constraint != ReviewController.explicitReview) ||
                    (!permissionOnly && !reason.isEmpty && reason != ReviewController.explicitReview && (approvedHTML[test.path] != nil || taskApprovalActive))
                local=ManualAdvice(verdict:caution ? .caution : .suitable,
                    summary:effect,reason:test.visual ? "Sağdaki sayfa yeniden açılır. İlk ve son görüntüsü aynı modele gider." : "Dosyalarını değiştirmez. Sayfada kaldığın yer sıfırlanır.")
            } else {
                local=ManualAdvice(verdict:.caution,summary:"Test için sayfayı açamıyorum.",
                    reason:"Dosyayı kontrol edip testi yeniden iste.")
            }
        }
        reviewReason=why.isEmpty ? "Otomatik onay kapalı. Bu adıma sen karar veriyorsun." : why
        manualAdvice=local
        let question=ManualQuestion(request:original,operation:proposal.name,path:proposal.path,
            proposal:supplied,localAssessment:local.verdict.rawValue,localReason:local.reason,
            reviewReason:reviewReason,context:context)
        guard question.shareable else {
            offer=nil
            manualAdvice?.source="Yerel denetim · Modele iletilmedi"
            return
        }
        guard unslothAgentMode, !needsConsent, let target=unslothProfile,target==thread.unsloth,
              target.model==thread.model,
              proposal.name != "test_preview" || previewStamp != nil else {return}
        let explain:ManualReviewer.Explain
        #if APPROVAL_TESTS
        guard let adviceOverride else {return}
        explain=adviceOverride
        #else
        explain={try await ManualReviewer.explain($0,target:target)}
        #endif
        let key=UUID(),task=requestID,scope=destination
        adviceID=key;advicePending=true
        adviceTask=Task { [weak self] in
            let response=try? await explain(question)
            guard !Task.isCancelled,let self,self.adviceID==key else {return}
            self.adviceDeadline?.cancel(); self.adviceDeadline=nil
            self.adviceID=nil;self.advicePending=false;self.adviceTask=nil
            guard self.active,self.requestID==task,self.destination==scope,
                  self.unslothProfile==target,!self.needsConsent else {return}
            guard let response else {
                self.manualAdvice?.source="Yerel denetim · Yorum alınamadı"
                return
            }
            self.manualAdvice=local.adding(response)
            if self.manualAdvice?.verdict != .suitable {self.trustNextSteps=false}
        }
        adviceDeadline=Task { [weak self] in
            do {try await Task.sleep(for:.seconds(30))} catch {return}
            guard let self,self.adviceID==key else {return}
            self.manualAdvice?.source="Yerel denetim · Model gecikti"
            // The commentary may time out. A person's decision never does.
            self.adviceTask?.cancel();self.adviceTask=nil
            self.adviceID=nil;self.advicePending=false;self.adviceDeadline=nil
        }
    }

    // These checks can only remove permission. Neither model commentary,
    // tool output nor an automatic file grant can authorize a shell.
    static func terminalRestricted(_ request:String)->Bool {
        let text=request.folding(options:[.caseInsensitive,.diacriticInsensitive,.widthInsensitive],
            locale:Locale(identifier:"en_US_POSIX")).replacingOccurrences(of:"ı",with:"i")
            .replacingOccurrences(of:#"\s+"#,with:" ",options:.regularExpression)
        return [
            #"\b(?:terminal\w*|komut\w*|shell|konsol\w*)\b.{0,60}\b(?:kullanma\w*|calistirma\w*|yurutme\w*|acma\w*|yapma\w*|girme\w*|yasak\w*|istemiyorum|dokunma\w*|kapali)\b"#,
            #"\b(?:calistirma|calistirmayin|calistirmadan|onaysiz|izinsiz|sormadan|otomatik onaylama|(?:sadece|yalnizca) (?:planla|incele))\b"#,
            #"\b(?:(?:once|mutlaka|hep|her zaman|her adimda|her seferinde) (?:bana )?sor\w*|bana sor\w*|(?:onay\w*|izin\w*|iznimi) (?:al|iste|bekle|sor)\w*)\b"#,
            #"\b(?:ask (?:me )?(?:first|before|every time)|always ask|without (?:my )?(?:approval|permission)|(?:no|never|avoid|do not|don['’]t|without)\b.{0,48}\b(?:shell|terminal|commands?|execute|run|execution))\b"#
        ].contains {text.range(of:$0,options:.regularExpression) != nil}
    }

    private func assess(_ proposal:Proposal,post i:Int,run j:Int) {
        let task=requestID, run=thread.messages[i].runs[j].id
        func mark(_ automatic:Bool,_ text:String) {
            thread.messages[i].runs[j].autoApproved=automatic
            thread.messages[i].runs[j].approvalNote=text
        }
        func ask(_ reason:String,permissionOnly:Bool=false) {
            showAdvice(proposal,reason:reason,permissionOnly:permissionOnly)
            mark(false,reviewReason)
            switch proposal {
            case .file(let item):phase="Onayın bekleniyor";review=item
            case .test(let item):phase="Test onayı bekleniyor";invitation=item
            }
        }
        func reject(_ item:ActionReview) {
            let reason="Öneri, dosya veya proje doğrulanamadı. İşlem reddedildi."
            mark(false,reason)
            respond(item,allow:false,automatic:false)
            note=reason
        }
        if case .file(let item)=proposal,item.shell {
            guard safeTerminalEnabled else {return ask("Güvenli terminal kapalı.")}
            let original=thread.messages.last(where:{$0.user})?.body ?? ""
            guard !original.isEmpty,!Self.terminalRestricted(original),!Self.terminalRestricted(profile.instructions) else {
                return ask("İsteğinde veya kişisel ayarlarında komutları kısıtlayan bir ifade var.")
            }
            guard let digest=item.safeDigest else {
                return ask("Bu komut veya hedef güvenli okuma kapsamı dışında.")
            }
            guard let scope=terminalScope,scope.destination==destination,scope.project==thread.projectID,
                  !needsConsent,!unslothChanged,let root=thread.root,scope.destination.safeTerminal,
                  item.path.isEmpty,item.undoDigest==nil,item.fileArguments==nil,
                  let bytes=try? JSONEncoder().encode(["command":item.preview]),
                  let action=try? TerminalAction(arguments:String(decoding:bytes,as:UTF8.self),root:root),
                  action.matchesProject(scope.anchor),action.safeDigest==digest else {
                return reject(item)
            }
            mark(true,"Güvenli terminal · Proje ve komut yerel olarak doğrulandı. Yalnızca okuma izni verildi.")
            thread.messages[i].runs[j].label="Terminal · "+String(item.preview.prefix(96))
            if !respond(item,allow:true,automatic:true) {mark(false,"Güvenli okuma izni iletilemedi.")}
            return
        }
        // A previous consent to return step counts never authorizes sending pixels.
        if case .test(let item)=proposal,item.test.visual,!visualRequested {
            return ask("Bu test sağ panelin iki görüntüsünü modele gönderir.",permissionOnly:true)
        }
        let grant=taskApproval
        guard let scope=autoScope ?? grant?.scope else {return ask("")}
        var input:ControllerRequest
        if let grant {
            guard grant.task==task,grant.matches(proposal) else {
                return ask("Bu görevde verdiğin izin bu adımı kapsamıyor.",permissionOnly:true)
            }
            let original=thread.messages.last(where:{$0.user})?.body ?? ""
            input=ControllerRequest(stage:.action,original:original,effective:original)
        } else if let currentIntent {input=currentIntent}
        else {return ask("İsteği doğrulayamadım.")}
        guard scope.matches(thread),scope.stillValid(),!needsConsent,!unslothChanged else {
            cancelTaskApproval()
            setAutoApproval(false)
            stop();note="Proje kimliği değişti. Otomatik onay ve görev durduruldu."
            return
        }
        switch proposal {
        case .file(let item):
            guard item.undoDigest != nil else {return reject(item)}
            if item.fileArguments==nil {return ask("Bu öneri için bağımsız denetim verisi bulunamadı.")}
            guard let action=try? validatedAction(item,scope:scope) else {return reject(item)}
            if let reason=action.automaticIssue {return ask(reason)}
            if let grant {
                guard action.originalStamp==grant.stamp else {return ask("Dosya son onayından sonra değişti.")}
                guard action.smallEdit else {return ask("Değişiklik 4 KiB sınırını aşıyor.")}
            }
        case .test:
            do {_ = try checkedHTML(proposal.path,scope:scope)}
            catch {return ask(error.localizedDescription)}
        }
        if let reason=ReviewController.intentIssue(input.original,path:proposal.path,operation:proposal.name) {return ask(reason)}
        let message=thread.messages[i]
        input=ControllerRequest(stage:.action,original:input.original,effective:input.effective,
            project:input.project,recent:input.recent,plan:message.plan?.steps ?? [],
            progress:message.runs.filter{$0.name != "controller" && $0.name != "memory"}.suffix(12).map{
                String($0.label.prefix(140)) + " · " + $0.status
            },operation:proposal.name,path:proposal.path,proposal:proposal.preview)
        if grant != nil {
            // Only model-originated arguments are needed for this opt-in.
            // Never attach additional lines of unchanged disk context.
            let context=ManualContext(thread:thread,effective:nil)
            input.plan=context.plan
            input.progress=context.progress
            if case .file(let item)=proposal {input.proposal=item.fileArguments ?? ""}
            guard ManualQuestion(request:input.original,operation:input.operation,path:input.path,
                proposal:input.proposal,localAssessment:"suitable",localReason:"").shareable else {
                return ask("Kontrolcüye göndermeden önce bu adımı senin incelemen gerekiyor.")
            }
        }
        check(input,scope:scope) { [weak self] verdict in
            guard let self,self.active,self.requestID==task,self.thread.messages.indices.contains(i),
                  self.thread.messages[i].runs.indices.contains(j),self.thread.messages[i].runs[j].id==run,
                  self.thread.messages[i].runs[j].status=="approval" else {return}
            if let grant {
                guard self.taskApproval?.firstID==grant.firstID,self.taskApproval?.stamp==grant.stamp else {
                    return ask("Bu görev için otomatik onay kapatıldı.",permissionOnly:true)
                }
            } else if !self.autoApprovalEnabled {return ask("Otomatik onay kapatıldı.",permissionOnly:true)}
            guard scope.matches(self.thread),scope.stillValid(),!self.unslothChanged,!self.needsConsent else {
                self.setAutoApproval(false)
                self.stop();self.note="Denetim sırasında proje değişti. Görev durduruldu."
                return
            }
            if case .review(let reason)=verdict {return ask("Kontrolcü · " + reason)}
            guard verdict == .approve else {return ask("Kontrolcü işlemi doğrulamadı.")}
            switch proposal {
            case .file(let item):
                guard let action=try? self.validatedAction(item,scope:scope),action.automaticIssue==nil else {return reject(item)}
                mark(true,"Kontrolcü isteği ve değişikliği eşleştirdi. Proje, dosya ve içerik yeniden doğrulandı.")
                guard self.respond(item,allow:true,automatic:true) else {
                    mark(false,"Onay iletilemedi veya geri alma kopyası doğrulanamadı.")
                    return
                }
            case .test(let item):
                guard let html=try? self.checkedHTML(item.test.path,scope:scope) else {return ask("Test dosyası değişti.")}
                mark(true,"Kontrolcü test adımlarını onayladı. Yalnızca doğrulanan HTML çevrimdışı açıldı.")
                self.respondTest(item,allow:true,verified:html)
            }
            if self.taskApprovalActive {self.taskAutoCount += 1}
            else if self.autoApprovalEnabled {self.autoApprovalCount += 1}
        }
    }
}
