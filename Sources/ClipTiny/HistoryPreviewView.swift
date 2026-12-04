import AppKit

private func drawCheckerboard(in rect: NSRect, tileSize: CGFloat = 8) {
    let light = NSColor.dynamic(
        light: NSColor(white: 0.96, alpha: 1),
        dark: NSColor(white: 0.20, alpha: 1)
    )
    let dark = NSColor.dynamic(
        light: NSColor(white: 0.89, alpha: 1),
        dark: NSColor(white: 0.15, alpha: 1)
    )
    light.setFill()
    rect.fill()

    dark.setFill()
    let cols = Int(ceil(rect.width / tileSize))
    let rows = Int(ceil(rect.height / tileSize))
    for r in 0..<rows {
        for c in 0..<cols where (r + c) % 2 == 1 {
            let cell = NSRect(
                x: rect.minX + CGFloat(c) * tileSize,
                y: rect.minY + CGFloat(r) * tileSize,
                width: tileSize,
                height: tileSize
            ).intersection(rect)
            if !cell.isNull { cell.fill() }
        }
    }
}

final class ColorSwatchView: NSView {
    var color: NSColor = .clear { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds, xRadius: 14, yRadius: 14)
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        if (color.usingColorSpace(.sRGB)?.alphaComponent ?? 1.0) < 1.0 {
            drawCheckerboard(in: bounds, tileSize: 8)
        }
        color.setFill()
        bounds.fill()
        NSGraphicsContext.restoreGraphicsState()

        let border = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 14, yRadius: 14)
        NSColor.labelColor.dynamicAlpha(0.16).setStroke()
        border.lineWidth = 1.0
        border.stroke()
    }
}

final class ColorPreviewCardView: NSView {
    private let swatchView = ColorSwatchView()
    private let hexLabel = NSTextField(labelWithString: "")
    private let rgbLabel = NSTextField(labelWithString: "")
    private let copyHexButton = NSButton(title: "复制 HEX", target: nil, action: nil)
    private let copyRGBButton = NSButton(title: "复制 RGB", target: nil, action: nil)

    var onCopyValue: ((String) -> Void)?
    private var currentHex = ""
    private var currentRGB = ""

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)

        hexLabel.font = .monospacedSystemFont(ofSize: 20, weight: .bold)
        hexLabel.textColor = .labelColor
        hexLabel.isSelectable = true

        rgbLabel.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
        rgbLabel.textColor = .secondaryLabelColor
        rgbLabel.isSelectable = true

        for (btn, selector) in [(copyHexButton, #selector(copyHex)), (copyRGBButton, #selector(copyRGB))] {
            btn.bezelStyle = .accessoryBarAction
            btn.controlSize = .small
            btn.font = .systemFont(ofSize: 11, weight: .medium)
            btn.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil)
            btn.symbolConfiguration = .init(pointSize: 10, weight: .medium)
            btn.imagePosition = .imageLeading
            btn.target = self
            btn.action = selector
        }

        let buttonRow = NSStackView(views: [copyHexButton, copyRGBButton])
        buttonRow.orientation = .horizontal
        buttonRow.spacing = 8

        let stack = NSStackView(views: [swatchView, hexLabel, rgbLabel, buttonRow])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 10
        stack.setCustomSpacing(14, after: swatchView)
        stack.setCustomSpacing(12, after: rgbLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            swatchView.widthAnchor.constraint(equalToConstant: 184),
            swatchView.heightAnchor.constraint(equalToConstant: 96),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(hex: String, color: NSColor) {
        currentHex = color.hexRGBString
        currentRGB = color.rgbComponentsString
        swatchView.color = color
        hexLabel.stringValue = hex
        rgbLabel.stringValue = currentRGB
        copyHexButton.title = "复制 HEX"
        copyRGBButton.title = "复制 RGB"
    }

    @objc private func copyHex() {
        onCopyValue?(currentHex)
        flashCopied(copyHexButton, original: "复制 HEX")
    }

    @objc private func copyRGB() {
        onCopyValue?(currentRGB)
        flashCopied(copyRGBButton, original: "复制 RGB")
    }

    private func flashCopied(_ button: NSButton, original: String) {
        button.title = "已复制 ✓"
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak button] in
            button?.title = original
        }
    }
}

