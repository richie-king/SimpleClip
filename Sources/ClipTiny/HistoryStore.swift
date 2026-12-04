import AppKit
import CryptoKit

enum HistoryKind: String, Codable { case text, image, file }

struct HistoryItem: Codable, Equatable {
    let id: UUID, kind: HistoryKind, text: String
    var createdAt: Date, isPinned: Bool
    let imageDigest: String?, pixelWidth: Int?, pixelHeight: Int?, byteCount: Int?, filePath: String?

    var fileURL: URL? { filePath.map(URL.init(fileURLWithPath:)) }
    var isImage: Bool { kind == .image }
    var isFile: Bool { kind == .file }
    var searchableText: String { (isFile && !(filePath ?? "").isEmpty) ? "\(text) \(filePath!)" : text }
    var preciseTimestamp: String { Self.timestampFormatter.string(from: createdAt) }
    var listPreview: String { kind == .text ? text.replacingOccurrences(of: "\n", with: " ↵ ").replacingOccurrences(of: "\t", with: " ⇥ ") : text }

    var sizeSummary: String {
        switch kind {
        case .image: return "\(pixelWidth ?? 0) × \(pixelHeight ?? 0) · \(ByteCountFormatter.string(fromByteCount: Int64(byteCount ?? 0), countStyle: .file))"
        case .file: return byteCount.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) } ?? "文件"
        case .text: return "\(text.count) 个字符"
        }
    }

    private static let timestampFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm:ss"; return f
    }()

    init(id: UUID, kind: HistoryKind, text: String, createdAt: Date, imageDigest: String? = nil,
         pixelWidth: Int? = nil, pixelHeight: Int? = nil, byteCount: Int? = nil, isPinned: Bool = false, filePath: String? = nil) {
        self.id = id; self.kind = kind; self.text = text; self.createdAt = createdAt; self.isPinned = isPinned
        self.imageDigest = imageDigest; self.pixelWidth = pixelWidth; self.pixelHeight = pixelHeight; self.byteCount = byteCount; self.filePath = filePath
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id); text = try c.decode(String.self, forKey: .text); createdAt = try c.decode(Date.self, forKey: .createdAt)
        kind = try c.decodeIfPresent(HistoryKind.self, forKey: .kind) ?? .text
        imageDigest = try c.decodeIfPresent(String.self, forKey: .imageDigest); pixelWidth = try c.decodeIfPresent(Int.self, forKey: .pixelWidth)
        pixelHeight = try c.decodeIfPresent(Int.self, forKey: .pixelHeight); byteCount = try c.decodeIfPresent(Int.self, forKey: .byteCount)
        isPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false; filePath = try c.decodeIfPresent(String.self, forKey: .filePath)
    }
}

final class HistoryStore {
    struct DeletedRecord { let item: HistoryItem; let imageCapture: ImageCapture? }

    static let availableMaximumCounts = [50, 100, 200, 500]
    private static let maxCountKey = "MaximumHistoryItemCount"
    private static let encoder = JSONEncoder(), decoder = JSONDecoder()

    private(set) var items: [HistoryItem] = []
    private(set) var maximumCount: Int
    let images: ImageVault
    var onChange: (() -> Void)?

    private let maximumImageBytes = 20 * 1024 * 1024, fileURL: URL, encryptionKey: SymmetricKey?
    private let defaults: UserDefaults, debounceInterval: TimeInterval
    private var saveTimer: Timer?, hasPendingSave = false, pinnedCount = 0, textSet: Set<String> = []

