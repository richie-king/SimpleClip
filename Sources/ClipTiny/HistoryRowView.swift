import AppKit

enum ContentKind: Equatable {
    case image, text
    case file(url: URL, isDirectory: Bool)
    case color(hex: String, color: NSColor)
    case link(url: URL)
    case code(lineCount: Int)
}

extension NSView {
    func addAutoLayoutSubviews(_ views: [NSView]) {
        for v in views { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
    }

    func pinEdges(to other: NSView, inset: NSEdgeInsets = .init()) -> [NSLayoutConstraint] {
        [
            topAnchor.constraint(equalTo: other.topAnchor, constant: inset.top),
            bottomAnchor.constraint(equalTo: other.bottomAnchor, constant: -inset.bottom),
            leadingAnchor.constraint(equalTo: other.leadingAnchor, constant: inset.left),
            trailingAnchor.constraint(equalTo: other.trailingAnchor, constant: -inset.right)
        ]
    }
}

extension NSColor {
    func dynamicAlpha(_ alpha: CGFloat) -> NSColor { NSColor(name: nil) { _ in self.withAlphaComponent(alpha) } }
    static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light }
    }

    static func fromHex(_ hexString: String) -> NSColor? {
        let text = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("#"), (4...9).contains(text.count) else { return nil }
        var hex = String(text.dropFirst())
        if hex.count == 3 || hex.count == 4 { hex = hex.map { "\($0)\($0)" }.joined() }
        if hex.count == 6 { hex += "FF" }
        guard hex.count == 8, let v = UInt64(hex, radix: 16) else { return nil }
        return NSColor(srgbRed: CGFloat((v >> 24) & 0xFF) / 255, green: CGFloat((v >> 16) & 0xFF) / 255,
                       blue: CGFloat((v >> 8) & 0xFF) / 255, alpha: CGFloat(v & 0xFF) / 255)
    }

    private var srgbTuple: (Int, Int, Int, CGFloat)? {
        guard let c = usingColorSpace(.sRGB) else { return nil }
        return (Int(round(c.redComponent * 255)), Int(round(c.greenComponent * 255)), Int(round(c.blueComponent * 255)), c.alphaComponent)
    }

    var hexRGBString: String {
        guard let (r, g, b, a) = srgbTuple else { return "#000000" }
        return a < 1 ? String(format: "#%02X%02X%02X%02X", r, g, b, Int(round(a * 255))) : String(format: "#%02X%02X%02X", r, g, b)
    }

    var rgbComponentsString: String {
        guard let (r, g, b, a) = srgbTuple else { return "rgb(0, 0, 0)" }
        return a < 1 ? String(format: "rgba(%d, %d, %d, %.2f)", r, g, b, a) : String(format: "rgb(%d, %d, %d)", r, g, b)
    }
}

enum TextHighlighter {
    static let highlightFill = NSColor.dynamic(light: NSColor.systemYellow.withAlphaComponent(0.38), dark: NSColor.systemYellow.withAlphaComponent(0.28))

    static func highlightRanges(in text: String, query: String) -> [NSRange] {
        let tokens = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !tokens.isEmpty, !text.isEmpty else { return [] }
        let ns = text as NSString, len = ns.length
        var ranges: [NSRange] = []
        for token in tokens {
            var pos = 0
            while pos < len {
                let r = ns.range(of: token, options: [.caseInsensitive, .diacriticInsensitive], range: NSRange(location: pos, length: len - pos))
                guard r.location != NSNotFound, r.length > 0 else { break }
                ranges.append(r); pos = r.location + r.length
            }
        }
        return ranges.sorted { $0.location < $1.location }
    }

    static func attributed(_ text: String, query: String, font: NSFont, color: NSColor, lineBreakMode: NSLineBreakMode) -> NSAttributedString {
        let p = NSMutableParagraphStyle(); p.lineBreakMode = lineBreakMode
        let attr = NSMutableAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: p])
        let ranges = highlightRanges(in: text, query: query)
        guard !ranges.isEmpty else { return attr }
        let bold = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
        attr.beginEditing()
        for r in ranges { attr.addAttributes([.backgroundColor: highlightFill, .foregroundColor: NSColor.labelColor, .font: bold], range: r) }
        attr.endEditing()
        return attr
    }
}