final class FramedImagePreviewView: NSView {
    var image: NSImage? {
        didSet { needsDisplay = true }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setContentCompressionResistancePriority(NSLayoutConstraint.Priority(50), for: .horizontal)
        setContentCompressionResistancePriority(NSLayoutConstraint.Priority(50), for: .vertical)
        setContentHuggingPriority(NSLayoutConstraint.Priority(50), for: .horizontal)
        setContentHuggingPriority(NSLayoutConstraint.Priority(50), for: .vertical)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let image, image.size.width > 0, image.size.height > 0 else { return }

        let avail = bounds.insetBy(dx: 6, dy: 6)
        guard avail.width > 4, avail.height > 4 else { return }

        let scale = min(1.0, min(avail.width / image.size.width, avail.height / image.size.height))
        let w = round(image.size.width * scale)
        let h = round(image.size.height * scale)
        let target = NSRect(
            x: round(avail.midX - w * 0.5),
            y: round(avail.midY - h * 0.5),
            width: w,
            height: h
        )

        let clip = NSBezierPath(roundedRect: target, xRadius: 8, yRadius: 8)
        NSGraphicsContext.saveGraphicsState()
        clip.addClip()
        drawCheckerboard(in: target, tileSize: 8)
        image.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1.0)
        NSGraphicsContext.restoreGraphicsState()

        let border = NSBezierPath(roundedRect: target.insetBy(dx: 0.25, dy: 0.25), xRadius: 8, yRadius: 8)
        NSColor.separatorColor.dynamicAlpha(0.45).setStroke()
        border.lineWidth = 0.5
        border.stroke()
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
        iconView.symbolConfiguration = .init(pointSize: 48, weight: .regular)

        nameLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        nameLabel.textColor = .labelColor
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.alignment = .center

        pathLabel.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        pathLabel.textColor = .secondaryLabelColor
        pathLabel.lineBreakMode = .byTruncatingMiddle
        pathLabel.alignment = .center
        pathLabel.isSelectable = true

        sizeLabel.font = .systemFont(ofSize: 11.5, weight: .medium)
        sizeLabel.textColor = .tertiaryLabelColor
        sizeLabel.alignment = .center

        let stack = NSStackView(views: [iconView, nameLabel, pathLabel, sizeLabel])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 7
        stack.setCustomSpacing(12, after: iconView)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 64),
            iconView.heightAnchor.constraint(equalToConstant: 64),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -16)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(url: URL, sizeSummary: String, isDirectory: Bool) {
        let exists = FileManager.default.fileExists(atPath: url.path)
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icon.size = NSSize(width: 64, height: 64)
        iconView.image = icon
        iconView.alphaValue = exists ? 1.0 : 0.55
        nameLabel.stringValue = url.lastPathComponent
        pathLabel.stringValue = (url.path as NSString).abbreviatingWithTildeInPath

        if !exists {
            sizeLabel.stringValue = "原文件已移动或删除"
            sizeLabel.textColor = .systemOrange
        } else {
            sizeLabel.stringValue = isDirectory ? "文件夹" : sizeSummary
            sizeLabel.textColor = .tertiaryLabelColor
        }
    }
}

final class PreviewSurfaceView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let fill = NSColor.dynamic(
            light: NSColor.white.withAlphaComponent(0.62),
            dark: NSColor.white.withAlphaComponent(0.055)
        )
        let stroke = NSColor.dynamic(
            light: NSColor.black.withAlphaComponent(0.08),
            dark: NSColor.white.withAlphaComponent(0.10)
        )

        let path = NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12)
        fill.setFill()
        path.fill()

        let border = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.25, dy: 0.25), xRadius: 12, yRadius: 12)
        stroke.setStroke()
        border.lineWidth = 0.5
        border.stroke()
    }
}

final class HistoryPreviewCardView: NSView {
    // Header 区域
    let previewTypeIcon = NSImageView()
    let previewTitle = NSTextField(labelWithString: "内容预览")
    let previewSubtitle = NSTextField(labelWithString: "选择一条记录，查看完整内容")
    let pinButton = NSButton(title: "置顶", target: nil, action: nil)
    let openLinkButton = NSButton(title: "打开链接", target: nil, action: nil)
    let revealFileButton = NSButton(title: "在访达中显示", target: nil, action: nil)
    let saveImageButton = NSButton(title: "另存为", target: nil, action: nil)
    let formatJSONButton = NSButton(title: "格式化", target: nil, action: nil)
    let maskToggleButton = NSButton(title: "显示明文", target: nil, action: nil)

