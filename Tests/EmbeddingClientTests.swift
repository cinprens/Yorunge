import Foundation

@main struct EmbeddingClientTests {
    static func reject<T>(_ operation: @autoclosure () throws -> T) {
        do { _ = try operation(); fatalError("Invalid input or response accepted") }
        catch let issue as Problem { precondition(!issue.localizedDescription.contains("private-test")) }
        catch { fatalError("Unexpected error type") }
    }

    static func main() async throws {
        typealias Client = EmbeddingClient
        let input = ["İşi hızlandır", "Dosya bul 🔎"]
        let request = try Client.request(input)
        precondition(request.url?.absoluteString == "http://127.0.0.1:1234/v1/embeddings")
        precondition(request.httpMethod == "POST" && !request.httpShouldHandleCookies)
        precondition(request.value(forHTTPHeaderField:"Authorization") == nil)
        precondition(request.value(forHTTPHeaderField:"Content-Type") == "application/json")
        let payload = try JSONSerialization.jsonObject(with:request.httpBody!) as! [String:Any]
        precondition(payload.count == 2 && payload["model"] as? String == "text-embedding-bge-m3")
        precondition(payload["input"] as? [String] == input)
        reject(try Client.request([]))
        reject(try Client.request(["\n \t"]))
        reject(try Client.request([String(repeating:"ü",count:4097)]))
        reject(try Client.request(Array(repeating:"test",count:Client.batchSize+1)))

        let zeros = Array(repeating:Float.zero,count:1024)
        func row(_ index: Int, _ values: [Float]) -> [String:Any] {
            ["index":index,"embedding":values]
        }
        func reply(_ rows: [[String:Any]], model: String = Client.model) -> Data {
            try! JSONSerialization.data(withJSONObject:["data":rows,"model":model])
        }
        var a=zeros, b=zeros
        a[0] = 3; a[1] = -4; b[1023] = 0.01
        let first = row(0,a), second = row(1,b)
        let output = try Client.decode(reply([second,first]),status:200,count:2)
        precondition(output.count == 2 && output[0].count == 1024 && output[1].count == 1024)
        precondition(output[0][0] == 0.6 && output[0][1] == -0.8 && output[1][1023] == 1)
        for rows in [[first],[first,first],[row(-1,b),first],[first,row(2,b)],
                     [first,row(1,zeros)],[first,row(1,[1])],[first,row(1,b + [1])]] {
            reject(try Client.decode(reply(rows),status:200,count:2))
        }
        reject(try Client.decode(reply([first],model:"other"),status:200,count:1))
        let invalidNumber = String(decoding:reply([first]),as:UTF8.self)
            .replacingOccurrences(of:"-4",with:"1e999")
        reject(try Client.decode(Data(invalidNumber.utf8),status:200,count:1))
        for status in [200,301,307,401,403,500] {
            reject(try Client.decode(Data("private-test".utf8),status:status,count:1))
        }
        reject(try Client.decode(reply([first]),status:307,count:1))
        let empty = try await Client().embed([])
        precondition(empty.isEmpty)
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            do { _ = try await Client().embed([]); fatalError("Cancellation ignored") }
            catch is CancellationError {}
        }
        try await cancelled.value
        print("OK BGE-M3 loopback request, response validation, ordering, normalization and cancellation")
    }
}
