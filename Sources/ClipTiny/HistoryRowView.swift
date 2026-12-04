import AppKit

enum ContentKind: Equatable {
    case image
    case file(url: URL, isDirectory: Bool)
    case color(hex: String, color: NSColor)
    case link(url: URL)
    case code(lineCount: Int)
    case text
}

extension NSColor {
    /// 动态跟随当前视图浅色/深色外观计算透明度，避免在初始化时固化为静态颜色。
    func dynamicAlpha(_ alpha: CGFloat) -> NSColor {
        NSColor(name: nil) { _ in
            self.withAlphaComponent(alpha)
        }
    }

    static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.aqua, .darkAqua])
            return match == .darkAqua ? dark : light
        }
    }

    static func fromHex(_ hexString: String) -> NSColor? {
        let text = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("#") else { return nil }
        var hex = String(text.dropFirst())
        if hex.count == 3 || hex.count == 4 {
            hex = hex.map { "\($0)\($0)" }.joined()
        }
        if hex.count == 6 { hex += "FF" }
        guard hex.count == 8 else { return nil }
        var rgbValue: UInt64 = 0
        guard Scanner(string: hex).scanHexInt64(&rgbValue) else { return nil }

        let r = CGFloat((rgbValue >> 24) & 0xFF) / 255.0
        let g = CGFloat((rgbValue >> 16) & 0xFF) / 255.0
        let b = CGFloat((rgbValue >> 8) & 0xFF) / 255.0
        let a = CGFloat(rgbValue & 0xFF) / 255.0
        return NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    var hexRGBString: String {
        guard let converted = usingColorSpace(.sRGB) else { return "#000000" }
        let r = Int(round(converted.redComponent * 255))
        let g = Int(round(converted.greenComponent * 255))
        let b = Int(round(converted.blueComponent * 255))
        if converted.alphaComponent < 1.0 {
            let a = Int(round(converted.alphaComponent * 255))
            return String(format: "#%02X%02X%02X%02X", r, g, b, a)
        }
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    var rgbComponentsString: String {
        guard let converted = usingColorSpace(.sRGB) else { return "rgb(0, 0, 0)" }
        let r = Int(round(converted.redComponent * 255))
        let g = Int(round(converted.greenComponent * 255))
        let b = Int(round(converted.blueComponent * 255))
        if converted.alphaComponent < 1.0 {
            return String(format: "rgba(%d, %d, %d, %.2f)", r, g, b, converted.alphaComponent)
        }
        return String(format: "rgb(%d, %d, %d)", r, g, b)
    }
}

enum TextHighlighter {
    static let highlightFill = NSColor.dynamic(
        light: NSColor.systemYellow.withAlphaComponent(0.38),
        dark: NSColor.systemYellow.withAlphaComponent(0.28)
    )

    static func highlightRanges(in text: String, query: String) -> [NSRange] {
        let tokens = query
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty, !text.isEmpty else { return [] }

        let nsText = text as NSString
        let fullLength = nsText.length
        var ranges: [NSRange] = []

        for token in tokens {
            var searchStart = 0
            while searchStart < fullLength {
                let remaining = NSRange(location: searchStart, length: fullLength - searchStart)
                let found = nsText.range(
                    of: token,
                    options: [.caseInsensitive, .diacriticInsensitive],
                    range: remaining
                )
                guard found.location != NSNotFound, found.length > 0 else { break }
                ranges.append(found)
                searchStart = found.location + found.length
            }
        }
        return ranges.sorted { $0.location < $1.location }
    }

    static func attributed(
        _ text: String,
        query: String,
        font: NSFont,
        color: NSColor,
        lineBreakMode: NSLineBreakMode
    ) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = lineBreakMode

        let attr = NSMutableAttributedString(
            string: text,
            attributes: [
                .font: font,
                .foregroundColor: color,
                .paragraphStyle: paragraph
            ]
        )

        let ranges = highlightRanges(in: text, query: query)
        guard !ranges.isEmpty else { return attr }

        let boldFont = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
        for range in ranges {
            attr.addAttributes([
                .backgroundColor: highlightFill,
                .foregroundColor: NSColor.labelColor,
                .font: boldFont
            ], range: range)
        }
        return attr
    }
}

