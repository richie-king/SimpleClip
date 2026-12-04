import AppKit
import CryptoKit

final class ImageVault {
    private let directory: URL, key: SymmetricKey?
    private let thumbnailCache: NSCache<NSString, NSImage> = { let c = NSCache<NSString, NSImage>(); c.countLimit = 60; return c }()

    init(directory: URL, key: SymmetricKey?) {
        self.directory = directory; self.key = key
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    func store(id: UUID, capture: ImageCapture) -> Bool {
        guard write(capture.pngData, to: url(id, "img")), write(capture.thumbnailData, to: url(id, "thumb")) else { remove(id: id); return false }
        return true
    }

    func pngData(for id: UUID) -> Data? { read(url(id, "img")) }
    func thumbnailData(for id: UUID) -> Data? { read(url(id, "thumb")) }
    func image(for id: UUID) -> NSImage? { pngData(for: id).flatMap(NSImage.init(data:)) }

    func thumbnail(for id: UUID) -> NSImage? {
        let k = id.uuidString as NSString
        if let cached = thumbnailCache.object(forKey: k) { return cached }
        guard let img = thumbnailData(for: id).flatMap(NSImage.init(data:)) else { return nil }
        thumbnailCache.setObject(img, forKey: k)
        return img
    }

    func remove(id: UUID) {
        thumbnailCache.removeObject(forKey: id.uuidString as NSString)
        try? FileManager.default.removeItem(at: url(id, "img"))
        try? FileManager.default.removeItem(at: url(id, "thumb"))
    }

    func removeOrphans(keeping ids: Set<UUID>) {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [] {
            if let id = UUID(uuidString: (name as NSString).deletingPathExtension), !ids.contains(id) { remove(id: id) }
        }
    }

    private func url(_ id: UUID, _ ext: String) -> URL { directory.appendingPathComponent("\(id.uuidString).\(ext)") }

    private func write(_ data: Data, to url: URL) -> Bool {
        guard let key, let encrypted = try? AES.GCM.seal(data, using: key).combined else { return false }
        do {
            try encrypted.write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            return true
        } catch { NSLog("ClipTiny 无法保存图片：%@", error.localizedDescription); return false }
    }

    private func read(_ url: URL) -> Data? {
        guard let key, let encrypted = try? Data(contentsOf: url), let box = try? AES.GCM.SealedBox(combined: encrypted) else { return nil }
        return try? AES.GCM.open(box, using: key)
    }
}
