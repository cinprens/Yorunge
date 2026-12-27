import Foundation
import Darwin
import JavaScriptCore

/// A single request, one fresh JavaScriptCore global context, a single native
/// reply. No project root, application object, URL loader or callback is added
/// to the realm. The caller also enforces a wall deadline on the whole process.
@main
private enum FactoryEngine {
    private static let wireLimit = 128 * 1024
    private static let outputLimit = 16 * 1024
    private static let replyLock = NSLock()

    private static func finish(_ key:String, _ message:String) -> Never {
        // The watchdog and the evaluation thread race only at this gate.
        // Exit directly after writing. No JS tasks or finalizers may run later.
        replyLock.lock()
        guard var data = try? JSONEncoder().encode([key:message]) else {_exit(1)}
        data.append(10)
        data.withUnsafeBytes { raw in
            guard let start = raw.baseAddress else {_exit(1)}
            var sent = 0
            while sent < raw.count {
                let n = Darwin.write(STDOUT_FILENO,start.advanced(by:sent),raw.count-sent)
                if n < 0 && errno == EINTR {continue}
                guard n > 0 else {_exit(1)}
                sent += n
            }
        }
        _exit(0)
    }

    private static func reject(_ message:String) -> Never {finish("error",message)}

    private static func isolate() {
        // These libSystem sandbox.h declarations are not in Darwin's Swift
        // module. Missing API, an unavailable profile or nesting all fail closed.
        typealias Install = @convention(c) (UnsafePointer<CChar>,UInt64,UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> Int32
        guard let system = dlopen(nil, RTLD_NOW),
              let install = dlsym(system,"sandbox_init"),
              let profile = dlsym(system,"kSBXProfilePureComputation"),
              unsafeBitCast(install,to:Install.self)(profile.assumingMemoryBound(to:CChar.self),1,nil) == 0
        else {reject("macOS koruması kurulamadı. Araç çalıştırılmadı.")}
    }

    private static func setLimit(_ resource:Int32,_ value:rlim_t) -> Bool {
        var limit = rlimit()
        guard getrlimit(resource,&limit) == 0 else {return false}
        limit.rlim_max = min(value,limit.rlim_max,limit.rlim_cur)
        limit.rlim_cur = limit.rlim_max
        return setrlimit(resource,&limit) == 0
    }

    private static func footprint() -> UInt64? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue:info)/MemoryLayout<integer_t>.size)
        let capacity = Int(count)
        let result = withUnsafeMutablePointer(to:&info) { ptr in
            ptr.withMemoryRebound(to:integer_t.self,capacity:capacity) {
                task_info(mach_task_self_,task_flavor_t(TASK_VM_INFO),$0,&count)
            }
        }
        return result == KERN_SUCCESS ? info.phys_footprint : nil
    }

    private static func watchdog() {
        // macOS does not reliably enforce address-space limits on mapped
        // allocations. Also sample the physical footprint outside the JS VM.
        let deadline = clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) + 800_000_000
        while true {
            if clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) >= deadline {
                reject("Araç süre sınırını aştı.")
            }
            guard let bytes = footprint(), bytes < 96 * 1024 * 1024 else {
                reject("Araç için bellek sınırı aşıldı.")
            }
            usleep(5_000)
        }
    }

    private static func request() -> (String,String) {
        var data = Data()
        var buf = [UInt8](repeating:0,count:8192)
        while true {
            let n = Darwin.read(STDIN_FILENO,&buf,buf.count)
            if n < 0 && errno == EINTR {continue}
            guard n >= 0, data.count + n <= wireLimit else {reject("Araç isteği okunamadı veya çok uzun.")}
            if n == 0 {break}
            data.append(buf,count:n)
        }
        guard String(data:data,encoding:.utf8) != nil,
              let object = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              Set(object.keys) == ["code","args"], let code = object["code"] as? String,
              !code.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty, code.utf8.count <= 6144,
              let args = object["args"] as? [String], (1...6).contains(args.count),
              args.reduce(0,{$0+$1.utf8.count}) <= 8192,
              let encoded = try? JSONEncoder().encode(args) else {
            reject("Araç kodu veya girdileri geçersiz. Kod en çok 6 KiB, 1–6 girdi toplamda en çok 8 KiB olabilir.")
        }
        return (code,String(decoding:encoded,as:UTF8.self))
    }

    // The only non-constant JS source is a *function body*, compiled separately
    // with two fixed parameters. The arguments arrive as a separate JS string
    // and are parsed in a fresh realm before any generated code runs.
    private static let bootstrap = #"""
    (() => {
        "use strict";
        const lock = (obj, key) => Object.defineProperty(obj, key,
            {value:undefined, writable:false, configurable:false});
        for (const fn of [function(){}, async function(){}, function*(){}, async function*(){}]) {
            lock(Object.getPrototypeOf(fn), 'constructor');
        }
        lock(Math, 'random');
        lock(Intl, 'DateTimeFormat');
        for (const key of ['Date','Temporal','console','eval','Function','WebAssembly',
                           'Atomics','SharedArrayBuffer','WeakRef','FinalizationRegistry']) {
            lock(globalThis, key);
        }
        return (run, input) => {
            const args = Object.freeze(JSON.parse(input));
            const isIndex = Number.isInteger;
            const values = args.map(raw => {
                const s = raw.trim();
                if (!/^[+-]?(?:\d+(?:[.,]\d+)?|[.,]\d+)$/.test(s)) return null;
                const value = Number(s.replace(',', '.'));
                if (!Number.isFinite(value) || (value === 0 && /[1-9]/.test(s))) return null;
                return value;
            });
            const num = index => {
                if (!isIndex(index) || index < 0 || index >= values.length || values[index] === null)
                    throw new TypeError();
                return values[index];
            };
            return run(args, num);
        };
    })()
    """#

    private static func jsString(_ text:String) -> JSStringRef {
        Array(text.utf16).withUnsafeBufferPointer {JSStringCreateWithCharacters($0.baseAddress,$0.count)}
    }

    private static func run(_ code:String, _ args:String, in ctx:JSGlobalContextRef) -> String {
        var error: JSValueRef?
        let script = jsString(bootstrap)
        defer {JSStringRelease(script)}
        guard let value = JSEvaluateScript(ctx,script,nil,nil,1,&error), error == nil,
              let invoke = JSValueToObject(ctx,value,&error), error == nil, JSObjectIsFunction(ctx,invoke)
        else {reject("Yerel araç ortamı hazırlanamadı.")}
        JSValueProtect(ctx,invoke)

        let names:[JSStringRef?] = [jsString("args"),jsString("num")]
        let body = jsString("\"use strict\";\n" + code)
        defer {for name in names {JSStringRelease(name)}; JSStringRelease(body)}
        guard let function = JSObjectMakeFunction(ctx,nil,2,names,body,nil,1,&error), error == nil
        else {reject("Araç kodunda yazım hatası var.")}
        JSValueProtect(ctx,function)
        let payload = jsString(args)
        defer {JSStringRelease(payload)}
        let values:[JSValueRef?] = [function,JSValueMakeString(ctx,payload)]
        guard let result = JSObjectCallAsFunction(ctx,invoke,nil,2,values,&error), error == nil else {
            // Never stringify exceptions or objects supplied by the script.
            reject("Araç çalışırken hata oluştu. Girdileri ve sayı biçimini kontrol et.")
        }
        guard JSValueIsString(ctx,result) || (JSValueIsNumber(ctx,result) && JSValueToNumber(ctx,result,nil).isFinite),
              let string = JSValueToStringCopy(ctx,result,&error), error == nil else {
            reject("Araç yalnızca metin veya sonlu bir sayı döndürebilir.")
        }
        defer {JSStringRelease(string)}
        let length = JSStringGetLength(string)
        guard length > 0, length <= outputLimit, let chars = JSStringGetCharactersPtr(string)
        else {reject("Araç sonucu boş veya 16 KiB sınırını aşıyor.")}
        let units = UnsafeBufferPointer(start:chars,count:length)
        let text = String(decoding:units,as:UTF16.self)
        guard text.utf8.count <= outputLimit, text.utf16.elementsEqual(units),
              text.unicodeScalars.allSatisfy({$0 == "\n" || $0 == "\t" ||
                  (!CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0))})
        else {reject("Araç sonucu çok uzun veya geçersiz karakter içeriyor.")}
        return text
    }

    static func main() {
        guard setLimit(RLIMIT_CORE,0), setLimit(RLIMIT_CPU,2) else {reject("Araç sınırları uygulanamadı.")}
        alarm(3)
        let (code,args) = request()
        close(STDIN_FILENO)
        // Initialize framework resources before applying the no-I/O profile.
        // No JavaScript is evaluated before the mandatory sandbox succeeds.
        guard let context = JSGlobalContextCreate(nil) else {reject("Araç için çalışma ortamı açılamadı.")}
        // Load ICU's locale tables now so .toLocaleString("tr-TR") needs no
        // file access when the restricted JavaScript context formats a number.
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier:"tr_TR")
        formatter.numberStyle = .decimal
        _ = formatter.string(from:1234.56)
        _ = setLimit(RLIMIT_AS,256 * 1024 * 1024)
        isolate()
        guard footprint() != nil else {reject("Bellek denetimi başlatılamadı.")}
        var monitor:pthread_t?
        guard pthread_create(&monitor,nil,{_ in FactoryEngine.watchdog(); return nil},nil) == 0
        else {reject("Araç için süre denetimi başlatılamadı.")}
        finish("result",run(code,args,in:context))
    }
}
