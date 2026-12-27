import SwiftUI
import WebKit
import ImageIO
import UniformTypeIdentifiers

/// One isolated WebKit instance per explicit run. No file URLs, native
/// message handlers, user credentials or general-purpose network loader.
struct PreviewWeb: NSViewRepresentable {
    let root: URL?
    let path: String
    let html: Data
    let test: PreviewTest?
    let standalone: Bool
    let toolInput:String?
    let calculatorKeys:String?
    let onStep: (Int) -> Void
    let onFrames: ([Data]) -> Void
    let onResult: (Bool, String) -> Void
    let onState: (String?) -> Void

    init(root: URL?, path: String, html: Data, test: PreviewTest? = nil, standalone: Bool = false,
         toolInput:String?=nil,calculatorKeys:String?=nil,
         onStep: @escaping (Int) -> Void = { _ in },
         onFrames: @escaping ([Data]) -> Void = { _ in },
         onResult: @escaping (Bool, String) -> Void = { _,_ in },
         onState: @escaping (String?) -> Void) {
        self.root = root
        self.path = path
        self.html = html
        self.test = test
        self.standalone = standalone
        self.toolInput=toolInput
        self.calculatorKeys=calculatorKeys
        self.onStep = onStep
        self.onFrames = onFrames
        self.onResult = onResult
        self.onState = onState
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        makeView(loader: context.coordinator)
    }