    // 容器卡片与内部视图
    private let previewSurface = PreviewSurfaceView()
    private let previewImageView = FramedImagePreviewView()
    private let previewTextView = NSTextView()
    private let previewTextScrollView = NSScrollView()
    private let previewColorCard = ColorPreviewCardView()
    private let previewFileCard = FilePreviewCardView()
    private let previewPlaceholder = NSStackView()

    // 底部信息栏
    let previewInfoLabel = NSTextField(labelWithString: "")
    let previewDetailLabel = NSTextField(labelWithString: "")

    var onTogglePin: (() -> Void)?
    var onOpenLink: (() -> Void)?
    var onRevealInFinder: (() -> Void)?
    var onSaveImage: (() -> Void)?
    var onCopyColorValue: ((String) -> Void)? {
        didSet { previewColorCard.onCopyValue = onCopyColorValue }
    }

    private var currentItem: HistoryItem?
    private var currentKind: ContentKind = .text
    private var currentHighlightQuery = ""
    private var currentTextFont: NSFont = .systemFont(ofSize: 13)
    private var isMaskingDisabled = false
    private var prettyJSONCache: String?
    private var isJSONFormatted = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func configureActionButton(
        _ button: NSButton,
        symbol: String,
        imageLeading: Bool,
        action: Selector,
        toolTip: String
    ) {
        button.bezelStyle = .accessoryBarAction
        button.controlSize = .small
        button.font = .systemFont(ofSize: 11, weight: .medium)
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        button.symbolConfiguration = .init(pointSize: 10, weight: .medium)
        button.imagePosition = imageLeading ? .imageLeading : .imageTrailing
        button.target = self
        button.action = action
        button.toolTip = toolTip
        button.isHidden = true
    }

    private func setupViews() {
        previewTypeIcon.symbolConfiguration = .init(pointSize: 12, weight: .medium)
        previewTypeIcon.contentTintColor = .secondaryLabelColor
        previewTypeIcon.setContentHuggingPriority(.required, for: .horizontal)

        previewTitle.font = .systemFont(ofSize: 11.5, weight: .semibold)
        previewTitle.textColor = .labelColor
        previewTitle.setContentHuggingPriority(.required, for: .horizontal)

        previewSubtitle.font = .systemFont(ofSize: 11)
        previewSubtitle.textColor = .secondaryLabelColor
        previewSubtitle.lineBreakMode = .byTruncatingTail
        previewSubtitle.setContentCompressionResistancePriority(.init(1), for: .horizontal)

        configureActionButton(
            pinButton,
            symbol: "pin",
            imageLeading: true,
            action: #selector(togglePinAction),
            toolTip: "置顶 / 取消置顶 (⌘P)"
        )
        configureActionButton(
            openLinkButton,
            symbol: "arrow.up.right",
            imageLeading: false,
            action: #selector(openLinkAction),
            toolTip: "在默认浏览器中打开 (⌘O)"
        )
        configureActionButton(
            revealFileButton,
            symbol: "folder",
            imageLeading: true,
            action: #selector(revealFileAction),
            toolTip: "在访达中定位高亮 (⌘R)"
        )
        configureActionButton(
            saveImageButton,
            symbol: "square.and.arrow.down",
            imageLeading: true,
            action: #selector(saveImageAction),
            toolTip: "保存图片到本地 (⌘S)"
        )
        configureActionButton(
            formatJSONButton,
            symbol: "curlybraces.square",
            imageLeading: true,
            action: #selector(toggleJSONFormatAction),
            toolTip: "切换 JSON 缩进格式化预览"
        )
        configureActionButton(
            maskToggleButton,
            symbol: "eye",
            imageLeading: true,
            action: #selector(toggleMaskAction),
            toolTip: "切换敏感凭证显示/遮蔽"
        )

        let headerStack = NSStackView(views: [previewTypeIcon, previewTitle, previewSubtitle])
        headerStack.orientation = .horizontal
        headerStack.spacing = 6
        headerStack.alignment = .centerY

        let actionsStack = NSStackView(views: [
            formatJSONButton, maskToggleButton, saveImageButton, revealFileButton, openLinkButton, pinButton
        ])
        actionsStack.orientation = .horizontal
        actionsStack.spacing = 6
        actionsStack.alignment = .centerY
        actionsStack.detachesHiddenViews = true
        actionsStack.setContentCompressionResistancePriority(.required, for: .horizontal)

        previewTextView.isEditable = false
        previewTextView.isSelectable = true
        previewTextView.drawsBackground = false
        previewTextView.textColor = .textColor
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4.5
        previewTextView.defaultParagraphStyle = paragraph
        previewTextView.textContainerInset = NSSize(width: 12, height: 12)
        previewTextView.isVerticallyResizable = true
        previewTextView.isHorizontallyResizable = false
        previewTextView.autoresizingMask = [.width]
        previewTextView.textContainer?.widthTracksTextView = true

        previewTextScrollView.documentView = previewTextView
        previewTextScrollView.hasVerticalScroller = true
        previewTextScrollView.autohidesScrollers = true
        previewTextScrollView.scrollerStyle = .overlay
        previewTextScrollView.drawsBackground = false
        previewTextScrollView.borderType = .noBorder

        previewInfoLabel.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
        previewInfoLabel.textColor = .tertiaryLabelColor
        previewInfoLabel.lineBreakMode = .byTruncatingTail

        previewDetailLabel.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .medium)
        previewDetailLabel.textColor = .secondaryLabelColor
        previewDetailLabel.alignment = .right
        previewDetailLabel.lineBreakMode = .byTruncatingTail

