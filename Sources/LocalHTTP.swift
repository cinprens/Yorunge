import Foundation

struct Problem: LocalizedError {
    var errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
struct Endpoint: Equatable {
    let url: URL
    var onThisMac: Bool { url.host == "127.0.0.1" }
    init(_ address: String) throws {
        var raw = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.contains("://") { raw = "http://" + raw }
        guard let u = URLComponents(string: raw), u.scheme == "http", let host = u.host,
              u.user == nil, u.password == nil, u.query == nil, u.fragment == nil,
              ["","/","/v1","/v1/"].contains(u.path), (1...65535).contains(u.port ?? 1234) else {
            throw Problem("Bir HTTP adresi gir. Örnek 127.0.0.1:1234")
        }
        let h = host == "localhost" ? "127.0.0.1" : host
        let b = h.split(separator:".").compactMap { UInt8($0) }
        guard b.count == 4, b.map({String($0)}).joined(separator: ".") == h,
              h == "127.0.0.1" || b[0] == 10 || (b[0] == 192 && b[1] == 168) || (b[0] == 172 && (16...31).contains(b[1])),
              let base = URL(string:"http://\(h):\(u.port ?? 1234)") else {
            throw Problem("Yalnızca bu Mac veya özel ağdaki bir IPv4 adresini kullanabilirsin.")
        }
        url = base
    }
    func request(_ path: String, timeout: TimeInterval) -> URLRequest {
        var r = URLRequest(url: url.appendingPathComponent("v1").appendingPathComponent(path), cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:timeout)
        r.setValue("application/json",forHTTPHeaderField:"Accept")
        return r
    }
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]
        config.httpShouldSetCookies = false
        config.urlCache = nil
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }()
    func models() async throws -> [String] {
        let (data, response) = try await Self.session.data(for:request("models",timeout:4))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Problem(status == 401 ? "Sunucu kimlik doğrulaması istiyor." : "Model listesi alınamadı (HTTP \(status)).") }
        struct Item: Decodable { let id: String }
        struct Catalog: Decodable { let data:[Item] }
        let ids = try JSONDecoder().decode(Catalog.self,from:data).data.map(\.id).filter { id in
            !id.isEmpty && id.count < 180 && !["embed", "minilm","bge-","modernbert","whisper","rerank","-asr","-tts","speech-to-text"].contains(where:id.lowercased().contains)
        }
        return Set(ids).sorted { a,b in
            let q = a.lowercased().contains("qwen")
            if q != b.lowercased().contains("qwen") { return q }
            return a.localizedStandardCompare(b) == .orderedAscending
        }
    }
}
private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}
