import Foundation

/// Separate from the selected chat connection. Never use the chat host,
/// a cloud service, or the Unsloth credential for local memory search.
struct EmbeddingClient: Sendable {
    static let model = "text-embedding-bge-m3"
    static let dimensions = 1024
    static let batchSize = 8

    private struct Response: Decodable {
        struct Row: Decodable { let index: Int; let embedding: [Float] }
        let model: String
        let data: [Row]
    }

    static func request(_ batch: [String]) throws -> URLRequest {
        guard (1...batchSize).contains(batch.count),
              batch.allSatisfy({ $0.utf8.count <= 8192 && !$0.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty })
        else { throw Problem("Arama için daha kısa, boş olmayan bir metin kullan.") }
        var request = try Endpoint("127.0.0.1:1234").request("embeddings", timeout:30)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField:"Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject:["model":model, "input":batch])
        return request
    }

    static func decode(_ data: Data, status: Int, count: Int) throws -> [[Float]] {
        switch status {
        case 200: break
        case 401,403: throw Problem("Bu Mac’teki LM Studio kimlik doğrulaması istiyor. Arama için anahtar gönderilmedi.")
        case 300..<400: throw Problem("Yerel arama isteği başka bir adrese yönlendirilemez.")
        default: throw Problem("LM Studio arama isteğini tamamlayamadı (HTTP \(status)). BGE-M3 modelini kontrol et.")
        }
        let invalid = Problem("LM Studio geçersiz bir BGE-M3 yanıtı döndürdü.")
        guard (1...batchSize).contains(count), data.count <= count * 65536,
              let result = try? JSONDecoder().decode(Response.self, from:data),
              result.model == model, result.data.count == count else {throw invalid}
        var vectors = Array(repeating:[Float](),count:count)
        for row in result.data {
            guard vectors.indices.contains(row.index), vectors[row.index].isEmpty,
                  row.embedding.count == dimensions else {throw invalid}
            let norm = row.embedding.reduce(0.0) { $0 + Double($1) * Double($1) }.squareRoot()
            guard norm.isFinite, norm > 0 else {throw invalid}
            vectors[row.index] = row.embedding.map { Float(Double($0) / norm) }
        }
        return vectors
    }

    func embed(_ input: [String]) async throws -> [[Float]] {
        try Task.checkCancellation()
        var output = [[Float]]()
        for start in stride(from:0, to:input.count, by:Self.batchSize) {
            try Task.checkCancellation()
            let batch = Array(input[start...].prefix(Self.batchSize))
            let request = try Self.request(batch)
            let data: Data, response: URLResponse
            do {
                (data,response) = try await Endpoint.session.data(for:request)
            } catch {
                if Task.isCancelled || (error as? URLError)?.code == .cancelled {throw CancellationError()}
                if (error as? URLError)?.code == .timedOut {throw Problem("BGE-M3 zamanında yanıt vermedi. Model yüklenince tekrar dene.")}
                throw Problem("Bu Mac’te LM Studio’ya ulaşılamadı. Yerel sunucuyu 127.0.0.1:1234 adresinde başlat.")
            }
            try Task.checkCancellation()
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            output += try Self.decode(data, status:status, count:batch.count)
        }
        try Task.checkCancellation()
        return output
    }
}