    func makeView(loader: Coordinator) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.preferences.isElementFullscreenEnabled = false
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.allowsAirPlayForMediaPlayback = false
        if test==nil,let toolInput,toolInput.utf8.count<=8192,
           let encoded=try? JSONEncoder().encode(toolInput) {
            // One-way data, encoded as a JSON string. A tool cannot send a
            // command, read the conversation or invoke native app methods.
            let source="Object.defineProperty(window,'yorungeInput',{value:"+String(decoding:encoded,as:UTF8.self)+"});"
            config.userContentController.addUserScript(WKUserScript(source:source,injectionTime:.atDocumentStart,forMainFrameOnly:true))
        }
        config.setURLSchemeHandler(loader, forURLScheme: Coordinator.scheme)
        let view = Canvas(frame: .zero, configuration: config)
        view.navigationDelegate = loader
        view.uiDelegate = loader
        view.allowsBackForwardNavigationGestures = false
        view.allowsLinkPreview = false
        loader.start(view)
        return view
    }

    // A conversation update cannot start or replay a test. If the permission
    // disappears while the same document stays mounted, stop pending steps.
    func updateNSView(_ view: WKWebView, context: Context) {
        context.coordinator.checkPermission(test)
    }

    static func dismantleNSView(_ view: WKWebView, coordinator: Coordinator) {
        coordinator.invalidate()
        view.stopLoading()
        view.navigationDelegate = nil
        view.uiDelegate = nil
    }

    private final class Canvas: WKWebView {
        override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { [] }
        override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { [] }
        override func performDragOperation(_ sender: NSDraggingInfo) -> Bool { false }
        override func menu(for event: NSEvent) -> NSMenu? { nil }
    }

    @MainActor final class Coordinator: NSObject, WKURLSchemeHandler, WKNavigationDelegate, WKUIDelegate {
        static let scheme = "yorunge-preview"
        private let origin = UUID().uuidString.lowercased()
        private let source: PreviewWeb
        private var document: URL?
        private var active = true
        private var loading = false
        private var assets = [ObjectIdentifier: Task<Void, Never>]()
        private var remainingRequests = 128
        private var remainingBytes = 24 * 1024 * 1024
        private var testRun: PreviewTestRun?

        init(_ source: PreviewWeb) { self.source = source }

        // Block other schemes independently of CSP, including loopback URLs.
        // Only this static ruleset is cached. Preview data never enters it.
        private static let rules = """
        [
          {"trigger":{"url-filter":".*"},"action":{"type":"block"}},
          {"trigger":{"url-filter":"^yorunge-preview://"},"action":{"type":"ignore-previous-rules"}}
        ]
        """
        private static let basePolicy = [
            "default-src 'none'", "sandbox allow-scripts", "base-uri 'none'",
            "frame-ancestors 'none'", "frame-src 'none'", "worker-src 'none'",
            "form-action 'none'", "connect-src 'none'", "object-src 'none'"
        ]
        private static let inlinePolicy = (basePolicy + [
            "script-src 'unsafe-inline'", "style-src 'unsafe-inline'"
        ]).joined(separator: "; ")
        private static let policy = (basePolicy + [
            "script-src 'unsafe-inline' yorunge-preview:",
            "style-src 'unsafe-inline' yorunge-preview:",
            "img-src yorunge-preview: data:"
        ]).joined(separator: "; ")

        func start(_ view: WKWebView) {
            guard active, document == nil else { return }
            var parts = URLComponents()
            parts.scheme = Self.scheme
            parts.host = origin
            parts.path = "/" + (source.root == nil ? "index.html" : source.path)
            document = parts.url
            if let test = source.test {
                guard let document, source.root?.isFileURL == true, source.path == test.path else {
                    active = false
                    let source = source
                    Task { @MainActor in
                        let message = "Test için onaylanan proje dosyası açılamadı."
                        source.onState(message)
                        source.onResult(false, message)
                    }
                    return
                }
                testRun = PreviewTestRun(test: test, view: view, url: document,
                                         onStep: source.onStep, onFrames: source.onFrames, onResult: source.onResult)
                testRun?.startDeadline { [weak self] in
                    self?.failed("Test süresi doldu. Önizlemeyi yeniden açabilirsin.")
                }
            }
            WKContentRuleListStore.default().compileContentRuleList(
                forIdentifier: "local.yorunge.preview.offline.v1", encodedContentRuleList: Self.rules
            ) { [weak self, weak view] rules, _ in
                guard let self, self.active, let view else { return }
                guard let rules, let document = self.document else {
                    self.failed("Çevrimdışı önizleme hazırlanamadı.")
                    return
                }
                view.configuration.userContentController.add(rules)
                self.loading = true
                view.load(URLRequest(url: document, cachePolicy: .reloadIgnoringLocalCacheData))
            }
        }

        func invalidate() {
            active = false
            testRun?.finish(false, "Önizleme kapatıldı. Test iptal edildi.")
            assets.values.forEach { $0.cancel() }
            assets.removeAll()
        }

        func checkPermission(_ test: PreviewTest?) {
            if source.test != test {
                testRun?.finish(false, "Önizleme testi iptal edildi.")
            }
        }

        private func failed(_ message: String) {
            guard active else { return }
            testRun?.finish(false, message)
            invalidate()
            source.onState(message)
        }

        func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
            guard active, task.request.httpMethod == "GET", let url = task.request.url,
                  url.scheme == Self.scheme, url.host == origin, url.port == nil,
                  url.user == nil, url.password == nil else {
                task.didFailWithError(URLError(.noPermissionsToReadFile))
                return
            }
            if url == document {
                respond(task, url, "text/html", source.html)
                return
            }
            let path = String(url.path(percentEncoded: false).dropFirst())
            // Standalone tests only receive the approved HTML bytes, even
            // when a script attempts to load a new project resource later.
            guard !source.standalone, let root = source.root, remainingRequests > 0, remainingBytes > 0,
                  !path.isEmpty, !path.hasPrefix("/"), !path.contains("\\"),
                  !path.split(separator: "/").contains(".."),
                  let mime = PreviewFiles.mimeType(for: path),
                  ["text/css", "text/javascript", "image/png", "image/jpeg",
                   "image/gif", "image/webp"].contains(mime) else {
                task.didFailWithError(URLError(.resourceUnavailable))
                return
            }
            remainingRequests -= 1
            let id = ObjectIdentifier(task)
            assets[id] = Task { [weak self] in
                let data = await Task.detached(priority: .userInitiated) {
                    try? PreviewFiles.read(root: root, path: path)
                }.value
                guard let self, self.active, !Task.isCancelled,
                      self.assets.removeValue(forKey: id) != nil else { return }
                guard let data, data.count <= self.remainingBytes else {
                    task.didFailWithError(URLError(.resourceUnavailable))
                    return
                }
                self.remainingBytes -= data.count
                self.respond(task, url, mime, data)
            }
        }

        func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
            assets.removeValue(forKey: ObjectIdentifier(task))?.cancel()
        }

        private func respond(_ task: WKURLSchemeTask, _ url: URL, _ mime: String, _ bytes: Data) {
            // An HTTP-style response provides CSP before the first HTML byte.
            var headers = [
                "Content-Type": mime + (mime.hasPrefix("text/") ? "; charset=utf-8" : ""),
                "Content-Length": String(bytes.count), "Cache-Control": "no-store",
                "Content-Security-Policy": source.standalone ? Self.inlinePolicy : Self.policy,
                "X-Content-Type-Options": "nosniff",
                "Referrer-Policy": "no-referrer", "X-DNS-Prefetch-Control": "off",
                "Permissions-Policy": "camera=(), microphone=(), geolocation=(), display-capture=(), fullscreen=(), payment=()"
            ]
            if mime != "text/html" { headers["Access-Control-Allow-Origin"] = "null" }
            guard let response = HTTPURLResponse(url: url, statusCode: 200,
                                                 httpVersion: "HTTP/1.1", headerFields: headers) else {
                task.didFailWithError(URLError(.badServerResponse))
                return
            }
            task.didReceive(response)
            task.didReceive(bytes)
            task.didFinish()
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let allowed = active && loading && action.targetFrame?.isMainFrame == true
                && !action.shouldPerformDownload && action.request.url == document
                && action.request.httpMethod == "GET"
            if allowed { loading = false }
            decisionHandler(allowed ? .allow : .cancel)
        }

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                     decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            let allowed = active && response.isForMainFrame && response.canShowMIMEType
                && response.response.url == document && response.response.mimeType == "text/html"
            decisionHandler(allowed ? .allow : .cancel)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard active else { return }
            // Legacy calculators accept keystrokes. Only send a single
            // numeric operation, never the original natural-language prompt.
            if source.test==nil,let keys=source.calculatorKeys,keys.count<=64,
               keys.range(of:#"^[0-9]+(?:\.[0-9]+)?(?:[+*/-][0-9]+(?:\.[0-9]+)?=)?$"#,options:.regularExpression) != nil {
                webView.callAsyncJavaScript("""
                    for (const digit of keys) {
                        const key = digit === '=' ? 'Enter' : digit;
                        document.body.dispatchEvent(new KeyboardEvent('keydown',{key,bubbles:true,cancelable:true}));
                    }
                    """,arguments:["keys":keys],in:nil,in:.page,completionHandler:nil)
            }
            source.onState(nil)
            testRun?.pageReady()
        }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            failed("Önizleme yüklenemedi. Dosyayı kontrol edip yeniden dene.")
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            failed("Önizleme başlatılamadı. Yeniden dene.")
        }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            failed("Önizleme durdu. Yeniden çalıştırabilirsin.")
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { nil }
        func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                     initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                     decisionHandler: @escaping (WKPermissionDecision) -> Void) { decisionHandler(.deny) }
        func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) { completionHandler(nil) }
        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) { completionHandler() }
        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) { completionHandler(false) }
        func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) { completionHandler(nil) }
    }
}

