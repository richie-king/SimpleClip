import AppKit

private enum Checkerboard {
    static let fill = NSColor.dynamic(light: makePattern(0.96, 0.89), dark: makePattern(0.20, 0.15))
    private static func makePattern(_ a: CGFloat, _ b: CGFloat) -> NSColor {
        NSColor(patternImage: NSImage(size: NSSize(width: 16, height: 16), flipped: false) { _ in
            NSColor(white: a, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: 16, height: 16).fill()
            NSColor(white: b, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: 8, height: 8).fill(); NSRect(x: 8, y: 8, width: 8, height: 8).fill()
            return true
        })
    }
}

final class ColorSwatchView: NSView {
    private static let borderColor = NSColor.labelColor.dynamicAlpha(0.16)
    var color: NSColor = .clear { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: bounds, xRadius: 14, yRadius: 14).addClip()
        if (color.usingColorSpace(.sRGB)?.alphaComponent ?? 1) < 1 { Checkerboard.fill.setFill(); bounds.fill() }
        color.setFill(); bounds.fill()
        NSGraphicsContext.restoreGraphicsState()
        let border = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 14, yRadius: 14)
        Self.borderColor.setStroke(); border.lineWidth = 1; border.stroke()
    }
}

final class ColorPreviewCardView: NSView {
    private let swatch = ColorSwatchView()
    private let hexLabel = NSTextField(labelWithString: "")
    private let rgbLabel = NSTextField(labelWithString: "")
    private let copyHexButton = NSButton(title: "复制 HEX", target: nil, action: nil)
    private let copyRGBButton = NSButton(title: "复制 RGB", target: nil, action: nil)
    var onCopyValue: ((String) -> Void)?
    private var currentHex = "", currentRGB = ""

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        hexLabel.font = .monospacedSystemFont(ofSize: 20, weight: .bold); hexLabel.isSelectable = true
        rgbLabel.font = .monospacedSystemFont(ofSize: 12, weight: .medium); rgbLabel.textColor = .secondaryLabelColor; rgbLabel.isSelectable = true
        for (btn, sel) in [(copyHexButton, #selector(copyHex)), (copyRGBButton, #selector(copyRGB))] {
            btn.bezelStyle = .accessoryBarAction; btn.controlSize = .small; btn.font = .systemFont(ofSize: 11, weight: .medium)
            btn.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil)
            btn.symbolConfiguration = .init(pointSize: 10, weight: .medium); btn.imagePosition = .imageLeading
            btn.target = self; btn.action = sel
        }
        let row = NSStackView(views: [copyHexButton, copyRGBButton]); row.spacing = 8
        let stack = NSStackView(views: [swatch, hexLabel, rgbLabel, row])
        stack.orientation = .vertical; stack.alignment = .centerX; stack.spacing = 10
        stack.setCustomSpacing(14, after: swatch); stack.setCustomSpacing(12, after: rgbLabel)
        addAutoLayoutSubviews([stack])
        NSLayoutConstraint.activate([
            swatch.widthAnchor.constraint(equalToConstant: 184), swatch.heightAnchor.constraint(equalToConstant: 96),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor), stack.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(hex: String, color: NSColor) {
        currentHex = color.hexRGBString; currentRGB = color.rgbComponentsString
        swatch.color = color; hexLabel.stringValue = hex; rgbLabel.stringValue = currentRGB
        copyHexButton.title = "复制 HEX"; copyRGBButton.title = "复制 RGB"
    }
    @objc private func copyHex() { onCopyValue?(currentHex); flash(copyHexButton, "复制 HEX") }
    @objc private func copyRGB() { onCopyValue?(currentRGB); flash(copyRGBButton, "复制 RGB") }
    private func flash(_ btn: NSButton, _ title: String) {
        btn.title = "已复制 ✓"; DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak btn] in btn?.title = title }
    }
}

