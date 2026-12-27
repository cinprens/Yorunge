import Foundation
import Combine

struct PreviewScope:Equatable {
    let thread:UUID
    let root:URL?
}

struct PreviewDocument:Identifiable {
    let id=UUID()
    let root:URL?
    let path:String
    let data:Data
    var testID:String?
    var standalone=false
    var python:Bool {PreviewFiles.mimeType(for:path) == "text/x-python"}
    var source:String {String(decoding:data,as:UTF8.self)}
}

/// The panel is transient. A project switch invalidates work in flight, and
/// only an explicit choice can turn a file or chat excerpt into a document.
@MainActor final class PreviewSession:ObservableObject {
    @Published private(set) var scope:PreviewScope?
    @Published private(set) var document:PreviewDocument?
    @Published private(set) var files=[String]()
    @Published private(set) var loading=false
    @Published private(set) var error=""
    @Published var expanded=false
    @Published var changed=false
    var isOpen:Bool {scope != nil}
    var testingID:String?
    private var request=UUID()
    private var task:Task<Void,Never>?

    private func reset(_ scope:PreviewScope?) {
        task?.cancel()
        task=nil
        testingID=nil
        request=UUID()
        changed=false
        if self.scope != scope {files=[];expanded=false}
        self.scope=scope
        document=nil
        error=""
        loading=false
    }
    func close() {reset(nil)}
    func switchTo(_ current:PreviewScope) {
        if let scope, scope != current {close()}
    }
    func toggle(_ current:PreviewScope) {
        if scope == current {close()} else {open(current)}
    }
    func open(_ current:PreviewScope, path:String?=nil) {
        reset(current)
        guard let root=current.root else {return}
        guard path.map(PreviewFiles.isEntry) ?? true else {error="Bu dosya türü desteklenmiyor.";return}
        loading=true
        let token=request
        task=Task { [weak self] in
            let catalog=Task.detached(priority:.userInitiated) {try PreviewFiles.list(root:root)}
            do {
                var names=try await withTaskCancellationHandler(operation:{try await catalog.value},onCancel:{catalog.cancel()})
                guard let self,!Task.isCancelled,token==self.request else {return}
                if let path,!names.contains(path) {names.insert(path,at:0)}
                self.files=names
                if let name=path ?? names.first {
                    let read=Task.detached(priority:.userInitiated){try PreviewFiles.read(root:root,path:name)}
                    let bytes=try await withTaskCancellationHandler(operation:{try await read.value},onCancel:{read.cancel()})
                    guard !Task.isCancelled,token==self.request else {return}
                    self.document=PreviewDocument(root:root,path:name,data:bytes)
                }
                self.loading=false
            } catch {
                guard let self,!Task.isCancelled,token==self.request else {return}
                self.loading=false
                self.error="Dosya açılamadı. Dosyanın proje içinde, erişilebilir ve 256 KiB sınırı içinde olduğunu kontrol et."
            }
        }
    }
    func snippet(_ current:PreviewScope, language:String, source:String) {
        let ext=language.lowercased()
        guard ["html","htm","py","python","python3"].contains(ext) else {return}
        reset(current)
        let data=Data(source.utf8)
        guard !data.isEmpty,(try? ProjectTools.validateText(data)) != nil else {
            error="Bu kod boş, hassas içerik barındırıyor veya 256 KiB sınırını aşıyor."
            return
        }
        // Source in a message has no access to the project's asset directory.
        let name=ext.hasPrefix("py") ? "sohbet.py":"sohbet.html"
        document=PreviewDocument(root:nil,path:name,data:data)
    }
    func presentTest(_ current:PreviewScope,path:String,data:Data,id:String,standalone:Bool=false) {
        guard let root=current.root,PreviewFiles.mimeType(for:path)=="text/html" else {return}
        reset(current)
        expanded=false
        if !files.contains(path) {files.insert(path,at:0)}
        testingID=id
        document=PreviewDocument(root:root,path:path,data:data,testID:id,standalone:standalone)
    }
    func reload() {
        guard let scope else {return}
        if let document,document.root==nil {
            snippet(scope,language:document.python ? "py":"html",source:document.source)
        } else {open(scope,path:document?.path)}
    }
}
