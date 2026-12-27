import Foundation
import Security

struct UnslothAddress {
    let address: String
    let base: URL
    var insecureLAN:Bool { base.scheme == "http" && base.host != "127.0.0.1" }

    init(_ raw:String) throws {
        var text = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        if !text.contains("://") {text = "http://" + text}
        let invalid = Problem("Unsloth için bu Mac’in veya özel ağdaki bir cihazın IP adresini ve portunu gir. Adres /v1 ile bitebilir.")
        guard text.utf8.count < 128,
              let pieces = URLComponents(string:text),
              let scheme=pieces.scheme, ["http","https"].contains(scheme),
              let host=pieces.host, let port=pieces.port, (1...65535).contains(port),
              pieces.user==nil, pieces.password==nil, pieces.fragment==nil, pieces.query==nil,
              ["","/","/v1","/v1/"].contains(pieces.percentEncodedPath),
              !text.contains("%"), !text.contains("\\") else { throw invalid }
        // Reuse Yörünge's exact private IPv4 and loopback allowlist for both schemes.
        guard let ip = (try? Endpoint("http://\(host):\(port)"))?.url.host,
              let url = URL(string:"\(scheme)://\(ip):\(port)/v1") else {throw invalid}
        self.base=url
        self.address=url.absoluteString
    }
}

struct UnslothProfile:Codable {
    let address:String
    let model:String
    // Single non-synchronizing item. The public metadata and corresponding key are
    // replaced together. Reading status requests attributes, never the value.
    private static let item:[String:Any] = [
        kSecClass as String:kSecClassGenericPassword,
        kSecAttrService as String:"local.yorunge.unsloth",
        kSecAttrAccount as String:"studio",
        kSecAttrSynchronizable as String:false
    ]
    private static let unavailable = Problem("Unsloth bağlantısı kayıtlı değil veya Anahtar Zinciri kilitli. Bağlantı ayarlarını kontrol et.")

    static func validID(_ id:String) -> Bool {
        !id.isEmpty && id.utf8.count <= 180 && !id.hasPrefix("-") &&
        id == id.trimmingCharacters(in:.whitespacesAndNewlines) &&
        id.unicodeScalars.allSatisfy{!CharacterSet.controlCharacters.contains($0) && !$0.properties.isDefaultIgnorableCodePoint}
    }

    static func save(server:UnslothAddress, model:String, key:String) throws {
        _ = try UnslothAPI(server:server,key:key)
        guard validID(model), !model.contains(key) else {throw Problem("Geçersiz model adı.")}
        let meta = try JSONEncoder().encode(UnslothProfile(address:server.address,model:model))
        let fields:[String:Any] = [kSecAttrGeneric as String:meta, kSecValueData as String:Data(key.utf8),
                                    kSecAttrLabel as String:"Yörünge · Unsloth"]
        var status=SecItemAdd(item.merging(fields){_,v in v} as CFDictionary,nil)
        if status==errSecDuplicateItem {status=SecItemUpdate(item as CFDictionary,fields as CFDictionary)}
        guard status==errSecSuccess else {throw Problem("Anahtar Zinciri kaydedemedi (\(status)).")}
    }
    private static func find(includeSecret:Bool) throws -> (UnslothProfile,Data?) {
        var query=item
        query[kSecReturnAttributes as String]=true
        if includeSecret {query[kSecReturnData as String]=true}
        query[kSecMatchLimit as String]=kSecMatchLimitOne
        var match:CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary,&match)==errSecSuccess,
              let result=match as? [String:Any], let meta=result[kSecAttrGeneric as String] as? Data,
              let p=try? JSONDecoder().decode(Self.self,from:meta),
              (try? UnslothAddress(p.address))?.address==p.address, validID(p.model)
        else {throw unavailable}
        return (p,result[kSecValueData as String] as? Data)
    }
    static func load() throws -> Self {try find(includeSecret:false).0}
    static func client(expected:Self) throws -> UnslothAPI {
        let (current,data) = try find(includeSecret:true)
        guard expected.address==current.address, expected.model==current.model else {
            throw Problem("Unsloth bağlantısı değişti. Yeni bir sohbet aç.")
        }
        guard let data, let key=String(data:data,encoding:.utf8) else {throw unavailable}
        return try UnslothAPI(server:UnslothAddress(current.address),key:key)
    }
}