final class FramedImagePreviewView: NSView {
    private static let borderColor = NSColor.separatorColor.dynamicAlpha(0.45)
    var image: NSImage? { didSet { needsDisplay = true } }
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let p = NSLayoutConstraint.Priority(50)
        for o in [NSLayoutConstraint.Orientation.horizontal, .vertical] {
            setContentCompressionResistancePriority(p, for: o); setContentHuggingPriority(p, for: o)
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        guard let image, image.size.width > 0, image.size.height > 0 else { return }
        let avail = bounds.insetBy(dx: 6, dy: 6)
        guard avail.width > 4, avail.height > 4 else { return }
        let scale = min(1, min(avail.width / image.size.width, avail.height / image.size.height))
        let (w, h) = (round(image.size.width * scale), round(image.size.height * scale))
        let target = NSRect(x: round(avail.midX - w * 0.5), y: round(avail.midY - h * 0.5), width: w, height: h)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: target, xRadius: 8, yRadius: 8).addClip()
        Checkerboard.fill.setFill(); target.fill()
        image.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        let border = NSBezierPath(roundedRect: target.insetBy(dx: 0.25, dy: 0.25), xRadius: 8, yRadius: 8)
        Self.borderColor.setStroke(); border.lineWidth = 0.5; border.stroke()
    }
}

final class FilePreviewCardView: NSView {
    private let iconView = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let pathLabel = NSTextField(labelWithString: "")
    private let sizeLabel = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        nameLabel.font = .systemFont(ofSize: 15, weight: .semibold); nameLabel.lineBreakMode = .byTruncatingMiddle; nameLabel.alignment = .center
        pathLabel.font = .monospacedSystemFont(ofSize: 11, weight: .regular); pathLabel.textColor = .secondaryLabelColor
        pathLabel.lineBreakMode = .byTruncatingMiddle; pathLabel.alignment = .center; pathLabel.isSelectable = true
        sizeLabel.font = .systemFont(ofSize: 11.5, weight: .medium); sizeLabel.textColor = .tertiaryLabelColor; sizeLabel.alignment = .center
        let stack = NSStackView(views: [iconView, nameLabel, pathLabel, sizeLabel])
        stack.orientation = .vertical; stack.alignment = .centerX; stack.spacing = 7; stack.setCustomSpacing(12, after: iconView)
        addAutoLayoutSubviews([stack])
        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 64), iconView.heightAnchor.constraint(equalToConstant: 64),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor), stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -16)
        ])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(url: URL, sizeSummary: String, isDirectory: Bool) {
        let exists = FileManager.default.fileExists(atPath: url.path)
        let icon = NSWorkspace.shared.icon(forFile: url.path); icon.size = NSSize(width: 64, height: 64)
        iconView.image = icon; iconView.alphaValue = exists ? 1 : 0.55
        nameLabel.stringValue = url.lastPathComponent; pathLabel.stringValue = (url.path as NSString).abbreviatingWithTildeInPath
        sizeLabel.stringValue = exists ? (isDirectory ? "文件夹" : sizeSummary) : "原文件已移动或删除"
        sizeLabel.textColor = exists ? .tertiaryLabelColor : .systemOrange
    }
}

final class PreviewSurfaceView: NSView {
    private static let fill = NSColor.dynamic(light: NSColor.white.withAlphaComponent(0.62), dark: NSColor.white.withAlphaComponent(0.055))
    private static let stroke = NSColor.dynamic(light: NSColor.black.withAlphaComponent(0.08), dark: NSColor.white.withAlphaComponent(0.10))
    override func draw(_ dirtyRect: NSRect) {
        Self.fill.setFill(); NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12).fill()
        let b = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.25, dy: 0.25), xRadius: 12, yRadius: 12)
        Self.stroke.setStroke(); b.lineWidth = 0.5; b.stroke()
    }
}

final class HistoryPreviewCardView: NSView {
    let previewTypeIcon = NSImageView()
    let previewTitle = NSTextField(labelWithString: "内容预览")
    let previewSubtitle = NSTextField(labelWithString: "选择一条记录，查看完整内容")
    let pinButton = NSButton(title: "置顶", target: nil, action: nil)
    let openLinkButton = NSButton(title: "打开链接", target: nil, action: nil)
    let revealFileButton = NSButton(title: "在访达中显示", target: nil, action: nil)
    let saveImageButton = NSButton(title: "另存为", target: nil, action: nil)
    let formatJSONButton = NSButton(title: "格式化", target: nil, action: nil)
    let maskToggleButton = NSButton(title: "显示明文", target: nil, action: nil)
    let previewInfoLabel = NSTextField(labelWithString: "")
    let previewDetailLabel = NSTextField(labelWithString: "")

    private let previewSurface = PreviewSurfaceView()
    private let previewImageView = FramedImagePreviewView()
    private let previewTextView = NSTextView()
    private let previewTextScrollView = NSScrollView()
    private let previewColorCard = ColorPreviewCardView()
    private let previewFileCard = FilePreviewCardView()
    private let previewPlaceholder = NSStackView()