    convenience init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!.appendingPathComponent("ClipTiny", isDirectory: true)
        var key: SymmetricKey?
        do { key = try KeychainKeyStore.loadOrCreateKey() } catch { NSLog("ClipTiny 无法访问加密密钥：%@", error.localizedDescription) }
        self.init(directory: support, key: key, defaults: .standard, debounceInterval: 0.5)
    }

    init(directory: URL, key: SymmetricKey?, defaults: UserDefaults, debounceInterval: TimeInterval = 0.0) {
        self.defaults = defaults; self.debounceInterval = debounceInterval
        let saved = defaults.integer(forKey: Self.maxCountKey)
        maximumCount = Self.availableMaximumCounts.contains(saved) ? saved : 100
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        fileURL = directory.appendingPathComponent("history.enc"); encryptionKey = key
        images = ImageVault(directory: directory.appendingPathComponent("images", isDirectory: true), key: key)
        load()
    }

    deinit { flushSync() }

    func setMaximumCount(_ count: Int) {
        guard Self.availableMaximumCounts.contains(count), count != maximumCount else { return }
        maximumCount = count; defaults.set(count, forKey: Self.maxCountKey)
        trim(); save(immediate: true); onChange?()
    }

    func add(_ text: String) {
        guard !text.isEmpty else { return }
        let pinned = textSet.contains(text) ? (removeMatching { $0.kind == .text && $0.text == text }?.isPinned ?? false) : false
        textSet.insert(text)
        insertFront(HistoryItem(id: UUID(), kind: .text, text: text, createdAt: Date(), isPinned: pinned))
    }

    func add(_ capture: ImageCapture) {
        guard capture.pngData.count <= maximumImageBytes else { return }
        if var existing = removeMatching({ $0.imageDigest == capture.digest }) {
            existing.createdAt = Date(); insertFront(existing, shouldTrim: false); return
        }
        let id = UUID()
        guard images.store(id: id, capture: capture) else { return }
        insertFront(HistoryItem(
            id: id, kind: .image, text: "图片 \(capture.pixelWidth) × \(capture.pixelHeight)", createdAt: Date(),
            imageDigest: capture.digest, pixelWidth: capture.pixelWidth, pixelHeight: capture.pixelHeight, byteCount: capture.pngData.count
        ))
    }

    func addFile(url: URL) {
        let path = url.path
        guard FileManager.default.fileExists(atPath: path) else { return }
        let pinned = removeMatching { $0.kind == .file && $0.filePath == path }?.isPinned ?? false
        let bytes = ((try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? NSNumber)?.intValue
        insertFront(HistoryItem(id: UUID(), kind: .file, text: url.lastPathComponent.isEmpty ? path : url.lastPathComponent,
                                createdAt: Date(), byteCount: bytes, isPinned: pinned, filePath: path))
    }

    @discardableResult
    func delete(id: UUID) -> DeletedRecord? {
        guard let removed = removeMatching({ $0.id == id }) else { return nil }
        var capture: ImageCapture?
        if removed.isImage {
            if let png = images.pngData(for: removed.id), let thumb = images.thumbnailData(for: removed.id) {
                capture = ImageCapture(pngData: png, thumbnailData: thumb, pixelWidth: removed.pixelWidth ?? 0,
                                       pixelHeight: removed.pixelHeight ?? 0, digest: removed.imageDigest ?? "")
            }
            images.remove(id: removed.id)
        }
        save(); onChange?()
        return DeletedRecord(item: removed, imageCapture: capture)
    }

    func restore(_ record: DeletedRecord) {
        if record.item.isImage, let capture = record.imageCapture, !images.store(id: record.item.id, capture: capture) { return }
        _ = removeMatching { $0.id == record.item.id }
        items.insert(record.item, at: 0); if record.item.kind == .text { textSet.insert(record.item.text) }
        sortItems(); trim(); save(); onChange?()
    }

    func togglePin(id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].isPinned.toggle(); sortItems(); save(); onChange?()
    }

    func clear() {
        items.forEach { if $0.isImage { images.remove(id: $0.id) } }
        items.removeAll(); textSet.removeAll(); pinnedCount = 0; save(immediate: true); onChange?()
    }

    private func removeMatching(_ predicate: (HistoryItem) -> Bool) -> HistoryItem? {
        guard let idx = items.firstIndex(where: predicate) else { return nil }
        let removed = items.remove(at: idx)
        if removed.isPinned { pinnedCount = max(0, pinnedCount - 1) }
        if removed.kind == .text { textSet.remove(removed.text) }
        return removed
    }

    private func insertFront(_ item: HistoryItem, shouldTrim: Bool = true) {
        if item.isPinned { items.insert(item, at: 0); pinnedCount += 1 }
        else { items.insert(item, at: min(pinnedCount, items.count)) }
        if shouldTrim { trim() }
        save(); onChange?()
    }

    private func sortItems() {
        items.sort { $0.isPinned != $1.isPinned ? $0.isPinned : $0.createdAt > $1.createdAt }
        pinnedCount = items.prefix(while: \.isPinned).count
    }

    private func trim() {
        guard items.count > maximumCount else { return }
        let dropCount = min(items.count - maximumCount, items.count - pinnedCount)
        guard dropCount > 0 else { return }
        for item in items.suffix(dropCount) {
            if item.isImage { images.remove(id: item.id) }
            else if item.kind == .text { textSet.remove(item.text) }
        }
        items.removeLast(dropCount)
    }

    private func load() {
        guard let encryptionKey, let encrypted = try? Data(contentsOf: fileURL),
              let box = try? AES.GCM.SealedBox(combined: encrypted),
              let plaintext = try? AES.GCM.open(box, using: encryptionKey),
              let decoded = try? Self.decoder.decode([HistoryItem].self, from: plaintext) else { return }
        items = Array(decoded.prefix(maximumCount)); sortItems()
        textSet = Set(items.lazy.filter { $0.kind == .text }.map(\.text))
        images.removeOrphans(keeping: Set(items.map(\.id)))
    }

    func save(immediate: Bool = false) {
        hasPendingSave = true; saveTimer?.invalidate(); saveTimer = nil
        if immediate || debounceInterval <= 0 { hasPendingSave = false; writeSnapshot(items) }
        else {
            saveTimer = Timer.scheduledTimer(withTimeInterval: debounceInterval, repeats: false) { [weak self] _ in
                guard let self else { return }
                self.hasPendingSave = false
                let snapshot = self.items
                DispatchQueue.global(qos: .utility).async { [weak self] in self?.writeSnapshot(snapshot) }
            }
        }
    }

    func flushSync() {
        saveTimer?.invalidate(); saveTimer = nil
        if hasPendingSave { hasPendingSave = false; writeSnapshot(items) }
    }

    private func writeSnapshot(_ snapshot: [HistoryItem]) {
        guard let encryptionKey, let plaintext = try? Self.encoder.encode(snapshot),
              let encrypted = try? AES.GCM.seal(plaintext, using: encryptionKey).combined else { return }
        do {
            try encrypted.write(to: fileURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        } catch { NSLog("ClipTiny 无法保存加密历史：%@", error.localizedDescription) }
    }
}