enum CodeHighlighter {
    private static let rules: [(NSRegularExpression, NSColor)] = [
        (#"\b(func|def|class|struct|enum|protocol|extension|import|export|from|const|let|var|return|if|else|guard|for|while|switch|case|default|break|continue|try|catch|throw|throws|async|await|public|private|internal|fileprivate|final|static|override|init|self|super|true|false|nil|null|undefined|SELECT|FROM|WHERE|JOIN|ORDER BY|GROUP BY|INSERT|UPDATE|DELETE|CREATE|TABLE|AND|OR|NOT|IN|AS)\b"#, .systemPurple),
        (#"\b\d+(\.\d+)?\b"#, .systemBlue),
        (#""([^"\\]|\\.)*"(?=\s*:)"#, .systemTeal),
        (#""([^"\\]|\\.)*"|'([^'\\]|\\.)*'|`([^`\\]|\\.)*`"#, .systemRed),
        (#"(//[^\n]*|#[^\n]*|/\*[\s\S]*?\*/)"#, .tertiaryLabelColor)
    ].compactMap { p, c in (try? NSRegularExpression(pattern: p)).map { ($0, c) } }

    static func apply(to attributed: NSMutableAttributedString) {
        let text = attributed.string
        guard text.count <= 12_000 else { return }
        let range = NSRange(location: 0, length: (text as NSString).length)
        attributed.beginEditing()
        for (regex, color) in rules {
            for m in regex.matches(in: text, range: range) { attributed.addAttribute(.foregroundColor, value: color, range: m.range) }
        }
        attributed.endEditing()
    }
}

private var contentKindCache: [UUID: ContentKind] = [:]
private let codeKeywords = [
    "func ", "def ", "class ", "struct ", "enum ", "import ", "const ", "let ", "var ", "return ",
    "if (", "for (", "while (", "function(", "SELECT ", "FROM ", "WHERE ", "curl ", "git ",
    "npm ", "docker ", "swift ", "cd ", "mkdir ", "#!/bin/", "console.log"
]

func detectContentKind(item: HistoryItem) -> ContentKind {
    if item.isImage { return .image }
    if item.isFile, let url = item.fileURL {
        return .file(url: url, isDirectory: (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false)
    }
    if let cached = contentKindCache[item.id] { return cached }
    let kind = detectContentKind(text: item.text)
    if contentKindCache.count >= 1000 { contentKindCache.removeAll(keepingCapacity: true) }
    contentKindCache[item.id] = kind
    return kind
}

func detectContentKind(text: String) -> ContentKind {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.first == "#", let color = NSColor.fromHex(trimmed) { return .color(hex: trimmed, color: color) }
    if (trimmed.hasPrefix("https://") || trimmed.hasPrefix("http://") || trimmed.hasPrefix("HTTPS://") || trimmed.hasPrefix("HTTP://")),
       !trimmed.contains(where: \.isWhitespace), let url = URL(string: trimmed), url.host != nil { return .link(url: url) }
    var lines = 0, inLine = false
    for b in text.utf8 {
        if b == 10 || b == 13 { inLine = false } else if !inLine { lines += 1; inLine = true }
    }
    if (trimmed.hasPrefix("{") && trimmed.hasSuffix("}"))
        || (trimmed.hasPrefix("[") && trimmed.hasSuffix("]") && lines > 1)
        || trimmed.hasPrefix("<!DOCTYPE html") || trimmed.hasPrefix("<html") { return .code(lineCount: lines) }
    let sample = trimmed.count > 4096 ? String(trimmed.prefix(4096)) : trimmed
    let hasPunct = lines > 1 || sample.contains(";") || sample.contains("{")
    for kw in codeKeywords where sample.contains(kw) {
        if hasPunct || kw.hasPrefix("curl") || kw.hasPrefix("git") || kw.hasPrefix("#!/") { return .code(lineCount: lines) }
    }
    return .text
}

class HoverButton: NSButton {
    private var trackingArea: NSTrackingArea?
    var isHovered = false { didSet { if oldValue != isHovered { hoverChanged() } } }
    override init(frame frameRect: NSRect) { super.init(frame: frameRect); isBordered = false; focusRingType = .none }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func hoverChanged() { needsDisplay = true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area); trackingArea = area
    }
    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
}

final class HistoryRowView: NSTableRowView {
    private static let hoverFill = NSColor.labelColor.dynamicAlpha(0.045)
    private static let selectedFillActive = NSColor.controlAccentColor.dynamicAlpha(0.16)
    private static let selectedFillInactive = NSColor.controlAccentColor.dynamicAlpha(0.12)
    private static let selectedStroke = NSColor.controlAccentColor.dynamicAlpha(0.22)
    private static let pinnedDividerColor = NSColor.dynamic(light: NSColor.black.withAlphaComponent(0.08), dark: NSColor.white.withAlphaComponent(0.11))

    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
    var showsPinnedDivider = false { didSet { if oldValue != showsPinnedDivider { needsDisplay = true } } }
    private var trackingArea: NSTrackingArea?
    private var isHovered = false {
        didSet { if oldValue != isHovered { needsDisplay = true; (subviews.first as? HistoryCellView)?.setRowHovered(isHovered) } }
    }
    override var isSelected: Bool {
        didSet { if oldValue != isSelected { (subviews.first as? HistoryCellView)?.updateSelectionAppearance(isSelected: isSelected) } }
    }

    override func prepareForReuse() { super.prepareForReuse(); isHovered = false; showsPinnedDivider = false }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { isHovered = false } }
    override func mouseEntered(with event: NSEvent) { updateHoverState() }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    func updateHoverState() {
        guard let window else { isHovered = false; return }
        let p = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        isHovered = visibleRect.contains(p) && bounds.contains(p)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area); trackingArea = area; updateHoverState()
    }

    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        if isHovered && !isSelected { Self.hoverFill.setFill(); NSBezierPath(roundedRect: bounds.insetBy(dx: 6, dy: 2), xRadius: 10, yRadius: 10).fill() }
        drawPinnedDivider()
    }

    override func drawSelection(in dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 6, dy: 2)
        (isEmphasized ? Self.selectedFillActive : Self.selectedFillInactive).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10).fill()
        let stroke = NSBezierPath(roundedRect: rect.insetBy(dx: 0.25, dy: 0.25), xRadius: 10, yRadius: 10)
        Self.selectedStroke.setStroke(); stroke.lineWidth = 0.5; stroke.stroke()
        NSColor.controlAccentColor.setFill()
        NSBezierPath(roundedRect: NSRect(x: rect.minX + 4, y: bounds.midY - 9, width: 3, height: 18), xRadius: 1.5, yRadius: 1.5).fill()
        drawPinnedDivider()
    }

