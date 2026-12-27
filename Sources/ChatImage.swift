import Foundation
import Darwin
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// A fresh JPEG for this message. The input path, original bytes and source
/// metadata are intentionally absent from this value.
struct ChatImage: Identifiable, Equatable, Sendable {
    let id = UUID()
    let data: Data
    let width: Int
    let height: Int

    static let maxCount = 3
    private static let maxInput = 64 * 1024 * 1024
    private static let maxOutput = 1536 * 1024
    private static let types: [UTType] = [.jpeg, .png, .heic, .heif, .webP, .tiff]
    private static let invalid = Problem("Görsel okunamadı. Sağlam bir JPEG, PNG, HEIC, WebP veya TIFF seç.")
    private static let tooLarge = Problem("Her görsel en fazla 64 MiB olabilir.")

    private init(data: Data, width: Int, height: Int) {
        self.data = data
        self.width = width
        self.height = height
    }

    static func load(url: URL) throws -> ChatImage {
        let local = Problem("Bu Mac’teki bir görsel dosyasını seç. Ağ yolları ve bağlantılar desteklenmiyor.")
        guard url.isFileURL, url.host?.isEmpty != false || url.host == "localhost",
              url.user == nil, url.password == nil, url.port == nil,
              url.query == nil, url.fragment == nil else { throw local }
        let path = url.path
        guard path.hasPrefix("/"), !path.utf8.contains(0) else { throw local }
        // macOS maps /tmp and /var through /private. Do not follow user links.
        let physical = path.hasPrefix("/tmp/") || path.hasPrefix("/var/") ? "/private" + path : path
        let fd = open(physical, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw local }
        defer { close(fd) }
        var info = stat(), volume = statfs()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              fstatfs(fd, &volume) == 0, volume.f_flags & UInt32(MNT_LOCAL) != 0 else { throw local }
        guard info.st_size > 0 else { throw invalid }
        guard info.st_size <= maxInput else { throw tooLarge }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        guard let input = try? handle.read(upToCount: Int(info.st_size) + 1),
              input.count == info.st_size else { throw invalid }
        return try load(data: input)
    }

    static func load(data: Data) throws -> ChatImage {
        guard data.count <= maxInput else { throw tooLarge }
        guard !data.isEmpty,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let type = CGImageSourceGetType(source) as String?,
              types.contains(where: { $0.identifier == type }),
              CGImageSourceGetStatus(source) == .statusComplete else { throw invalid }
        guard CGImageSourceGetCount(source) == 1 else {
            throw Problem("Tek kareli bir görsel seç. Animasyonlar ve çok sayfalı dosyalar desteklenmiyor.")
        }
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int,
              (1...16384).contains(w), (1...16384).contains(h), w * h <= 50 * 1024 * 1024 else {
            throw Problem("Görselin çözünürlüğü çok yüksek. Daha küçük bir kopya seç.")
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: min(1600, max(w, h)),
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let pixels = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
              (1...1600).contains(pixels.width), (1...1600).contains(pixels.height),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let canvas = CGContext(data: nil, width: pixels.width, height: pixels.height, bitsPerComponent: 8,
                                     bytesPerRow: 0, space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw invalid }
        // Rebuild from visible pixels rather than copying EXIF, GPS, XMP,
        // embedded previews or hidden RGB values behind transparent pixels.
        let rect = CGRect(x: 0, y: 0, width: pixels.width, height: pixels.height)
        canvas.setFillColor(gray: 1, alpha: 1)
        canvas.fill(rect)
        canvas.draw(pixels, in: rect)
        guard let image = canvas.makeImage() else { throw invalid }
        for quality in [0.9, 0.75, 0.6, 0.45] {
            let output = NSMutableData()
            guard let writer = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)
            else { throw invalid }
            let properties: [CFString: Any] = [
                kCGImageDestinationLossyCompressionQuality: quality,
                kCGImageDestinationEmbedThumbnail: false
            ]
            CGImageDestinationAddImage(writer, image, properties as CFDictionary)
            guard CGImageDestinationFinalize(writer), output.length > 0 else { throw invalid }
            if output.length <= maxOutput {
                return ChatImage(data: output as Data, width: image.width, height: image.height)
            }
        }
        throw Problem("Görsel yeterince küçültülemedi. Daha küçük bir kopya seç.")
    }
}