    var onTogglePin: (() -> Void)?, onOpenLink: (() -> Void)?, onRevealInFinder: (() -> Void)?, onSaveImage: (() -> Void)?
    var onCopyColorValue: ((String) -> Void)? { didSet { previewColorCard.onCopyValue = onCopyColorValue } }

    private var currentItem: HistoryItem?, currentKind: ContentKind = .text, currentHighlightQuery = ""
    private var currentTextFont: NSFont = .systemFont(ofSize: 13), prettyJSONCache: String?
    private var isMaskingDisabled = false, isJSONFormatted = false, currentItemSensitive = false

    override init(frame frameRect: NSRect) { super.init(frame: frameRect); setupViews() }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setupViews() {
        previewTypeIcon.symbolConfiguration = .init(pointSize: 12, weight: .medium); previewTypeIcon.contentTintColor = .secondaryLabelColor
        previewTypeIcon.setContentHuggingPriority(.required, for: .horizontal)
        previewTitle.font = .systemFont(ofSize: 11.5, weight: .semibold); previewTitle.setContentHuggingPriority(.required, for: .horizontal)
        previewSubtitle.font = .systemFont(ofSize: 11); previewSubtitle.textColor = .secondaryLabelColor
        previewSubtitle.lineBreakMode = .byTruncatingTail; previewSubtitle.setContentCompressionResistancePriority(.init(1), for: .horizontal)

        for (btn, sym, leading, sel, tip) in [
            (pinButton, "pin", true, #selector(togglePinAction), "置顶 / 取消置顶 (⌘P)"),
            (openLinkButton, "arrow.up.right", false, #selector(openLinkAction), "在默认浏览器中打开 (⌘O)"),
            (revealFileButton, "folder", true, #selector(revealFileAction), "在访达中定位高亮 (⌘R)"),
            (saveImageButton, "square.and.arrow.down", true, #selector(saveImageAction), "保存图片到本地 (⌘S)"),
            (formatJSONButton, "curlybraces.square", true, #selector(toggleJSONFormatAction), "切换 JSON 缩进格式化预览"),
            (maskToggleButton, "eye", true, #selector(toggleMaskAction), "切换敏感凭证显示/遮蔽")
        ] {
            btn.bezelStyle = .accessoryBarAction; btn.controlSize = .small; btn.font = .systemFont(ofSize: 11, weight: .medium)
            btn.image = NSImage(systemSymbolName: sym, accessibilityDescription: nil); btn.symbolConfiguration = .init(pointSize: 10, weight: .medium)
            btn.imagePosition = leading ? .imageLeading : .imageTrailing; btn.target = self; btn.action = sel; btn.toolTip = tip; btn.isHidden = true
        }

        let headerStack = NSStackView(views: [previewTypeIcon, previewTitle, previewSubtitle]); headerStack.spacing = 6; headerStack.alignment = .centerY
        let actionsStack = NSStackView(views: [formatJSONButton, maskToggleButton, saveImageButton, revealFileButton, openLinkButton, pinButton])
        actionsStack.spacing = 6; actionsStack.alignment = .centerY; actionsStack.detachesHiddenViews = true
        actionsStack.setContentCompressionResistancePriority(.required, for: .horizontal)

        previewTextView.isEditable = false; previewTextView.isSelectable = true; previewTextView.drawsBackground = false
        let para = NSMutableParagraphStyle(); para.lineSpacing = 4.5
        previewTextView.defaultParagraphStyle = para; previewTextView.textContainerInset = NSSize(width: 12, height: 12)
        previewTextView.isVerticallyResizable = true; previewTextView.isHorizontallyResizable = false
        previewTextView.autoresizingMask = [.width]; previewTextView.textContainer?.widthTracksTextView = true
        previewTextScrollView.documentView = previewTextView; previewTextScrollView.hasVerticalScroller = true
        previewTextScrollView.autohidesScrollers = true; previewTextScrollView.scrollerStyle = .overlay
        previewTextScrollView.drawsBackground = false; previewTextScrollView.borderType = .noBorder

        previewInfoLabel.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .regular); previewInfoLabel.textColor = .tertiaryLabelColor; previewInfoLabel.lineBreakMode = .byTruncatingTail
        previewDetailLabel.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .medium); previewDetailLabel.textColor = .secondaryLabelColor
        previewDetailLabel.alignment = .right; previewDetailLabel.lineBreakMode = .byTruncatingTail

        let emptyIcon = NSImageView()
        emptyIcon.image = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: nil)
        emptyIcon.symbolConfiguration = .init(pointSize: 30, weight: .light); emptyIcon.contentTintColor = .tertiaryLabelColor
        let emptyTitle = NSTextField(labelWithString: "预览"); emptyTitle.font = .systemFont(ofSize: 14, weight: .medium); emptyTitle.textColor = .secondaryLabelColor
        let emptyDetail = NSTextField(labelWithString: "选择记录查看完整内容"); emptyDetail.font = .systemFont(ofSize: 12); emptyDetail.textColor = .tertiaryLabelColor
        previewPlaceholder.orientation = .vertical; previewPlaceholder.alignment = .centerX; previewPlaceholder.spacing = 8
        [emptyIcon, emptyTitle, emptyDetail].forEach(previewPlaceholder.addArrangedSubview)

        let divider = NSBox(); divider.boxType = .custom; divider.borderWidth = 0; divider.contentViewMargins = .zero
        divider.fillColor = NSColor.dynamic(light: NSColor.black.withAlphaComponent(0.07), dark: NSColor.white.withAlphaComponent(0.09))

        previewSurface.addAutoLayoutSubviews([previewImageView, previewTextScrollView, previewColorCard, previewFileCard, previewPlaceholder, divider, previewInfoLabel, previewDetailLabel])
        addAutoLayoutSubviews([headerStack, actionsStack, previewSurface])
        NSLayoutConstraint.activate([
            headerStack.topAnchor.constraint(equalTo: topAnchor), headerStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            headerStack.trailingAnchor.constraint(lessThanOrEqualTo: actionsStack.leadingAnchor, constant: -8), headerStack.heightAnchor.constraint(equalToConstant: 24),
            actionsStack.centerYAnchor.constraint(equalTo: headerStack.centerYAnchor), actionsStack.trailingAnchor.constraint(equalTo: trailingAnchor),
            previewSurface.topAnchor.constraint(equalTo: headerStack.bottomAnchor, constant: 10), previewSurface.leadingAnchor.constraint(equalTo: leadingAnchor),
            previewSurface.trailingAnchor.constraint(equalTo: trailingAnchor), previewSurface.bottomAnchor.constraint(equalTo: bottomAnchor),
            previewInfoLabel.leadingAnchor.constraint(equalTo: previewSurface.leadingAnchor, constant: 14),
            previewInfoLabel.bottomAnchor.constraint(equalTo: previewSurface.bottomAnchor, constant: -9), previewInfoLabel.heightAnchor.constraint(equalToConstant: 14),
            previewDetailLabel.trailingAnchor.constraint(equalTo: previewSurface.trailingAnchor, constant: -14),
            previewDetailLabel.centerYAnchor.constraint(equalTo: previewInfoLabel.centerYAnchor),
            previewDetailLabel.leadingAnchor.constraint(greaterThanOrEqualTo: previewInfoLabel.trailingAnchor, constant: 8),
            divider.leadingAnchor.constraint(equalTo: previewSurface.leadingAnchor, constant: 10), divider.trailingAnchor.constraint(equalTo: previewSurface.trailingAnchor, constant: -10),
            divider.bottomAnchor.constraint(equalTo: previewInfoLabel.topAnchor, constant: -7), divider.heightAnchor.constraint(equalToConstant: 1),
            previewPlaceholder.centerXAnchor.constraint(equalTo: previewSurface.centerXAnchor), previewPlaceholder.centerYAnchor.constraint(equalTo: previewSurface.centerYAnchor, constant: -10),
            previewPlaceholder.widthAnchor.constraint(lessThanOrEqualTo: previewSurface.widthAnchor, constant: -32),
            previewColorCard.centerXAnchor.constraint(equalTo: previewSurface.centerXAnchor), previewColorCard.centerYAnchor.constraint(equalTo: previewSurface.centerYAnchor, constant: -12),
            previewColorCard.widthAnchor.constraint(equalTo: previewSurface.widthAnchor, constant: -24), previewColorCard.heightAnchor.constraint(equalToConstant: 210),
            previewFileCard.centerXAnchor.constraint(equalTo: previewSurface.centerXAnchor), previewFileCard.centerYAnchor.constraint(equalTo: previewSurface.centerYAnchor, constant: -10),
            previewFileCard.widthAnchor.constraint(equalTo: previewSurface.widthAnchor, constant: -24),
            previewImageView.topAnchor.constraint(equalTo: previewSurface.topAnchor, constant: 8), previewImageView.leadingAnchor.constraint(equalTo: previewSurface.leadingAnchor, constant: 8),
            previewImageView.trailingAnchor.constraint(equalTo: previewSurface.trailingAnchor, constant: -8), previewImageView.bottomAnchor.constraint(equalTo: divider.topAnchor, constant: -8),
            previewTextScrollView.topAnchor.constraint(equalTo: previewSurface.topAnchor, constant: 4), previewTextScrollView.leadingAnchor.constraint(equalTo: previewSurface.leadingAnchor, constant: 4),
            previewTextScrollView.trailingAnchor.constraint(equalTo: previewSurface.trailingAnchor, constant: -4), previewTextScrollView.bottomAnchor.constraint(equalTo: divider.topAnchor, constant: -6)
        ])
    }

    @objc private func togglePinAction() { onTogglePin?() }
    @objc private func openLinkAction() { onOpenLink?() }
    @objc private func revealFileAction() { onRevealInFinder?() }
    @objc private func saveImageAction() { onSaveImage?() }
    @objc private func toggleJSONFormatAction() {
        isJSONFormatted.toggle(); formatJSONButton.title = isJSONFormatted ? "原始" : "格式化"
        formatJSONButton.contentTintColor = isJSONFormatted ? .controlAccentColor : .secondaryLabelColor; updateTextContent()
    }
    @objc private func toggleMaskAction() { isMaskingDisabled.toggle(); updateMaskButton(); updateTextContent() }

    private func updateMaskButton() {
        maskToggleButton.title = isMaskingDisabled ? "遮蔽凭证" : "显示明文"
        maskToggleButton.image = NSImage(systemSymbolName: isMaskingDisabled ? "eye.slash" : "eye", accessibilityDescription: nil)
    }

    private func setHeader(_ symbol: String, _ tint: NSColor, _ title: String, _ subtitle: String, _ detail: String) {
        previewTypeIcon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        previewTypeIcon.contentTintColor = tint; previewTitle.stringValue = title
        previewSubtitle.stringValue = subtitle; previewDetailLabel.stringValue = detail
    }

    private static func prettyJSON(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (t.hasPrefix("{") && t.hasSuffix("}")) || (t.hasPrefix("[") && t.hasSuffix("]")),
              let data = t.data(using: .utf8), let obj = try? JSONSerialization.jsonObject(with: data),
              let pretty = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
              let str = String(data: pretty, encoding: .utf8), str != t else { return nil }
        return str
    }

    func showEmptyState() {
        currentItem = nil; currentHighlightQuery = ""; isMaskingDisabled = false; currentItemSensitive = false
        hideAllCards(); previewPlaceholder.isHidden = false
        setHeader("doc.text", .secondaryLabelColor, "内容预览", "选择一条记录，查看完整内容", "")
        previewInfoLabel.stringValue = "回车粘贴 · ⌥回车纯文本"
    }

    func display(item: HistoryItem, images: ImageVault, highlightQuery: String = "") {
        if currentItem?.id != item.id {
            isMaskingDisabled = false; isJSONFormatted = false
            formatJSONButton.title = "格式化"; formatJSONButton.contentTintColor = .secondaryLabelColor
        }
        currentItem = item; currentHighlightQuery = highlightQuery; prettyJSONCache = nil
        updateMaskButton(); previewPlaceholder.isHidden = true; hideAllCards()
        previewInfoLabel.stringValue = item.preciseTimestamp; previewInfoLabel.toolTip = "复制时间：\(item.preciseTimestamp)"
        pinButton.isHidden = false; pinButton.title = item.isPinned ? "已置顶" : "置顶"
        pinButton.image = NSImage(systemSymbolName: item.isPinned ? "pin.fill" : "pin", accessibilityDescription: nil)
        pinButton.contentTintColor = item.isPinned ? .systemOrange : .secondaryLabelColor

        let rel = "\(Date().timeIntervalSince(item.createdAt) < 60 ? "刚刚" : item.createdAt.formatted(.relative(presentation: .named)))复制"
        let kind = detectContentKind(item: item)
        currentKind = kind; currentItemSensitive = false

        switch kind {
        case .image:
            previewImageView.isHidden = false; setHeader("photo", .systemPurple, "图片", rel, item.sizeSummary)
            let img = images.image(for: item.id); previewImageView.image = img; saveImageButton.isHidden = (img == nil)
            if img == nil { previewInfoLabel.stringValue = "图片文件已丢失，无法预览" }
        case .file(let url, let isDir):
            previewFileCard.isHidden = false; revealFileButton.isHidden = false
            setHeader(isDir ? "folder" : "doc", .systemBlue, isDir ? "文件夹" : "文件", rel, isDir ? "本地目录" : item.sizeSummary)
            previewFileCard.configure(url: url, sizeSummary: item.sizeSummary, isDirectory: isDir)
        case .color(let hex, let color):
            previewColorCard.isHidden = false
            setHeader("paintpalette", .systemPink, "颜色", rel, "\(color.hexRGBString) · \(color.rgbComponentsString)")
            previewColorCard.configure(hex: hex, color: color)
        case .link(let url):
            previewTextScrollView.isHidden = false; openLinkButton.isHidden = false
            setHeader("link", .systemTeal, "链接", "\(rel) · \(url.host ?? "")", "\(item.text.count) 字符")
            currentTextFont = .systemFont(ofSize: 13); updateTextContent()
        case .code(let lineCount):
            previewTextScrollView.isHidden = false; currentItemSensitive = SensitiveMasker.isSensitive(item.text)
            maskToggleButton.isHidden = !currentItemSensitive
            if !currentItemSensitive, let pretty = Self.prettyJSON(item.text) { prettyJSONCache = pretty; formatJSONButton.isHidden = false }
            setHeader("curlybraces", .systemOrange, currentItemSensitive ? "代码 (含敏感凭证)" : (prettyJSONCache != nil ? "JSON" : "代码"), rel, "\(lineCount) 行 · \(item.text.count) 字符")
            currentTextFont = .monospacedSystemFont(ofSize: 12.5, weight: .regular); updateTextContent()
        case .text:
            previewTextScrollView.isHidden = false; currentItemSensitive = SensitiveMasker.isSensitive(item.text)
            maskToggleButton.isHidden = !currentItemSensitive
            let lines = max(1, item.text.utf8.reduce(1) { $0 + ($1 == 10 ? 1 : 0) })
            setHeader("text.alignleft", .secondaryLabelColor, currentItemSensitive ? "敏感凭证文本" : "文本", rel, lines > 1 ? "\(lines) 行 · \(item.text.count) 字符" : "\(item.text.count) 字符")
            currentTextFont = .systemFont(ofSize: 13); updateTextContent()
        }
    }

    private func hideAllCards() {
        [pinButton, openLinkButton, revealFileButton, saveImageButton, formatJSONButton, maskToggleButton,
         previewImageView, previewTextScrollView, previewColorCard, previewFileCard].forEach { $0.isHidden = true }
        previewImageView.image = nil
    }

    private func updateTextContent() {
        guard let item = currentItem else { return }
        let shouldMask = currentItemSensitive && !isMaskingDisabled
        let displayText = shouldMask ? SensitiveMasker.mask(item.text) : (isJSONFormatted ? (prettyJSONCache ?? item.text) : item.text)
        let para = NSMutableParagraphStyle(); para.lineSpacing = 4.5
        let baseColor: NSColor = { if case .link = currentKind { return .linkColor }; return .textColor }()
        let attr = NSMutableAttributedString(string: displayText, attributes: [.font: currentTextFont, .foregroundColor: baseColor, .paragraphStyle: para])
        if case .code = currentKind, !shouldMask { CodeHighlighter.apply(to: attr) }
        var firstMatch: NSRange?
        if !shouldMask, !currentHighlightQuery.isEmpty {
            let ranges = TextHighlighter.highlightRanges(in: displayText, query: currentHighlightQuery)
            firstMatch = ranges.first
            let bold = NSFontManager.shared.convert(currentTextFont, toHaveTrait: .boldFontMask)
            attr.beginEditing()
            for r in ranges { attr.addAttributes([.backgroundColor: TextHighlighter.highlightFill, .foregroundColor: NSColor.labelColor, .font: bold], range: r) }
            attr.endEditing()
        }
        previewTextView.textStorage?.setAttributedString(attr)
        if let firstMatch { previewTextView.scrollRangeToVisible(firstMatch) } else { previewTextView.scroll(.zero) }
    }
}