    private func drawPinnedDivider() {
        guard showsPinnedDivider else { return }
        Self.pinnedDividerColor.setFill()
        NSRect(x: 18, y: bounds.maxY - 0.5, width: max(0, bounds.width - 34), height: 0.5).fill()
    }
}

final class ThumbnailContainerView: NSView {
    var fillColor: NSColor = .clear { didSet { needsDisplay = true } }
    var strokeColor: NSColor? { didSet { needsDisplay = true } }
    var thumbnailImage: NSImage? { didSet { needsDisplay = true } }
    var cropsToFill = false { didSet { needsDisplay = true } }
    private let symbolView = NSImageView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        symbolView.imageScaling = .scaleNone; symbolView.symbolConfiguration = .init(pointSize: 14, weight: .medium)
        addAutoLayoutSubviews([symbolView])
        NSLayoutConstraint.activate([symbolView.centerXAnchor.constraint(equalTo: centerXAnchor), symbolView.centerYAnchor.constraint(equalTo: centerYAnchor)])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setSymbol(_ name: String?, tint: NSColor?) {
        thumbnailImage = nil
        symbolView.image = name.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
        symbolView.contentTintColor = tint; symbolView.isHidden = (name == nil); needsDisplay = true
    }

    func setImage(_ image: NSImage, aspectFill: Bool) {
        symbolView.image = nil; symbolView.isHidden = true; thumbnailImage = image; cropsToFill = aspectFill
    }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).addClip()
        fillColor.setFill(); bounds.fill()
        if let image = thumbnailImage, image.size.width > 0, image.size.height > 0 {
            let s = image.size
            let scale = cropsToFill ? max(bounds.width / s.width, bounds.height / s.height) : min(bounds.width / s.width, bounds.height / s.height)
            let (w, h) = (s.width * scale, s.height * scale)
            image.draw(in: NSRect(x: (bounds.width - w) * 0.5, y: (bounds.height - h) * 0.5, width: w, height: h), from: .zero, operation: .sourceOver, fraction: 1)
        }
        NSGraphicsContext.restoreGraphicsState()
        if let strokeColor {
            let b = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.25, dy: 0.25), xRadius: 8, yRadius: 8)
            strokeColor.setStroke(); b.lineWidth = 0.5; b.stroke()
        }
    }
}