enum CodeHighlighter {
    private static let rules: [(regex: NSRegularExpression, color: NSColor)] = {
        let specs: [(String, NSColor)] = [
            (#"\b(func|def|class|struct|enum|protocol|extension|import|export|from|const|let|var|return|if|else|guard|for|while|switch|case|default|break|continue|try|catch|throw|throws|async|await|public|private|internal|fileprivate|final|static|override|init|self|super|true|false|nil|null|undefined|SELECT|FROM|WHERE|JOIN|ORDER BY|GROUP BY|INSERT|UPDATE|DELETE|CREATE|TABLE|AND|OR|NOT|IN|AS)\b"#, .systemPurple),
            (#"\b\d+(\.\d+)?\b"#, .systemBlue),
            (#""([^"\\]|\\.)*"(?=\s*:)"#, .systemTeal),
            (#""([^"\\]|\\.)*"|'([^'\\]|\\.)*'|`([^`\\]|\\.)*`"#, .systemRed),
            (#"(//[^\n]*|#[^\n]*|/\*[\s\S]*?\*/)"#, .tertiaryLabelColor)
        ]
        return specs.compactMap { pattern, color in
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
            return (regex, color)
        }
    }()

    static func apply(to attributed: NSMutableAttributedString) {
        let text = attributed.string
        guard text.count <= 12_000 else { return }
        let fullRange = NSRange(location: 0, length: (text as NSString).length)
        for (regex, color) in rules {
            for match in regex.matches(in: text, range: fullRange) {
                attributed.addAttribute(.foregroundColor, value: color, range: match.range)
            }
        }
    }
}

func detectContentKind(item: HistoryItem) -> ContentKind {
    if item.isImage { return .image }
    if item.isFile, let url = item.fileURL {
        let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
        return .file(url: url, isDirectory: isDir)
    }
    return detectContentKind(text: item.text)
}

func detectContentKind(text: String) -> ContentKind {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if let color = NSColor.fromHex(trimmed) {
        return .color(hex: trimmed, color: color)
    }
    if let url = URL(string: trimmed),
       ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
       url.host != nil,
       !trimmed.contains(where: { $0.isWhitespace }) {
        return .link(url: url)
    }
    let lines = text.split(whereSeparator: { $0.isNewline })
    if isCodeContent(text: trimmed, lineCount: lines.count) {
        return .code(lineCount: lines.count)
    }
    return .text
}

private func isCodeContent(text: String, lineCount: Int) -> Bool {
    if text.hasPrefix("{") && text.hasSuffix("}") { return true }
    if text.hasPrefix("[") && text.hasSuffix("]") && lineCount > 1 { return true }
    if text.hasPrefix("<!DOCTYPE html") || text.hasPrefix("<html") { return true }
    let keywords = [
        "func ", "def ", "class ", "struct ", "enum ", "import ", "const ",
        "let ", "var ", "return ", "if (", "for (", "while (", "function(",
        "SELECT ", "FROM ", "WHERE ", "curl ", "git ", "npm ", "docker ",
        "swift ", "cd ", "mkdir ", "#!/bin/", "console.log"
    ]
    for kw in keywords {
        if text.contains(kw) {
            if lineCount > 1 || text.contains(";") || text.contains("{") || kw.hasPrefix("curl") || kw.hasPrefix("git") || kw.hasPrefix("#!/") {
                return true
            }
        }
    }
    return false
}

final class HistoryRowView: NSTableRowView {
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }

    var showsPinnedDivider = false {
        didSet {
            if oldValue != showsPinnedDivider { needsDisplay = true }
        }
    }

    private var trackingArea: NSTrackingArea?
    private var isHovered = false {
        didSet {
            if oldValue != isHovered {
                needsDisplay = true
                (subviews.first as? HistoryCellView)?.setRowHovered(isHovered)
            }
        }
    }

    override var isSelected: Bool {
        didSet {
            if oldValue != isSelected {
                (subviews.first as? HistoryCellView)?.updateSelectionAppearance(isSelected: isSelected)
            }
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        isHovered = false
        showsPinnedDivider = false
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            isHovered = false
        }
    }

    func updateHoverState() {
        guard let window = self.window else {
            if isHovered { isHovered = false }
            return
        }
        let mouseInWindow = window.mouseLocationOutsideOfEventStream
        let mouseInView = convert(mouseInWindow, from: nil)
        let isInside = visibleRect.contains(mouseInView) && bounds.contains(mouseInView)
        if isHovered != isInside {
            isHovered = isInside
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let options: NSTrackingArea.Options = [
            .mouseEnteredAndExited,
            .activeInActiveApp,
            .inVisibleRect
        ]
        let area = NSTrackingArea(rect: bounds, options: options, owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area

        updateHoverState()
    }

    override func mouseEntered(with event: NSEvent) {
        updateHoverState()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
    }

    private var pillRect: NSRect {
        bounds.insetBy(dx: 6, dy: 2)
    }

    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        if isHovered && !isSelected {
            let path = NSBezierPath(roundedRect: pillRect, xRadius: 10, yRadius: 10)
            NSColor.labelColor.dynamicAlpha(0.045).setFill()
            path.fill()
        }
        drawPinnedDividerIfNeeded()
    }

    override func drawSelection(in dirtyRect: NSRect) {
        let rect = pillRect
        let path = NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10)
        NSColor.controlAccentColor.dynamicAlpha(isEmphasized ? 0.16 : 0.12).setFill()
        path.fill()

        let strokePath = NSBezierPath(roundedRect: rect.insetBy(dx: 0.25, dy: 0.25), xRadius: 10, yRadius: 10)
        NSColor.controlAccentColor.dynamicAlpha(0.22).setStroke()
        strokePath.lineWidth = 0.5
        strokePath.stroke()

        let indicator = NSBezierPath(
            roundedRect: NSRect(x: rect.minX + 4, y: bounds.midY - 9, width: 3, height: 18),
            xRadius: 1.5, yRadius: 1.5
        )
        NSColor.controlAccentColor.setFill()
        indicator.fill()
        drawPinnedDividerIfNeeded()
    }

    private func drawPinnedDividerIfNeeded() {
        guard showsPinnedDivider else { return }
        let lineRect = NSRect(x: 18, y: bounds.maxY - 0.5, width: max(0, bounds.width - 34), height: 0.5)
        NSColor.dynamic(
            light: NSColor.black.withAlphaComponent(0.08),
            dark: NSColor.white.withAlphaComponent(0.11)
        ).setFill()
        lineRect.fill()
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
        symbolView.imageScaling = .scaleNone
        symbolView.symbolConfiguration = .init(pointSize: 14, weight: .medium)
        symbolView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(symbolView)
        NSLayoutConstraint.activate([
            symbolView.centerXAnchor.constraint(equalTo: centerXAnchor),
            symbolView.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setSymbol(_ name: String?, tint: NSColor?) {
        thumbnailImage = nil
        if let name {
            symbolView.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
            symbolView.contentTintColor = tint
            symbolView.isHidden = false
        } else {
            symbolView.image = nil
            symbolView.isHidden = true
        }
        needsDisplay = true
    }

    func setImage(_ image: NSImage, aspectFill: Bool) {
        symbolView.image = nil
        symbolView.isHidden = true
        thumbnailImage = image
        cropsToFill = aspectFill
    }

    override func draw(_ dirtyRect: NSRect) {
        let clipPath = NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8)
        NSGraphicsContext.saveGraphicsState()
        clipPath.addClip()

        fillColor.setFill()
        bounds.fill()

        if let image = thumbnailImage, image.size.width > 0, image.size.height > 0 {
            let imgSize = image.size
            let targetRect: NSRect
            if cropsToFill {
                let scale = max(bounds.width / imgSize.width, bounds.height / imgSize.height)
                let w = imgSize.width * scale
                let h = imgSize.height * scale
                targetRect = NSRect(
                    x: (bounds.width - w) * 0.5,
                    y: (bounds.height - h) * 0.5,
                    width: w,
                    height: h
                )
            } else {
                let scale = min(bounds.width / imgSize.width, bounds.height / imgSize.height)
                let w = imgSize.width * scale
                let h = imgSize.height * scale
                targetRect = NSRect(
                    x: (bounds.width - w) * 0.5,
                    y: (bounds.height - h) * 0.5,
                    width: w,
                    height: h
                )
            }
            image.draw(in: targetRect, from: .zero, operation: .sourceOver, fraction: 1.0)
        }
        NSGraphicsContext.restoreGraphicsState()

        if let strokeColor {
            let borderPath = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.25, dy: 0.25), xRadius: 8, yRadius: 8)
            strokeColor.setStroke()
            borderPath.lineWidth = 0.5
            borderPath.stroke()
        }
    }
}

final class RowHoverIconButton: NSButton {
    var hoverTintColor: NSColor = .labelColor
    var normalTintColor: NSColor = .secondaryLabelColor {
        didSet { updateTint() }
    }
    private var trackingArea: NSTrackingArea?
    private var isPointerInside = false {
        didSet {
            if oldValue != isPointerInside {
                updateTint()
                needsDisplay = true
            }
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        bezelStyle = .inline
        focusRingType = .none
        imagePosition = .imageOnly
        symbolConfiguration = .init(pointSize: 10.5, weight: .semibold)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func updateTint() {
        contentTintColor = isPointerInside ? hoverTintColor : normalTintColor
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { isPointerInside = true }
    override func mouseExited(with event: NSEvent) { isPointerInside = false }

    override func draw(_ dirtyRect: NSRect) {
        if isPointerInside {
            let bg = NSColor.dynamic(
                light: NSColor.black.withAlphaComponent(0.065),
                dark: NSColor.white.withAlphaComponent(0.12)
            )
            bg.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill()
        }
        super.draw(dirtyRect)
    }
}

final class HistoryCellView: NSTableCellView {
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
    private var isRowHovered = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)

        pinIcon.image = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: "置顶")
        pinIcon.symbolConfiguration = .init(pointSize: 9.5, weight: .semibold)
        pinIcon.contentTintColor = .systemOrange
        pinIcon.isHidden = true
        pinIcon.setContentHuggingPriority(.required, for: .horizontal)
        pinIcon.setContentCompressionResistancePriority(.required, for: .horizontal)

        time.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
        time.textColor = .tertiaryLabelColor
        time.alignment = .right
        time.setContentHuggingPriority(.required, for: .horizontal)
        time.setContentCompressionResistancePriority(.required, for: .horizontal)

        metaStack.orientation = .horizontal
        metaStack.alignment = .centerY
        metaStack.spacing = 5
        metaStack.detachesHiddenViews = true
        metaStack.addArrangedSubview(pinIcon)
        metaStack.addArrangedSubview(time)
        metaStack.setContentHuggingPriority(.required, for: .horizontal)
        metaStack.setContentCompressionResistancePriority(.required, for: .horizontal)

        quickPinButton.target = self
        quickPinButton.action = #selector(quickPinTapped)
        quickPinButton.toolTip = "置顶 / 取消置顶 (⌘P)"
        quickPinButton.hoverTintColor = .systemOrange

        quickDeleteButton.image = NSImage(systemSymbolName: "trash", accessibilityDescription: "删除")
        quickDeleteButton.target = self
        quickDeleteButton.action = #selector(quickDeleteTapped)
        quickDeleteButton.toolTip = "删除记录 (⌘⌫)"
        quickDeleteButton.normalTintColor = .secondaryLabelColor
        quickDeleteButton.hoverTintColor = .systemRed

        quickActionsStack.orientation = .horizontal
        quickActionsStack.alignment = .centerY
        quickActionsStack.spacing = 2
        quickActionsStack.addArrangedSubview(quickPinButton)
        quickActionsStack.addArrangedSubview(quickDeleteButton)
        quickActionsStack.isHidden = true

        [summary, detail].forEach {
            $0.maximumNumberOfLines = 1
            $0.usesSingleLineMode = true
            $0.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        }

        [badgeView, summary, detail, metaStack, quickActionsStack].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            addSubview($0)
        }
        NSLayoutConstraint.activate([
            badgeView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            badgeView.centerYAnchor.constraint(equalTo: centerYAnchor),
            badgeView.widthAnchor.constraint(equalToConstant: 34),
            badgeView.heightAnchor.constraint(equalToConstant: 34),

            summary.leadingAnchor.constraint(equalTo: badgeView.trailingAnchor, constant: 11),
            summary.trailingAnchor.constraint(lessThanOrEqualTo: metaStack.leadingAnchor, constant: -8),
            summary.trailingAnchor.constraint(lessThanOrEqualTo: quickActionsStack.leadingAnchor, constant: -6),
            summary.topAnchor.constraint(equalTo: topAnchor, constant: 10.5),

            metaStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            metaStack.centerYAnchor.constraint(equalTo: summary.centerYAnchor),

            quickPinButton.widthAnchor.constraint(equalToConstant: 21),
            quickPinButton.heightAnchor.constraint(equalToConstant: 21),
            quickDeleteButton.widthAnchor.constraint(equalToConstant: 21),
            quickDeleteButton.heightAnchor.constraint(equalToConstant: 21),
            quickActionsStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            quickActionsStack.centerYAnchor.constraint(equalTo: summary.centerYAnchor),

            detail.leadingAnchor.constraint(equalTo: summary.leadingAnchor),
            detail.trailingAnchor.constraint(equalTo: metaStack.trailingAnchor),
            detail.topAnchor.constraint(equalTo: summary.bottomAnchor, constant: 3.5)
        ])
    }

    @objc private func quickPinTapped() { onQuickPin?() }
    @objc private func quickDeleteTapped() { onQuickDelete?() }

    func setRowHovered(_ hovered: Bool) {
        isRowHovered = hovered
        metaStack.isHidden = hovered
        quickActionsStack.isHidden = !hovered
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        if let rowView = superview as? NSTableRowView {
            updateSelectionAppearance(isSelected: rowView.isSelected)
        }
    }

    func updateSelectionAppearance(isSelected: Bool) {
        guard isPlainTextKind else { return }
        if isSelected {
            badgeView.fillColor = NSColor.controlAccentColor.dynamicAlpha(0.14)
            badgeView.setSymbol("text.alignleft", tint: .controlAccentColor)
        } else {
            badgeView.fillColor = NSColor.labelColor.dynamicAlpha(0.055)
            badgeView.setSymbol("text.alignleft", tint: .secondaryLabelColor)
        }
    }

    func configure(item: HistoryItem, thumbnail: NSImage?, highlightQuery: String = "") {
        let kind = detectContentKind(item: item)
        let lines = item.text
            .split(whereSeparator: { $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        pinIcon.isHidden = !item.isPinned
        quickPinButton.image = NSImage(
            systemSymbolName: item.isPinned ? "pin.fill" : "pin",
            accessibilityDescription: item.isPinned ? "取消置顶" : "置顶"
        )
        quickPinButton.normalTintColor = item.isPinned ? .systemOrange : .secondaryLabelColor
        setRowHovered(false)
        isPlainTextKind = false

        var summaryText = ""
        var detailText = ""
        var summaryFont = NSFont.systemFont(ofSize: 13, weight: .medium)
        var summaryTruncation: NSLineBreakMode = .byTruncatingTail
        var allowHighlight = !highlightQuery.isEmpty

        switch kind {
        case .image:
            if let thumbnail {
                badgeView.fillColor = NSColor.labelColor.dynamicAlpha(0.04)
                badgeView.strokeColor = NSColor.separatorColor.dynamicAlpha(0.45)
                badgeView.setImage(thumbnail, aspectFill: true)
            } else {
                let tint: NSColor = .systemPurple
                badgeView.fillColor = tint.dynamicAlpha(0.12)
                badgeView.strokeColor = nil
                badgeView.setSymbol("photo", tint: tint)
            }
            summaryText = lines.first ?? item.listPreview
            detailText = "图片 · \(item.sizeSummary)"

        case .file(let url, let isDirectory):
            badgeView.fillColor = .clear
            badgeView.strokeColor = nil
            let fileIcon = NSWorkspace.shared.icon(forFile: url.path)
            fileIcon.size = NSSize(width: 34, height: 34)
            badgeView.setImage(fileIcon, aspectFill: false)

            let parent = (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
            let exists = FileManager.default.fileExists(atPath: url.path)
            summaryText = item.text
            summaryTruncation = .byTruncatingMiddle
            if !exists {
                detailText = "文件已移动或删除 · \(parent)"
            } else {
                detailText = isDirectory
                    ? "文件夹 · \(parent)"
                    : "\(item.sizeSummary) · \(parent)"
            }

        case .color(let hex, let color):
            badgeView.fillColor = color
            badgeView.strokeColor = NSColor.labelColor.dynamicAlpha(0.18)
            badgeView.setSymbol(nil, tint: nil)
            summaryText = hex
            summaryFont = .monospacedSystemFont(ofSize: 12.5, weight: .semibold)
            detailText = "颜色 · \(color.rgbComponentsString)"

        case .link(let url):
            let tint: NSColor = .systemTeal
            badgeView.fillColor = tint.dynamicAlpha(0.12)
            badgeView.strokeColor = nil
            badgeView.setSymbol("link", tint: tint)
            summaryText = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
            summaryTruncation = .byTruncatingMiddle
            detailText = "链接 · \(url.host ?? "")"

        case .code(let lineCount):
            let tint: NSColor = .systemOrange
            badgeView.fillColor = tint.dynamicAlpha(0.12)
            badgeView.strokeColor = nil
            badgeView.setSymbol("curlybraces", tint: tint)

            let isSensitive = SensitiveMasker.isSensitive(item.text)
            if isSensitive { allowHighlight = false }
            let rawFirstLine = lines.first ?? item.listPreview
            summaryText = isSensitive ? SensitiveMasker.mask(rawFirstLine) : rawFirstLine
            summaryFont = .monospacedSystemFont(ofSize: 12, weight: .medium)
            if isSensitive {
                detailText = "代码 (含敏感凭证) · \(item.sizeSummary)"
            } else if !highlightQuery.isEmpty,
                      TextHighlighter.highlightRanges(in: summaryText, query: highlightQuery).isEmpty,
                      let matchedLine = lines.dropFirst().first(where: { !TextHighlighter.highlightRanges(in: $0, query: highlightQuery).isEmpty }) {
                detailText = matchedLine
            } else {
                detailText = "代码 · \(lineCount) 行 · \(item.sizeSummary)"
            }

        case .text:
            isPlainTextKind = true
            let isRowSelected = (superview as? NSTableRowView)?.isSelected == true
            badgeView.strokeColor = nil
            updateSelectionAppearance(isSelected: isRowSelected)

            let isSensitive = SensitiveMasker.isSensitive(item.text)
            if isSensitive { allowHighlight = false }
            let rawFirstLine = lines.first ?? item.listPreview
            summaryText = isSensitive ? SensitiveMasker.mask(rawFirstLine) : rawFirstLine
            if isSensitive {
                detailText = "敏感凭证 (已脱敏) · \(item.sizeSummary)"
            } else if !highlightQuery.isEmpty,
                      let matchedLine = lines.dropFirst().first(where: { !TextHighlighter.highlightRanges(in: $0, query: highlightQuery).isEmpty }) {
                detailText = matchedLine
            } else {
                detailText = lines.dropFirst().first ?? "文本 · \(item.sizeSummary)"
            }
        }

        let effectiveQuery = allowHighlight ? highlightQuery : ""
        summary.attributedStringValue = TextHighlighter.attributed(
            summaryText,
            query: effectiveQuery,
            font: summaryFont,
            color: .labelColor,
            lineBreakMode: summaryTruncation
        )
        detail.attributedStringValue = TextHighlighter.attributed(
            detailText,
            query: effectiveQuery,
            font: .systemFont(ofSize: 11, weight: .regular),
            color: .secondaryLabelColor,
            lineBreakMode: .byTruncatingTail
        )

        if Date().timeIntervalSince(item.createdAt) < 60 {
            time.stringValue = "刚刚"
        } else if Calendar.current.isDateInToday(item.createdAt) {
            time.stringValue = item.createdAt.formatted(Date.FormatStyle().hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
        } else {
            time.stringValue = item.createdAt.formatted(Date.FormatStyle().month(.twoDigits).day(.twoDigits))
        }
        toolTip = "\(item.preciseTimestamp) · \(item.sizeSummary)"
    }
}