        let emptyIcon = NSImageView()
        emptyIcon.image = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: nil)
        emptyIcon.symbolConfiguration = .init(pointSize: 30, weight: .light)
        emptyIcon.contentTintColor = .tertiaryLabelColor

        let emptyTitle = NSTextField(labelWithString: "预览")
        emptyTitle.font = .systemFont(ofSize: 14, weight: .medium)
        emptyTitle.textColor = .secondaryLabelColor

        let emptyDetail = NSTextField(labelWithString: "选择记录查看完整内容")
        emptyDetail.font = .systemFont(ofSize: 12)
        emptyDetail.textColor = .tertiaryLabelColor

        previewPlaceholder.orientation = .vertical
        previewPlaceholder.alignment = .centerX
        previewPlaceholder.spacing = 8
        [emptyIcon, emptyTitle, emptyDetail].forEach { previewPlaceholder.addArrangedSubview($0) }

        let metadataDivider = NSBox()
        metadataDivider.boxType = .custom
        metadataDivider.borderWidth = 0
        metadataDivider.fillColor = NSColor.dynamic(
            light: NSColor.black.withAlphaComponent(0.07),
            dark: NSColor.white.withAlphaComponent(0.09)
        )
        metadataDivider.contentViewMargins = .zero

        [previewImageView, previewTextScrollView, previewColorCard, previewFileCard, previewPlaceholder,
         metadataDivider, previewInfoLabel, previewDetailLabel].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            previewSurface.addSubview($0)
        }

        [headerStack, actionsStack, previewSurface].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            addSubview($0)
        }

        NSLayoutConstraint.activate([
            headerStack.topAnchor.constraint(equalTo: topAnchor),
            headerStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            headerStack.trailingAnchor.constraint(lessThanOrEqualTo: actionsStack.leadingAnchor, constant: -8),
            headerStack.heightAnchor.constraint(equalToConstant: 24),

            actionsStack.centerYAnchor.constraint(equalTo: headerStack.centerYAnchor),
            actionsStack.trailingAnchor.constraint(equalTo: trailingAnchor),

            previewSurface.topAnchor.constraint(equalTo: headerStack.bottomAnchor, constant: 10),
            previewSurface.leadingAnchor.constraint(equalTo: leadingAnchor),
            previewSurface.trailingAnchor.constraint(equalTo: trailingAnchor),
            previewSurface.bottomAnchor.constraint(equalTo: bottomAnchor),

            previewInfoLabel.leadingAnchor.constraint(equalTo: previewSurface.leadingAnchor, constant: 14),
            previewInfoLabel.bottomAnchor.constraint(equalTo: previewSurface.bottomAnchor, constant: -9),
            previewInfoLabel.heightAnchor.constraint(equalToConstant: 14),

            previewDetailLabel.trailingAnchor.constraint(equalTo: previewSurface.trailingAnchor, constant: -14),
            previewDetailLabel.centerYAnchor.constraint(equalTo: previewInfoLabel.centerYAnchor),
            previewDetailLabel.leadingAnchor.constraint(greaterThanOrEqualTo: previewInfoLabel.trailingAnchor, constant: 8),

            metadataDivider.leadingAnchor.constraint(equalTo: previewSurface.leadingAnchor, constant: 10),
            metadataDivider.trailingAnchor.constraint(equalTo: previewSurface.trailingAnchor, constant: -10),
            metadataDivider.bottomAnchor.constraint(equalTo: previewInfoLabel.topAnchor, constant: -7),
            metadataDivider.heightAnchor.constraint(equalToConstant: 1),

            previewPlaceholder.centerXAnchor.constraint(equalTo: previewSurface.centerXAnchor),
            previewPlaceholder.centerYAnchor.constraint(equalTo: previewSurface.centerYAnchor, constant: -10),
            previewPlaceholder.widthAnchor.constraint(lessThanOrEqualTo: previewSurface.widthAnchor, constant: -32),

            previewColorCard.centerXAnchor.constraint(equalTo: previewSurface.centerXAnchor),
            previewColorCard.centerYAnchor.constraint(equalTo: previewSurface.centerYAnchor, constant: -12),
            previewColorCard.widthAnchor.constraint(equalTo: previewSurface.widthAnchor, constant: -24),
            previewColorCard.heightAnchor.constraint(equalToConstant: 210),

            previewFileCard.centerXAnchor.constraint(equalTo: previewSurface.centerXAnchor),
            previewFileCard.centerYAnchor.constraint(equalTo: previewSurface.centerYAnchor, constant: -10),
            previewFileCard.widthAnchor.constraint(equalTo: previewSurface.widthAnchor, constant: -24),

            previewImageView.topAnchor.constraint(equalTo: previewSurface.topAnchor, constant: 8),
            previewImageView.leadingAnchor.constraint(equalTo: previewSurface.leadingAnchor, constant: 8),
            previewImageView.trailingAnchor.constraint(equalTo: previewSurface.trailingAnchor, constant: -8),
            previewImageView.bottomAnchor.constraint(equalTo: metadataDivider.topAnchor, constant: -8),

            previewTextScrollView.topAnchor.constraint(equalTo: previewSurface.topAnchor, constant: 4),
            previewTextScrollView.leadingAnchor.constraint(equalTo: previewSurface.leadingAnchor, constant: 4),
            previewTextScrollView.trailingAnchor.constraint(equalTo: previewSurface.trailingAnchor, constant: -4),
            previewTextScrollView.bottomAnchor.constraint(equalTo: metadataDivider.topAnchor, constant: -6)
        ])
    }

    @objc private func togglePinAction() {
        onTogglePin?()
    }

    @objc private func openLinkAction() {
        onOpenLink?()
    }

    @objc private func revealFileAction() {
        onRevealInFinder?()
    }

    @objc private func saveImageAction() {
        onSaveImage?()
    }

    @objc private func toggleJSONFormatAction() {
        isJSONFormatted.toggle()
        formatJSONButton.title = isJSONFormatted ? "原始" : "格式化"
        formatJSONButton.contentTintColor = isJSONFormatted ? .controlAccentColor : .secondaryLabelColor
        updateTextContent()
    }

    private static func prettyPrintedJSON(from text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (trimmed.hasPrefix("{") && trimmed.hasSuffix("}"))
            || (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")),
            let data = trimmed.data(using: .utf8),
            let obj = try? JSONSerialization.jsonObject(with: data),
            let pretty = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
            let formatted = String(data: pretty, encoding: .utf8),
            formatted != trimmed
        else { return nil }
        return formatted
    }

    @objc private func toggleMaskAction() {
        isMaskingDisabled.toggle()
        updateMaskButtonState()
        updateTextContent()
    }

    private func updatePinButtonState(isPinned: Bool) {
        pinButton.isHidden = false
        pinButton.title = isPinned ? "已置顶" : "置顶"
        pinButton.image = NSImage(systemSymbolName: isPinned ? "pin.fill" : "pin", accessibilityDescription: nil)
        pinButton.contentTintColor = isPinned ? .systemOrange : .secondaryLabelColor
    }

    private func updateMaskButtonState() {
        if isMaskingDisabled {
            maskToggleButton.title = "遮蔽凭证"
            maskToggleButton.image = NSImage(systemSymbolName: "eye.slash", accessibilityDescription: nil)
        } else {
            maskToggleButton.title = "显示明文"
            maskToggleButton.image = NSImage(systemSymbolName: "eye", accessibilityDescription: nil)
        }
    }

    func showEmptyState() {
        currentItem = nil
        currentHighlightQuery = ""
        isMaskingDisabled = false
        hideAllContentCards()
        previewPlaceholder.isHidden = false

        previewTypeIcon.image = NSImage(systemSymbolName: "doc.text", accessibilityDescription: nil)
        previewTypeIcon.contentTintColor = .secondaryLabelColor
        previewTitle.stringValue = "内容预览"
        previewSubtitle.stringValue = "选择一条记录，查看完整内容"
        previewInfoLabel.stringValue = "回车粘贴 · ⌥回车纯文本"
        previewDetailLabel.stringValue = ""
    }

    func display(item: HistoryItem, images: ImageVault, highlightQuery: String = "") {
        if currentItem?.id != item.id {
            isMaskingDisabled = false
            isJSONFormatted = false
            formatJSONButton.title = "格式化"
            formatJSONButton.contentTintColor = .secondaryLabelColor
        }
        currentItem = item
        currentHighlightQuery = highlightQuery
        prettyJSONCache = nil
        updateMaskButtonState()

        previewPlaceholder.isHidden = true
        previewInfoLabel.stringValue = item.preciseTimestamp
        previewInfoLabel.toolTip = "复制时间：\(item.preciseTimestamp)"

        hideAllContentCards()
        updatePinButtonState(isPinned: item.isPinned)

        let rel = "\(relativeDate(item.createdAt))复制"
        let kind = detectContentKind(item: item)
        currentKind = kind
        switch kind {
        case .image:
            previewImageView.isHidden = false

            previewTypeIcon.image = NSImage(systemSymbolName: "photo", accessibilityDescription: nil)
            previewTypeIcon.contentTintColor = .systemPurple
            previewTitle.stringValue = "图片"
            previewSubtitle.stringValue = rel
            previewDetailLabel.stringValue = item.sizeSummary

            let image = images.image(for: item.id)
            previewImageView.image = image
            saveImageButton.isHidden = (image == nil)
            if image == nil {
                previewInfoLabel.stringValue = "图片文件已丢失，无法预览"
            }

        case .file(let url, let isDirectory):
            previewFileCard.isHidden = false
            revealFileButton.isHidden = false

            previewTypeIcon.image = NSImage(systemSymbolName: isDirectory ? "folder" : "doc", accessibilityDescription: nil)
            previewTypeIcon.contentTintColor = .systemBlue
            previewTitle.stringValue = isDirectory ? "文件夹" : "文件"
            previewSubtitle.stringValue = rel
            previewDetailLabel.stringValue = isDirectory ? "本地目录" : item.sizeSummary
            previewFileCard.configure(url: url, sizeSummary: item.sizeSummary, isDirectory: isDirectory)

        case .color(let hex, let color):
            previewColorCard.isHidden = false

            previewTypeIcon.image = NSImage(systemSymbolName: "paintpalette", accessibilityDescription: nil)
            previewTypeIcon.contentTintColor = .systemPink
            previewTitle.stringValue = "颜色"
            previewSubtitle.stringValue = rel
            previewDetailLabel.stringValue = "\(color.hexRGBString) · \(color.rgbComponentsString)"
            previewColorCard.configure(hex: hex, color: color)

        case .link(let url):
            previewTextScrollView.isHidden = false
            openLinkButton.isHidden = false

            previewTypeIcon.image = NSImage(systemSymbolName: "link", accessibilityDescription: nil)
            previewTypeIcon.contentTintColor = .systemTeal
            previewTitle.stringValue = "链接"
            previewSubtitle.stringValue = "\(rel) · \(url.host ?? "")"
            previewDetailLabel.stringValue = "\(item.text.count) 字符"

            currentTextFont = .systemFont(ofSize: 13)
            updateTextContent()

        case .code(let lineCount):
            previewTextScrollView.isHidden = false

            let isSensitive = SensitiveMasker.isSensitive(item.text)
            maskToggleButton.isHidden = !isSensitive
            if !isSensitive, let pretty = Self.prettyPrintedJSON(from: item.text) {
                prettyJSONCache = pretty
                formatJSONButton.isHidden = false
            }

            previewTypeIcon.image = NSImage(systemSymbolName: "curlybraces", accessibilityDescription: nil)
            previewTypeIcon.contentTintColor = .systemOrange
            previewTitle.stringValue = isSensitive ? "代码 (含敏感凭证)" : (prettyJSONCache != nil ? "JSON" : "代码")
            previewSubtitle.stringValue = rel
            previewDetailLabel.stringValue = "\(lineCount) 行 · \(item.text.count) 字符"

            currentTextFont = .monospacedSystemFont(ofSize: 12.5, weight: .regular)
            updateTextContent()

        case .text:
            previewTextScrollView.isHidden = false

            let isSensitive = SensitiveMasker.isSensitive(item.text)
            maskToggleButton.isHidden = !isSensitive

            previewTypeIcon.image = NSImage(systemSymbolName: "text.alignleft", accessibilityDescription: nil)
            previewTypeIcon.contentTintColor = .secondaryLabelColor
            previewTitle.stringValue = isSensitive ? "敏感凭证文本" : "文本"
            previewSubtitle.stringValue = rel

            let lineCount = max(1, item.text.split(whereSeparator: \.isNewline).count)
            previewDetailLabel.stringValue = lineCount > 1
                ? "\(lineCount) 行 · \(item.text.count) 字符"
                : "\(item.text.count) 字符"

            currentTextFont = .systemFont(ofSize: 13)
            updateTextContent()
        }
    }

    private func hideAllContentCards() {
        pinButton.isHidden = true
        openLinkButton.isHidden = true
        revealFileButton.isHidden = true
        saveImageButton.isHidden = true
        formatJSONButton.isHidden = true
        maskToggleButton.isHidden = true
        previewImageView.isHidden = true
        previewImageView.image = nil
        previewTextScrollView.isHidden = true
        previewColorCard.isHidden = true
        previewFileCard.isHidden = true
    }

    private func updateTextContent() {
        guard let item = currentItem else { return }
        let isSensitive = SensitiveMasker.isSensitive(item.text)
        let shouldMask = isSensitive && !isMaskingDisabled
        let displayText: String
        if shouldMask {
            displayText = SensitiveMasker.mask(item.text)
        } else if isJSONFormatted, let prettyJSONCache {
            displayText = prettyJSONCache
        } else {
            displayText = item.text
        }

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4.5

        let baseColor: NSColor
        if case .link = currentKind {
            baseColor = .linkColor
        } else {
            baseColor = .textColor
        }

        let attributed = NSMutableAttributedString(
            string: displayText,
            attributes: [
                .font: currentTextFont,
                .foregroundColor: baseColor,
                .paragraphStyle: paragraph
            ]
        )

        if case .code = currentKind, !shouldMask {
            CodeHighlighter.apply(to: attributed)
        }

        var firstMatchRange: NSRange?
        if !shouldMask && !currentHighlightQuery.isEmpty {
            let ranges = TextHighlighter.highlightRanges(in: displayText, query: currentHighlightQuery)
            firstMatchRange = ranges.first
            let boldFont = NSFontManager.shared.convert(currentTextFont, toHaveTrait: .boldFontMask)
            for range in ranges {
                attributed.addAttributes([
                    .backgroundColor: TextHighlighter.highlightFill,
                    .foregroundColor: NSColor.labelColor,
                    .font: boldFont
                ], range: range)
            }
        }

        previewTextView.textStorage?.setAttributedString(attributed)
        if let firstMatchRange {
            previewTextView.scrollRangeToVisible(firstMatchRange)
        } else {
            previewTextView.scroll(.zero)
        }
    }

    private func relativeDate(_ date: Date) -> String {
        guard Date().timeIntervalSince(date) >= 60 else { return "刚刚" }
        return date.formatted(.relative(presentation: .named))
    }
}
