import Foundation
import Darwin
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

@main struct ChatImageTests {
    static func picture(_ width: Int, _ height: Int, noise: Bool = false) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        if noise {
            var seed: UInt32 = 123
            let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
            for y in 0..<height {
                for x in 0..<width {
                    let offset = y * context.bytesPerRow + x * 4
                    seed = seed &* 1664525 &+ 1013904223
                    for c in 0..<3 { bytes[offset+c] = UInt8(truncatingIfNeeded: seed >> (8*c+8)) }
                    bytes[offset+3] = 255
                }
            }
        } else {
            context.clear(CGRect(x: 0, y: 0, width: width, height: height))
            context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width/2, height: height))
        }
        return context.makeImage()!
    }

    static func encode(_ image: CGImage, as type: UTType, count: Int = 1,
                       properties: [CFString: Any] = [:]) -> Data {
        let result = NSMutableData()
        let writer = CGImageDestinationCreateWithData(result, type.identifier as CFString, count, nil)!
        for _ in 0..<count { CGImageDestinationAddImage(writer, image, properties as CFDictionary) }
        precondition(CGImageDestinationFinalize(writer))
        return result as Data
    }

    static func main() throws {
        func rejected(_ operation: () throws -> ChatImage, line: UInt = #line) {
            do { _ = try operation(); fatalError("Unexpected image acceptance at \(line)") }
            catch let error as Problem { precondition(!error.localizedDescription.isEmpty) }
            catch { fatalError("Raw error at \(line)") }
        }
        func check(_ photo: ChatImage, _ width: Int, _ height: Int) {
            precondition(photo.width == width && photo.height == height)
            precondition(photo.data.count <= 1536 * 1024 && photo.data.starts(with: [0xff, 0xd8]))
            let source = CGImageSourceCreateWithData(photo.data as CFData, nil)!
            precondition(CGImageSourceGetCount(source) == 1 && CGImageSourceGetType(source) as String? == UTType.jpeg.identifier)
            let pixels = CGImageSourceCreateImageAtIndex(source, 0, nil)!
            precondition(pixels.width == width && pixels.height == height)
        }
        let image = picture(320, 160)
        let marker = "TEST_PRIVATE_ARTIST"
        let jpeg = encode(image, as: .jpeg, properties: [
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFArtist: marker],
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 23.5, kCGImagePropertyGPSLatitudeRef: "N"]
        ])
        precondition(jpeg.range(of: Data(marker.utf8)) != nil)
        let oriented = try ChatImage.load(data: jpeg)
        check(oriented, 160, 320)
        let src = CGImageSourceCreateWithData(oriented.data as CFData, nil)!
        let metadata = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as! [CFString: Any]
        precondition(metadata[kCGImagePropertyGPSDictionary] == nil)
        precondition(oriented.data.range(of: Data(marker.utf8)) == nil)
        precondition((metadata[kCGImagePropertyOrientation] as? Int ?? 1) == 1)
        let png = encode(image, as: .png)
        let decoded = try ChatImage.load(data: png)
        check(decoded, 320, 160)
        // Synthetic half-red, half-transparent HEIC. Encoding a new HEIC
        // requires hardware access not available in all test environments.
        let heic = Data(base64Encoded: """
        AAAAKGZ0eXBoZWljAAAAAG1pZjFNaUhFTWlQcm1pYWZNaUhCaGVpYwAAAoFtZXRhAAAAAAAAACFoZGxyAAAAAAAAAA
        BwaWN0AAAAAAAAAAAAAAAAAAAAACRkaW5mAAAAHGRyZWYAAAAAAAAAAQAAAAx1cmwgAAAAAQAAAA5waXRtAAAAAAAB
        AAAAOGlpbmYAAAAAAAIAAAAVaW5mZQIAAAAAAQAAaHZjMQAAAAAVaW5mZQIAAAEAAgAAaHZjMQAAAAAaaXJlZgAAAA
        AAAAAOYXV4bAACAAEAAQAAAaRpcHJwAAABe2lwY28AAAATY29scm5jbHgAAgACAAaAAAAADGNsbGkAywBAAAAAFGlz
        cGUAAAAAAAAAQAAAACAAAAAJaXJvdAAAAAAQcGl4aQAAAAADCAgIAAAADnBpeGkAAAAAAQgAAAA3YXV4QwAAAAB1cm
        46bXBlZzpoZXZjOjIwMTU6YXV4aWQ6MQAAAAAMAAAACE4BpQQAAf5AAAAAcWh2Y0MBA3AAAACwAAAAAAAe8AD8/fj4
        AAALA6AAAQAXQAEMAf//A3AAAAMAsAAAAwAAAwAecCShAAEAI0IBAQNwAAADALAAAAMAAAMAHqAUIEHBjCOIe5FlU3
        AgIGAIogABAAlEAcBhcshAUyQAAABxaHZjQwEECAAAAL/IAAAAAB7wAPz8+PgAAAsDoAABABdAAQwB//8ECAAAAwC/
        yAAAAwAAHhcCQKEAAQAjQgEBBAgAAAMAv8gAAAMAAB7AUIEHAwwQ4gXuRZVNwICAgCCiAAEACUQBwGHSyEBTJAAAAC
        FpcG1hAAAAAAAAAAIAAQaBAgMFiIQAAgUDBoeJhAAAACxpbG9jAAAAAEQAAAIAAQAAAAEAAAK5AAAAUgACAAAAAQAA
        AwsAAAApAAAAAW1kYXQAAAAAAAAAiwAAAE4oAa+jR0aBfP/92s//9uX7L9AKLcD/+YUX71CP/+A6PNXrH7GFOG8/6D
        6EGVj50pA988pImGnoE8Dbsi6c3A9bu8nXsd7Etf1pgp3X/4AAAAAlKAGvRZSLB2E/i9tct//2BokDJ/yBWbnlLqe0
        /1K2QthCq7E9wA==
        """, options: .ignoreUnknownCharacters)!
        check(try ChatImage.load(data: heic), 64, 32)
        // Solid red rectangle. The system WebP codec is read-only on macOS.
        let webp = Data(base64Encoded: "UklGRkgAAABXRUJQVlA4IDwAAAAQAwCdASogABAAPpE4l0eloyIhMAgAsBIJQBdl0AAQNgAA/u7T3/4DdfFtMv/3OB/3OB/3OB/HM1mAAAA=")!
        check(try ChatImage.load(data: webp), 32, 16)
        check(try ChatImage.load(data: encode(image, as: .tiff)), 320, 160)
        check(try ChatImage.load(data: encode(picture(2400, 1200), as: .png)), 1600, 800)
        check(try ChatImage.load(data: encode(picture(1600, 1600, noise: true), as: .tiff)), 1600, 1600)
        rejected { try ChatImage.load(data: Data()) }
        rejected { try ChatImage.load(data: Data("<svg></svg>".utf8)) }
        rejected { try ChatImage.load(data: jpeg.prefix(40)) }
        rejected { try ChatImage.load(data: encode(picture(16385, 4), as: .png)) }
        rejected { try ChatImage.load(data: encode(image, as: .tiff, count: 2)) }
        rejected { try ChatImage.load(url: URL(string: "https://example.invalid/pic.png")!) }
        rejected { try ChatImage.load(url: URL(string: "file://example.invalid/pic.png")!) }

        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("YorungeImages-" + UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let file = root.appendingPathComponent("Örnek görsel.png")
        try png.write(to: file)
        let fromFile = try ChatImage.load(url: file)
        check(fromFile, 320, 160)
        precondition(decoded.id != fromFile.id && ChatImage.maxCount == 3)
        let link = root.appendingPathComponent("link.png")
        try fm.createSymbolicLink(at: link, withDestinationURL: file)
        rejected { try ChatImage.load(url: link) }
        rejected { try ChatImage.load(url: root) }
        let pipe = root.appendingPathComponent("pipe.png")
        precondition(mkfifo(pipe.path, 0o600) == 0)
        rejected { try ChatImage.load(url: pipe) }
        let large = try FileHandle(forWritingTo: file)
        try large.truncate(atOffset: 64 * 1024 * 1024 + 1)
        try large.close()
        rejected { try ChatImage.load(url: file) }
        print("OK image normalization, orientation, metadata removal, input/output limits, stills and local file checks")
    }
}