final class RowHoverIconButton: HoverButton {
    private static let hoverBg = NSColor.dynamic(light: NSColor.black.withAlphaComponent(0.065), dark: NSColor.white.withAlphaComponent(0.12))
    var hoverTintColor: NSColor = .labelColor
    var normalTintColor: NSColor = .secondaryLabelColor { didSet { contentTintColor = isHovered ? hoverTintColor : normalTintColor } }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        bezelStyle = .inline; imagePosition = .imageOnly; symbolConfiguration = .init(pointSize: 10.5, weight: .semibold)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func hoverChanged() { contentTintColor = isHovered ? hoverTintColor : normalTintColor; needsDisplay = true }
    override func draw(_ dirtyRect: NSRect) {
        if isHovered { Self.hoverBg.setFill(); NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill() }
        super.draw(dirtyRect)
    }
}

final class HistoryCellView: NSTableCellView {
    private static let timeFmt: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "HH:mm"; return f }()
    private static let dayFmt: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "MM/dd"; return f }()
    private static let plainSelBg = NSColor.controlAccentColor.dynamicAlpha(0.14)
    private static let plainBg = NSColor.labelColor.dynamicAlpha(0.055)
    private static let imgBg = NSColor.labelColor.dynamicAlpha(0.04)
    private static let imgStroke = NSColor.separatorColor.dynamicAlpha(0.45)
    private static let colorStroke = NSColor.labelColor.dynamicAlpha(0.18)

    private let badgeView = ThumbnailContainerView()
    private let summary = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    private let time = NSTextField(labelWithString: "")
    private let pinIcon = NSImageView()
    private let metaStack = NSStackView()
    private let quickPinButton = RowHoverIconButton(frame: .zero)
    private let quickDeleteButton = RowHoverIconButton(frame: .zero)
    private let quickActionsStack = NSStackView()
    var onQuickPin: (() -> Void)?
    var onQuickDelete: (() -> Void)?
    private var isPlainTextKind = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        pinIcon.image = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: "置顶")
        pinIcon.symbolConfiguration = .init(pointSize: 9.5, weight: .semibold); pinIcon.contentTintColor = .systemOrange; pinIcon.isHidden = true
        time.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .regular); time.textColor = .tertiaryLabelColor; time.alignment = .right
        [pinIcon, time, metaStack].forEach { $0.setContentHuggingPriority(.required, for: .horizontal); $0.setContentCompressionResistancePriority(.required, for: .horizontal) }
        metaStack.alignment = .centerY; metaStack.spacing = 5; metaStack.detachesHiddenViews = true
        [pinIcon, time].forEach(metaStack.addArrangedSubview)

        quickPinButton.target = self; quickPinButton.action = #selector(quickPinTapped); quickPinButton.toolTip = "置顶 / 取消置顶 (⌘P)"; quickPinButton.hoverTintColor = .systemOrange
        quickDeleteButton.image = NSImage(systemSymbolName: "trash", accessibilityDescription: "删除")
        quickDeleteButton.target = self; quickDeleteButton.action = #selector(quickDeleteTapped); quickDeleteButton.toolTip = "删除记录 (⌘⌫)"
        quickDeleteButton.normalTintColor = .secondaryLabelColor; quickDeleteButton.hoverTintColor = .systemRed
        quickActionsStack.alignment = .centerY; quickActionsStack.spacing = 2; quickActionsStack.isHidden = true
        [quickPinButton, quickDeleteButton].forEach(quickActionsStack.addArrangedSubview)

        [summary, detail].forEach { $0.maximumNumberOfLines = 1; $0.usesSingleLineMode = true; $0.setContentCompressionResistancePriority(.init(1), for: .horizontal) }
        addAutoLayoutSubviews([badgeView, summary, detail, metaStack, quickActionsStack])
        NSLayoutConstraint.activate([
            badgeView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18), badgeView.centerYAnchor.constraint(equalTo: centerYAnchor),
            badgeView.widthAnchor.constraint(equalToConstant: 34), badgeView.heightAnchor.constraint(equalToConstant: 34),
            summary.leadingAnchor.constraint(equalTo: badgeView.trailingAnchor, constant: 11),
            summary.trailingAnchor.constraint(lessThanOrEqualTo: metaStack.leadingAnchor, constant: -8),
            summary.trailingAnchor.constraint(lessThanOrEqualTo: quickActionsStack.leadingAnchor, constant: -6),
            summary.topAnchor.constraint(equalTo: topAnchor, constant: 10.5),
            metaStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16), metaStack.centerYAnchor.constraint(equalTo: summary.centerYAnchor),
            quickPinButton.widthAnchor.constraint(equalToConstant: 21), quickPinButton.heightAnchor.constraint(equalToConstant: 21),
            quickDeleteButton.widthAnchor.constraint(equalToConstant: 21), quickDeleteButton.heightAnchor.constraint(equalToConstant: 21),
            quickActionsStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14), quickActionsStack.centerYAnchor.constraint(equalTo: summary.centerYAnchor),
            detail.leadingAnchor.constraint(equalTo: summary.leadingAnchor), detail.trailingAnchor.constraint(equalTo: metaStack.trailingAnchor),
            detail.topAnchor.constraint(equalTo: summary.bottomAnchor, constant: 3.5)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    @objc private func quickPinTapped() { onQuickPin?() }
    @objc private func quickDeleteTapped() { onQuickDelete?() }
    func setRowHovered(_ hovered: Bool) { metaStack.isHidden = hovered; quickActionsStack.isHidden = !hovered }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        if let row = superview as? NSTableRowView { updateSelectionAppearance(isSelected: row.isSelected) }
    }

    func updateSelectionAppearance(isSelected: Bool) {
        guard isPlainTextKind else { return }
        badgeView.fillColor = isSelected ? Self.plainSelBg : Self.plainBg
        badgeView.setSymbol("text.alignleft", tint: isSelected ? .controlAccentColor : .secondaryLabelColor)
    }

    private func scanLines(_ text: String, query: String) -> (first: String?, second: String?, matched: String?) {
        var first: String?, second: String?, matched: String?
        let needMatch = !query.isEmpty
        text.enumerateLines { line, stop in
            let t = line.trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty else { return }
            if first == nil { first = t; return }
            if second == nil { second = t }
            if needMatch && matched == nil && !TextHighlighter.highlightRanges(in: t, query: query).isEmpty { matched = t }
            if second != nil && (!needMatch || matched != nil) { stop = true }
        }
        return (first, second, matched)
    }

    func configure(item: HistoryItem, thumbnail: NSImage?, highlightQuery: String = "") {
        let kind = detectContentKind(item: item)
        let scanned = scanLines(item.text, query: highlightQuery)
        pinIcon.isHidden = !item.isPinned
        quickPinButton.image = NSImage(systemSymbolName: item.isPinned ? "pin.fill" : "pin", accessibilityDescription: item.isPinned ? "取消置顶" : "置顶")
        quickPinButton.normalTintColor = item.isPinned ? .systemOrange : .secondaryLabelColor
        setRowHovered(false); isPlainTextKind = false

        var summaryText = "", detailText = ""
        var summaryFont = NSFont.systemFont(ofSize: 13, weight: .medium)
        var truncation: NSLineBreakMode = .byTruncatingTail
        var allowHighlight = !highlightQuery.isEmpty

        switch kind {
        case .image:
            if let thumbnail { badgeView.fillColor = Self.imgBg; badgeView.strokeColor = Self.imgStroke; badgeView.setImage(thumbnail, aspectFill: true) }
            else { badgeView.fillColor = NSColor.systemPurple.dynamicAlpha(0.12); badgeView.strokeColor = nil; badgeView.setSymbol("photo", tint: .systemPurple) }
            summaryText = scanned.first ?? item.listPreview; detailText = "图片 · \(item.sizeSummary)"
        case .file(let url, let isDir):
            badgeView.fillColor = .clear; badgeView.strokeColor = nil
            let icon = NSWorkspace.shared.icon(forFile: url.path); icon.size = NSSize(width: 34, height: 34); badgeView.setImage(icon, aspectFill: false)
            let parent = (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
            summaryText = item.text; truncation = .byTruncatingMiddle
            detailText = !FileManager.default.fileExists(atPath: url.path) ? "文件已移动或删除 · \(parent)" : (isDir ? "文件夹 · \(parent)" : "\(item.sizeSummary) · \(parent)")
        case .color(let hex, let color):
            badgeView.fillColor = color; badgeView.strokeColor = Self.colorStroke; badgeView.setSymbol(nil, tint: nil)
            summaryText = hex; summaryFont = .monospacedSystemFont(ofSize: 12.5, weight: .semibold); detailText = "颜色 · \(color.rgbComponentsString)"
        case .link(let url):
            badgeView.fillColor = NSColor.systemTeal.dynamicAlpha(0.12); badgeView.strokeColor = nil; badgeView.setSymbol("link", tint: .systemTeal)
            summaryText = item.text.trimmingCharacters(in: .whitespacesAndNewlines); truncation = .byTruncatingMiddle; detailText = "链接 · \(url.host ?? "")"
        case .code(let lineCount):
            badgeView.fillColor = NSColor.systemOrange.dynamicAlpha(0.12); badgeView.strokeColor = nil; badgeView.setSymbol("curlybraces", tint: .systemOrange)
            let sensitive = SensitiveMasker.isSensitive(item.text)
            if sensitive { allowHighlight = false }
            let raw = scanned.first ?? item.listPreview
            summaryText = sensitive ? SensitiveMasker.mask(raw) : raw; summaryFont = .monospacedSystemFont(ofSize: 12, weight: .medium)
            if sensitive { detailText = "代码 (含敏感凭证) · \(item.sizeSummary)" }
            else if !highlightQuery.isEmpty, TextHighlighter.highlightRanges(in: summaryText, query: highlightQuery).isEmpty, let hit = scanned.matched { detailText = hit }
            else { detailText = "代码 · \(lineCount) 行 · \(item.sizeSummary)" }
        case .text:
            isPlainTextKind = true; badgeView.strokeColor = nil; updateSelectionAppearance(isSelected: (superview as? NSTableRowView)?.isSelected == true)
            let sensitive = SensitiveMasker.isSensitive(item.text)
            if sensitive { allowHighlight = false }
            let raw = scanned.first ?? item.listPreview
            summaryText = sensitive ? SensitiveMasker.mask(raw) : raw
            if sensitive { detailText = "敏感凭证 (已脱敏) · \(item.sizeSummary)" }
            else if !highlightQuery.isEmpty, let hit = scanned.matched { detailText = hit }
            else { detailText = scanned.second ?? "文本 · \(item.sizeSummary)" }
        }

        let q = allowHighlight ? highlightQuery : ""
        summary.attributedStringValue = TextHighlighter.attributed(summaryText, query: q, font: summaryFont, color: .labelColor, lineBreakMode: truncation)
        detail.attributedStringValue = TextHighlighter.attributed(detailText, query: q, font: .systemFont(ofSize: 11), color: .secondaryLabelColor, lineBreakMode: .byTruncatingTail)
        time.stringValue = Date().timeIntervalSince(item.createdAt) < 60 ? "刚刚" : (Calendar.current.isDateInToday(item.createdAt) ? Self.timeFmt : Self.dayFmt).string(from: item.createdAt)
        toolTip = "\(item.preciseTimestamp) · \(item.sizeSummary)"
    }
}