/// Only the approved run can drive its own web view. Neither selectors nor
/// script bodies are accepted as arguments. Only a visual run may return
/// rendered pixels, never DOM contents, JavaScript results or host windows.
@MainActor private final class PreviewTestRun {
    private let test: PreviewTest
    private weak var view: WKWebView?
    private let url: URL
    private let onStep: (Int) -> Void
    private let onFrames: ([Data]) -> Void
    private var before: Data?
    private var result: ((Bool, String) -> Void)?
    private var deadline: Task<Void, Never>?
    private var delay: Task<Void, Never>?
    private var index = -1

    init(test: PreviewTest, view: WKWebView, url: URL,
         onStep: @escaping (Int) -> Void, onFrames: @escaping ([Data]) -> Void,
         onResult: @escaping (Bool, String) -> Void) {
        self.test = test
        self.view = view
        self.url = url
        self.onStep = onStep
        self.onFrames = onFrames
        self.result = onResult
    }

    func startDeadline(_ timeout: @escaping () -> Void) {
        deadline = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(35)) } catch { return }
            if self?.result != nil { timeout() }
        }
    }

    func finish(_ success: Bool, _ message: String, frames: [Data] = []) {
        guard let callback = result else { return }
        result = nil
        before = nil
        deadline?.cancel()
        delay?.cancel()
        if test.visual, frames.count == 2 {
            // Snapshot completions are on the main thread. Publish the pair and
            // its verdict together, with no pending frames after cancellation.
            onFrames(frames)
            callback(success, message)
            return
        }
        // Dismantling a panel can happen during a SwiftUI state update.
        Task { @MainActor in callback(success, message) }
    }

    func pageReady() {
        guard index == -1, result != nil else { return }
        if test.visual {
            schedule(.milliseconds(235)) { run in
                run.capture { run, jpeg in
                    run.before = jpeg
                    run.advance()
                }
            }
        } else {
            advance()
        }
    }

    // Called on completed steps and test assertion failures, not on loss of
    // consent, a closed panel, a navigation failure or a deadline.
    private func conclude(_ success: Bool, _ message: String) {
        guard test.visual else { finish(success, message); return }
        schedule(.milliseconds(200)) { run in
            run.capture { run, jpeg in
                guard let before = run.before else {
                    run.finish(false, "Önizlemenin ilk karesi alınamadı.")
                    return
                }
                run.finish(success, message, frames: [before, jpeg])
            }
        }
    }

    private func capture(_ receive: @escaping (PreviewTestRun, Data) -> Void) {
        guard result != nil, test.visual else { return }
        guard let view, view.url == url, !view.isLoading, view.bounds.width >= 1, view.bounds.height >= 1 else {
            finish(false, "Önizleme görünür değil. Görüntü alınamadı.")
            return
        }
        let config = WKSnapshotConfiguration()
        config.rect = view.bounds
        config.afterScreenUpdates = true
        let scale = min(1, 1000 / max(view.bounds.width, view.bounds.height))
        config.snapshotWidth = NSNumber(value: Double(view.bounds.width * scale))
        let position = index
        view.takeSnapshot(with: config) { [weak self, weak view] image, error in
            guard let self, self.result != nil, self.index == position else { return }
            guard error == nil, let view, view.url == self.url, !view.isLoading,
                  let image, let jpeg = Self.normalizedJPEG(image) else {
                self.finish(false, "Önizleme görüntüsü alınamadı. Test doğrulanmadı.")
                return
            }
            receive(self, jpeg)
        }
    }

    private static func normalizedJPEG(_ frame: NSImage) -> Data? {
        guard let pixels = frame.cgImage(forProposedRect: nil, context: nil, hints: nil),
              pixels.width > 0, pixels.height > 0, let srgb = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let scale = min(1, 1000 / Double(max(pixels.width, pixels.height)))
        let w = max(1, Int(Double(pixels.width) * scale)), h = max(1, Int(Double(pixels.height) * scale))
        guard let canvas = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: srgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        canvas.setFillColor(gray: 1, alpha: 1)
        canvas.fill(rect)
        canvas.interpolationQuality = .high
        canvas.draw(pixels, in: rect)
        guard let image = canvas.makeImage() else { return nil }
        for quality in [0.85, 0.65, 0.45, 0.3] {
            let bytes = NSMutableData()
            guard let writer = CGImageDestinationCreateWithData(bytes, UTType.jpeg.identifier as CFString, 1, nil)
            else { return nil }
            let options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality,
                                           kCGImageDestinationEmbedThumbnail: false]
            CGImageDestinationAddImage(writer, image, options as CFDictionary)
            guard CGImageDestinationFinalize(writer), bytes.length > 0 else { return nil }
            if bytes.length <= 400 * 1024 { return bytes as Data }
        }
        return nil
    }

    private func advance() {
        guard result != nil else { return }
        index += 1
        guard index < test.steps.count else {
            let message = test.steps.contains(where: { $0.action == "expect" })
                ? "Önizleme testi geçti. \(index) adım tamamlandı."
                : "\(index) adım uygulandı. Görsel sonuç henüz doğrulanmadı."
            conclude(true, message)
            return
        }
        onStep(index + 1)
        let step = test.steps[index]
        if let seconds = step.seconds {
            schedule(.seconds(seconds)) { $0.advance() }
        } else {
            // Keep short transitions legible and allow the view to lay out.
            schedule(.milliseconds(210)) { $0.perform(step, retries: 5) }
        }
    }

    private func schedule(_ duration: Duration, _ action: @escaping (PreviewTestRun) -> Void) {
        delay = Task { [weak self] in
            do { try await Task.sleep(for: duration) } catch { return }
            guard let self, self.result != nil else { return }
            action(self)
        }
    }

    private func perform(_ step: PreviewTest.Step, retries: Int, release: Bool = false) {
        guard result != nil else { return }
        guard let view, view.url == url else {
            finish(false, "Test sırasında önizleme değişti.")
            return
        }
        let position = index
        let args: [String: Any] = ["action": step.action, "label": step.text ?? "",
                                    "nx": step.x ?? 0, "ny": step.y ?? 0, "release": release]
        view.callAsyncJavaScript(Self.check, arguments: args,
                                 in: nil, in: .defaultClient) { [weak self] response in
            guard let self, self.result != nil, self.index == position else { return }
            let n = position + 1
            switch (try? response.get()) as? Int {
            case 1 where step.action == "key" && !release:
                self.schedule(.milliseconds(140)) { $0.perform(step, retries: 0, release: true) }
            case 1:
                self.advance()
            case 0 where retries > 0:
                self.schedule(.milliseconds(150)) { $0.perform(step, retries: retries - 1) }
            case 0:
                let reason = step.action == "click" ? "Tıklanabilir düğme bulunamadı." : "Beklenen metin görünmüyor."
                self.conclude(false, "\(n). adım başarısız. \(reason)")
            case 2:
                self.conclude(false, "\(n). adım durduruldu. Aynı adlı birden çok düğme var.")
            default:
                self.conclude(false, "\(n). adım önizlemede doğrulanamadı.")
            }
        }
    }

    // WebKit's isolated client world has its own JS globals and prototypes.
    // All strings from the model arrive via the WebKit argument dictionary.
    // Return only a small status code, never text from the page or JS errors.
    private static let check = #"""
    const clean = s => (s || '').normalize('NFC').replace(/\s+/gu, ' ').trim();
    const target = clean(label);
    if (!document.body) return 3;
    if (action === 'observe') return 1;
    // Synthetic events exist solely inside this offline document. No selectors,
    // event names, modifiers or arbitrary keyboard input come from the model.
    const allowed = element => element && !element.isContentEditable &&
        !element.closest('input,select,option,textarea,a[href],form,iframe,[inert],:disabled,[aria-disabled="true"]');
    if (action === 'key') {
        const el = document.activeElement || document.body;
        if (!allowed(el)) return 3;
        const key = label === 'Space' ? ' ' : label;
        const code = label.length === 1 ? 'Key' + label.toUpperCase() : label;
        const keyCode = {ArrowUp:38,ArrowDown:40,ArrowLeft:37,ArrowRight:39,
                         Space:32,Enter:13,a:65,d:68,w:87,s:83}[label];
        if (!keyCode) return 3;
        el.dispatchEvent(new KeyboardEvent(release ? 'keyup' : 'keydown',
            {key, code, keyCode, which:keyCode, bubbles:true, cancelable:true, composed:true, view:window}));
        return 1;
    }
    if (action === 'tap') {
        const x = Math.round((innerWidth - 1) * nx / 1000);
        const y = Math.round((innerHeight - 1) * ny / 1000);
        const el = document.elementFromPoint(x, y);
        if (!allowed(el)) return 3;
        for (let node = el; node; node = node.parentElement) {
            const style = getComputedStyle(node);
            if (style.visibility !== 'visible' || Number(style.opacity) < 0.01) return 3;
        }
        const dispatch = (name, buttons) => {
            const options = {clientX:x,clientY:y,button:0,buttons,bubbles:true,cancelable:true,composed:true,
                             view:window,detail:1,pointerId:1,pointerType:'mouse',isPrimary:true};
            const EventType = name.startsWith('pointer') ? PointerEvent : MouseEvent;
            return el.dispatchEvent(new EventType(name,options));
        };
        dispatch('pointermove',0); dispatch('mousemove',0);
        const mouse = dispatch('pointerdown',1);
        if (mouse && dispatch('mousedown',1) && el instanceof HTMLElement && el.tabIndex >= 0)
            el.focus({preventScroll:true});
        dispatch('pointerup',0);
        if (mouse) dispatch('mouseup',0);
        dispatch('click',0);
        return 1;
    }
    if (!target) return 3;
    const visible = (element, rect, allowChild = false) => {
        const l = Math.max(0, rect.left), r = Math.min(innerWidth, rect.right);
        const t = Math.max(0, rect.top), b = Math.min(innerHeight, rect.bottom);
        if (r-l < 1 || b-t < 1) return false;
        for (let parent = element; parent; parent = parent.parentElement) {
            const style = getComputedStyle(parent);
            if (style.visibility !== 'visible' || style.display === 'none' ||
                style.contentVisibility === 'hidden' || Number(style.opacity) < 0.01 ||
                parent.inert || parent.getAttribute('aria-hidden') === 'true') return false;
        }
        const top = document.elementFromPoint((l+r)/2, (t+b)/2);
        return top === element || (allowChild && top && element.contains(top));
    };
    if (action === 'click') {
        let found;
        const buttons = document.querySelectorAll('button, input[type="button"]');
        if (buttons.length > 1000) return 3;
        for (const button of buttons) {
            if (button.matches(':disabled,[aria-disabled="true"]') ||
                (button.form && button.type !== 'button') ||
                (clean(button.getAttribute('aria-label')) !== target &&
                 clean(button instanceof HTMLInputElement ? button.value : button.innerText) !== target) ||
                !visible(button,button.getBoundingClientRect(),true)) continue;
            if (found) return 2;
            found = button;
        }
        if (!found) return 0;
        HTMLElement.prototype.click.call(found);
        return 1;
    }
    if (action !== 'expect') return 3;
    const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    const range = document.createRange();
    let count = 0;
    for (let node; (node = walker.nextNode()); ) {
        if (++count > 10000) return 3;
        const item = node.parentElement;
        if (!item || item.matches('script,style,template,noscript')) continue;
        const value = clean(node.data);
        // An expected counter of "1" must not pass on "15".
        if (/^\d+$/.test(target) ? value !== target : !value.includes(target)) continue;
        range.selectNodeContents(node);
        if (visible(item, range.getBoundingClientRect())) return 1;
    }
    return 0;
    """#
}