struct UnslothAPI {
    let server:UnslothAddress
    private let key:String
    init(server:UnslothAddress,key:String) throws {
        guard !key.isEmpty, key.utf8.count <= 4096, key.utf8.allSatisfy({$0 > 32 && $0 < 127}) else {
            throw Problem("Yalnızca API anahtarını gir. Boşluk veya Bearer ön eki ekleme.")
        }
        self.server=server
        self.key=key
    }
    private func request(_ path:String) -> URLRequest {
        var r=URLRequest(url:server.base.appendingPathComponent(path),cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:path=="models" ? 12:240)
        r.setValue("Bearer " + key,forHTTPHeaderField:"Authorization")
        r.setValue("application/json",forHTTPHeaderField:"Accept")
        return r
    }
    private func checked(_ response:URLResponse, _ url:URL?) throws {
        guard let http=response as? HTTPURLResponse, response.url==url else {throw Problem("Unsloth bağlantısı doğrulanamadı.")}
        switch http.statusCode {
        case 200:return
        case 301...308:throw Problem("Unsloth yönlendirmesi engellendi. Sunucunun doğrudan API adresini kullan.")
        case 401,403:throw Problem("Unsloth anahtarı kabul edilmedi. Anahtarı ve model erişim iznini kontrol et.")
        case 404:throw Problem("Unsloth API yolu veya seçilen model bulunamadı.")
        default:throw Problem("Unsloth yanıtı alınamadı (HTTP \(http.statusCode)).")
        }
    }
    func modelInfo(_ model:String) async throws -> ModelFeatures {
        let r=request("models")
        let (data,resp)=try await Endpoint.session.data(for:r)
        try checked(resp,r.url)
        return try ModelFeatures.parse(data,model:model)
    }
    func models() async throws -> [String] {
        do {
            let r=request("models")
            let (data,resp)=try await Endpoint.session.data(for:r)
            try checked(resp,r.url)
            struct Model:Decodable {let id:String}
            struct List:Decodable {let data:[Model]}
            guard data.count<=2_097_152, let list=try? JSONDecoder().decode(List.self,from:data) else {
                throw Problem("Model listesi okunamadı. OpenAI uyumlu /v1 adresini kontrol et.")
            }
            var seen=Set<String>()
            let ids=list.data.map(\.id).filter{UnslothProfile.validID($0) && !$0.contains(key) && seen.insert($0).inserted}
            guard !ids.isEmpty else {throw Problem("Unsloth model döndürmedi. Sunucuda sohbet modelini yükle.")}
            return ids
        } catch let err as Problem {throw err}
        catch {throw Problem("Unsloth’a bağlanılamadı. Adresi, portu, ağ iznini ve varsa TLS sertifikasını kontrol et.")}
    }
    // Do not return upstream error bodies or headers to the CLI. Only API data
    // accepted for this model can leave the process that owns the key.
    func chat(_ body:Data,model:String,send:(Data) throws -> Void) async throws {
        guard body.count <= 16_777_216,
              let obj=try? JSONSerialization.jsonObject(with:body) as? [String:Any],
              obj["model"] as? String == model, obj["messages"] is [Any] else {throw Problem("Unsloth model veya istek bilgisi geçersiz.")}
        let streaming = obj["stream"] as? Bool == true
        var r=request("chat/completions")
        r.httpMethod="POST"
        r.setValue("application/json",forHTTPHeaderField:"Content-Type")
        r.setValue(streaming ? "text/event-stream" : "application/json",forHTTPHeaderField:"Accept")
        r.httpBody=body
        if !streaming {
            let (data,resp)=try await Endpoint.session.data(for:r)
            try checked(resp,r.url)
            guard data.count <= 16_777_216, !String(decoding:data,as:UTF8.self).contains(key),
                  let json=try? JSONSerialization.jsonObject(with:data) as? [String:Any], json["choices"] is [Any]
            else {throw Problem("Geçersiz sohbet yanıtı.")}
            try send(data)
            return
        }
        let (stream,resp)=try await Endpoint.session.bytes(for:r)
        try checked(resp,r.url)
        var finished=false
        for try await line in stream.lines {
            guard line.hasPrefix("data:") else {continue}
            let text=line.dropFirst(5).trimmingCharacters(in:.whitespaces)
            if text=="[DONE]" {
                try send(Data("data: [DONE]\n\n".utf8))
                return
            }
            guard text.utf8.count <= 4_194_304, !text.contains(key),
                  let obj=try? JSONSerialization.jsonObject(with:Data(text.utf8)) as? [String:Any],
                  obj["error"]==nil, let choices=obj["choices"] as? [[String:Any]] else {
                throw Problem("Unsloth akışı geçersiz veya hata döndürdü.")
            }
            if choices.contains(where:{$0["finish_reason"] is String}) {finished=true}
            try send(Data(("data: "+text+"\n\n").utf8))
        }
        guard finished else {throw Problem("Unsloth yanıtı kesildi.")}
        try send(Data("data: [DONE]\n\n".utf8))
    }
}
