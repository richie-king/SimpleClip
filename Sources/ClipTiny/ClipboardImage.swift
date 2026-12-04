import AppKit
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

struct ImageCapture {
    let pngData: Data
    let thumbnailData: Data
    let pixelWidth: Int
    let pixelHeight: Int
    let digest: String
}

enum ClipboardImage {
    static let thumbnailMaxSide: CGFloat = 128
    private static let maximumSourceBytes = 64 * 1024 * 1024
    private static let readableTypes: [NSPasteboard.PasteboardType] = [
        .png, .tiff, .init("public.jpeg"), .init("com.compuserve.gif")
    ]
    private static let hexDigits: [UInt8] = Array("0123456789abcdef".utf8)

    static func prefersImage(in pasteboard: NSPasteboard) -> Bool {
        guard pasteboard.availableType(from: readableTypes) != nil else { return false }
        guard let text = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return true }
        guard text.count < 2048, !text.contains(where: \.isWhitespace) else { return false }
        let lower = text.lowercased()
        return ["http://", "https://", "file://", "data:image/"].contains(where: lower.hasPrefix)
            || [".png", ".jpg", ".jpeg", ".gif", ".tif", ".tiff", ".heic", ".webp", ".bmp"].contains(where: lower.hasSuffix)
    }

    static func rawImageData(from pasteboard: NSPasteboard) -> Data? {
        guard let type = pasteboard.availableType(from: readableTypes),
              let data = pasteboard.data(forType: type),
              data.count <= maximumSourceBytes else { return nil }
        return data
    }

    static func read(from pasteboard: NSPasteboard) -> ImageCapture? {
        rawImageData(from: pasteboard).flatMap(capture(from:))
    }

    static func capture(from data: Data) -> ImageCapture? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, w > 0,
              let h = props[kCGImagePropertyPixelHeight] as? Int, h > 0 else { return nil }

        let png: Data
        if CGImageSourceGetType(source) as String? == UTType.png.identifier {
            png = data
        } else {
            guard let cg = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  let encoded = encodePNG(cg) else { return nil }
            png = encoded
        }

        let thumbOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(thumbnailMaxSide),
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let thumbCG = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOpts as CFDictionary),
              let thumbData = encodePNG(thumbCG) else { return nil }

        return ImageCapture(
            pngData: png,
            thumbnailData: thumbData,
            pixelWidth: w,
            pixelHeight: h,
            digest: sha256Hex(png)
        )
    }

    private static func encodePNG(_ image: CGImage) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    private static func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        var bytes = [UInt8]()
        bytes.reserveCapacity(64)
        for byte in digest {
            bytes.append(hexDigits[Int(byte >> 4)])
            bytes.append(hexDigits[Int(byte & 0x0F)])
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}
