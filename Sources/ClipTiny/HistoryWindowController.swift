import AppKit
import ApplicationServices
import UniformTypeIdentifiers

enum WindowPositionMode: String, CaseIterable {
    case centerAndRemember = "remember"
    case followMouse = "mouse"
    case followFocusedElement = "cursor"
}

final class ShortcutPanel: NSPanel {
    weak var controller: HistoryWindowController?

    override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        let optionOnly = event.modifierFlags
            .intersection([.command, .option, .control]) == .option
        controller?.updateOptionModifierState(isPressed: optionOnly)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let shortcutModifiers = event.modifierFlags.intersection([
            .command, .option, .control, .shift
        ])

        if shortcutModifiers == .command, let key = event.charactersIgnoringModifiers?.lowercased() {
            switch key {
            case "f":
                controller?.focusSearch()
                return true
            case "w":
                controller?.hide()
                return true
            case "c":
                if controller?.isSearchFieldFocusedWithSelection == true {
                    return false
                }
                controller?.copySelectedItem()
                return true
            case "1", "2", "3", "4":
                if let num = Int(key) {
                    controller?.selectKindFilter(num - 1)
                    return true
                }
            case "o":
                controller?.openSelectedItemLink()
                return true
            case "r":
                controller?.revealSelectedItemInFinder()
                return true
            case "p":
                controller?.togglePinSelectedItem()
                return true
            case "s":
                if controller?.saveSelectedImage() == true {
                    return true
                }
            case "z":
                if controller?.canUndoDeletion == true {
                    controller?.undoLastDeletion()
                    return true
                }
            default:
                break
            }

            if event.keyCode == 51 { // Command + Backspace
                if controller?.isSearchFieldFocusedWithText == true || controller?.isSearchFieldComposingText == true {
                    return false
                }
                controller?.deleteSelectedItem()
                return true
            }
        } else if shortcutModifiers == .option {
            if event.keyCode == 36 || event.keyCode == 76 { // Option + Enter
                controller?.pasteSelectedItem(plainText: true)
                return true
            }
        }

        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        controller?.hide()
    }
}

final class KeyboardTableView: NSTableView {
    var activateSelection: (() -> Void)?
    var pastePlainText: (() -> Void)?
    var deleteSelection: (() -> Void)?
    var buildContextMenu: ((Int) -> NSMenu?)?

    private var mouseTrackingArea: NSTrackingArea?
    private var lastMouseWindowLocation: NSPoint?

    func noteKeyboardNavigation() {
        lastMouseWindowLocation = window?.mouseLocationOutsideOfEventStream
    }

    func resetPointerTracking() {
        lastMouseWindowLocation = nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let mouseTrackingArea {
            removeTrackingArea(mouseTrackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .activeInActiveApp, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        mouseTrackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        guard window?.isVisible == true else { return }
        let loc = event.locationInWindow
        if let prev = lastMouseWindowLocation {
            let dist = hypot(loc.x - prev.x, loc.y - prev.y)
            guard dist >= 1.5 else { return }
        }
        lastMouseWindowLocation = loc

        let point = convert(loc, from: nil)
        let row = row(at: point)
        if row >= 0 && row < numberOfRows && row != selectedRow {
            selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        let row = self.row(at: point)
        guard row >= 0 && row < numberOfRows else { return nil }
        if row != selectedRow {
            selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        return buildContextMenu?(row)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 76 { // Return / Enter
            if event.modifierFlags.contains(.option) {
                pastePlainText?()
            } else {
                activateSelection?()
            }
        } else if event.keyCode == 53 { // Esc
            (window as? ShortcutPanel)?.controller?.hide()
        } else if event.keyCode == 48 { // Tab / Shift+Tab
            (window as? ShortcutPanel)?.controller?.focusSearch()
        } else if event.keyCode == 117 { // Forward Delete
            deleteSelection?()
        } else {
            noteKeyboardNavigation()
            super.keyDown(with: event)
        }
    }
}

private enum KeycapStyle {
    static let fill = NSColor.dynamic(
        light: NSColor.white.withAlphaComponent(0.76),
        dark: NSColor.white.withAlphaComponent(0.09)
    )
    static let hoverFill = NSColor.dynamic(
        light: NSColor.white.withAlphaComponent(0.95),
        dark: NSColor.white.withAlphaComponent(0.16)
    )
    static let pressedFill = NSColor.dynamic(
        light: NSColor.black.withAlphaComponent(0.06),
        dark: NSColor.white.withAlphaComponent(0.22)
    )
    static let stroke = NSColor.dynamic(
        light: NSColor.black.withAlphaComponent(0.12),
        dark: NSColor.white.withAlphaComponent(0.16)
    )
}

final class KeycapBadgeView: NSView {
    let key: String
    let tintColor: NSColor?

    private let font = NSFont.monospacedSystemFont(ofSize: 10, weight: .semibold)

    init(key: String, tint: NSColor? = nil) {
        self.key = key
        self.tintColor = tint
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        let size = (key as NSString).size(withAttributes: [.font: font])
        let width = max(20.0, ceil(size.width) + 10.0)
        return NSSize(width: width, height: 18.0)
    }

    override func draw(_ dirtyRect: NSRect) {
        let bgPath = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.25, dy: 0.25),
            xRadius: 5,
            yRadius: 5
        )
        KeycapStyle.fill.setFill()
        bgPath.fill()

        KeycapStyle.stroke.setStroke()
        bgPath.lineWidth = 0.5
        bgPath.stroke()

        let color = tintColor ?? NSColor.labelColor.dynamicAlpha(0.82)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color
        ]
        let textSize = (key as NSString).size(withAttributes: attrs)
        let x = round((bounds.width - textSize.width) / 2.0)
        let y = round((bounds.height - textSize.height) / 2.0)
        (key as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: attrs)
    }
}

final class KeycapCloseButton: NSButton {
    private var trackingArea: NSTrackingArea?
    private var isHovered = false {
        didSet {
            if oldValue != isHovered { needsDisplay = true }
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        title = "esc"
        image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "关闭")
        isBordered = false
        bezelStyle = .inline
        focusRingType = .none
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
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

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func draw(_ dirtyRect: NSRect) {
        let bgPath = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
            xRadius: 6,
            yRadius: 6
        )
        let bg = isHighlighted
            ? KeycapStyle.pressedFill
            : (isHovered ? KeycapStyle.hoverFill : KeycapStyle.fill)
        bg.setFill()
        bgPath.fill()

        KeycapStyle.stroke.setStroke()
        bgPath.lineWidth = 0.5
        bgPath.stroke()

        let fg = isHovered ? NSColor.labelColor : NSColor.secondaryLabelColor
        let font = NSFont.monospacedSystemFont(ofSize: 10.5, weight: .semibold)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: fg
        ]
        let text = title as NSString
        let textSize = text.size(withAttributes: attrs)

        let iconSide: CGFloat = 8.5
        let spacing: CGFloat = 4
        let totalW = iconSide + spacing + textSize.width
        let startX = round((bounds.width - totalW) * 0.5)

        if let sym = image?.withSymbolConfiguration(.init(pointSize: 8.5, weight: .bold)) {
            let iconRect = NSRect(
                x: startX,
                y: round((bounds.height - iconSide) * 0.5),
                width: iconSide,
                height: iconSide
            )
            var tinted = sym
            if let copy = sym.copy() as? NSImage {
                copy.lockFocus()
                fg.set()
                NSRect(origin: .zero, size: copy.size).fill(using: .sourceAtop)
                copy.unlockFocus()
                copy.isTemplate = false
                tinted = copy
            }
            tinted.draw(in: iconRect)
        }

        let textPoint = NSPoint(
            x: startX + iconSide + spacing,
            y: round((bounds.height - textSize.height) * 0.5)
        )
        text.draw(at: textPoint, withAttributes: attrs)
    }
}

final class PrimaryActionButton: NSButton {
    var usesAlternateAccent = false {
        didSet {
            if oldValue != usesAlternateAccent { needsDisplay = true }
        }
    }

    private var trackingArea: NSTrackingArea?
    private var isHovered = false {
        didSet {
            if oldValue != isHovered { needsDisplay = true }
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        focusRingType = .none
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        let font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        let textW = (title as NSString).size(withAttributes: [.font: font]).width
        return NSSize(width: max(78, ceil(textW) + 34), height: 24)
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

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7)
        let baseAccent: NSColor = usesAlternateAccent ? .systemOrange : .controlAccentColor

        if !isEnabled {
            NSColor.labelColor.dynamicAlpha(0.08).setFill()
            path.fill()
        } else {
            let alpha: CGFloat = isHighlighted ? 0.80 : (isHovered ? 1.0 : 0.92)
            baseAccent.dynamicAlpha(alpha).setFill()
            path.fill()

            let highlight = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.25, dy: 0.25), xRadius: 7, yRadius: 7)
            NSColor.white.withAlphaComponent(0.18).setStroke()
            highlight.lineWidth = 0.5
            highlight.stroke()
        }

        let fg: NSColor = isEnabled ? .white : .tertiaryLabelColor
        let font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: fg
        ]
        let text = title as NSString
        let textSize = text.size(withAttributes: attrs)
        let iconSize: CGFloat = 10
        let gap: CGFloat = 5
        let totalW = textSize.width + gap + iconSize
        let startX = round((bounds.width - totalW) * 0.5)

        text.draw(
            at: NSPoint(x: startX, y: round((bounds.height - textSize.height) * 0.5)),
            withAttributes: attrs
        )

        if let sym = image?.withSymbolConfiguration(.init(pointSize: 9.5, weight: .bold)) {
            let iconRect = NSRect(
                x: startX + textSize.width + gap,
                y: round((bounds.height - iconSize) * 0.5),
                width: iconSize,
                height: iconSize
            )
            if let copy = sym.copy() as? NSImage {
                copy.lockFocus()
                fg.set()
                NSRect(origin: .zero, size: copy.size).fill(using: .sourceAtop)
                copy.unlockFocus()
                copy.isTemplate = false
                copy.draw(in: iconRect)
            }
        }
    }
}

final class FloatingToastView: NSView {
    private let glass = NSGlassEffectView()
    private let iconView = NSImageView()
    private let messageLabel = NSTextField(labelWithString: "")
    private let actionButton = NSButton(title: "", target: nil, action: nil)
    private var actionHandler: (() -> Void)?
    private var dismissTimer: Timer?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        alphaValue = 0
        isHidden = true

        glass.style = .regular
        glass.cornerRadius = 15
        glass.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glass)

        let surface = NSView()
        glass.contentView = surface

        iconView.symbolConfiguration = .init(pointSize: 11.5, weight: .semibold)
        messageLabel.font = .systemFont(ofSize: 11.5, weight: .medium)
        messageLabel.textColor = .labelColor

        actionButton.bezelStyle = .accessoryBarAction
        actionButton.controlSize = .small
        actionButton.font = .systemFont(ofSize: 11, weight: .semibold)
        actionButton.contentTintColor = .controlAccentColor
        actionButton.target = self
        actionButton.action = #selector(actionTapped)
        actionButton.isHidden = true

        let stack = NSStackView(views: [iconView, messageLabel, actionButton])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 7
        stack.detachesHiddenViews = true
        stack.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(stack)

        NSLayoutConstraint.activate([
            glass.topAnchor.constraint(equalTo: topAnchor),
            glass.bottomAnchor.constraint(equalTo: bottomAnchor),
            glass.leadingAnchor.constraint(equalTo: leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: trailingAnchor),

            stack.topAnchor.constraint(equalTo: surface.topAnchor, constant: 6),
            stack.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -6),
            stack.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -12)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(
        symbol: String,
        tint: NSColor = .controlAccentColor,
        message: String,
        actionTitle: String? = nil,
        duration: TimeInterval = 1.6,
        action: (() -> Void)? = nil
    ) {
        dismissTimer?.invalidate()
        iconView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        iconView.contentTintColor = tint
        messageLabel.stringValue = message
        actionHandler = action
        if let actionTitle {
            actionButton.title = actionTitle
            actionButton.isHidden = false
        } else {
            actionButton.isHidden = true
        }

        isHidden = false
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            self.animator().alphaValue = 1
        }

        dismissTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
            self?.dismiss()
        }
    }

    func dismiss(immediate: Bool = false) {
        dismissTimer?.invalidate()
        dismissTimer = nil
        actionHandler = nil
        if immediate {
            alphaValue = 0
            isHidden = true
            return
        }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.18
            self.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, self.alphaValue == 0 else { return }
            self.isHidden = true
        })
    }

    @objc private func actionTapped() {
        let handler = actionHandler
        dismiss(immediate: true)
        handler?()
    }
}

final class HistoryWindowController: NSWindowController,
    NSTableViewDataSource,
    NSTableViewDelegate,
    NSWindowDelegate,
    NSSearchFieldDelegate {

    private static let windowFrameKey = "HistoryWindowFrame"
    private static let windowPositionModeKey = "WindowPositionMode"
    private static let minimumSize = NSSize(width: 760, height: 440)

    private let defaults: UserDefaults
    private let store: HistoryStore
    private let searchField = NSSearchField()
    private let searchIcon = NSImageView()
    private let closeButton = KeycapCloseButton(frame: .zero)
    private let tableView = KeyboardTableView()
    private let countLabel = NSTextField(labelWithString: "")
    private let kindFilter = NSSegmentedControl(
        labels: ["全部", "文本", "图片", "文件"],
        trackingMode: .selectOne,
        target: nil,
        action: nil
    )
    private let listEmptyState = NSStackView()
    private let listEmptyIcon = NSImageView()
    private let listEmptyTitle = NSTextField(labelWithString: "还没有复制记录")
    private let listEmptyDetail = NSTextField(labelWithString: "复制文本、图片或文件后，会显示在这里")
    private let clearSearchButton = NSButton(title: "清除搜索条件", target: nil, action: nil)

    private let previewView = HistoryPreviewCardView()
    private let pasteButton = PrimaryActionButton(frame: .zero)
    private let toastView = FloatingToastView()

    private var filteredItems: [HistoryItem] = []
    private var previousApp: NSRunningApplication?
    private var isDeletingSelectedItem = false
    private var isOptionModifierPressed = false
    private var lastDeletedRecord: HistoryStore.DeletedRecord?

    var canUndoDeletion: Bool {
        lastDeletedRecord != nil && !isSearchFieldFocusedWithText
    }

    private var searchEditor: NSTextView? {
        searchField.currentEditor() as? NSTextView
    }

    var isSearchFieldFocused: Bool {
        searchEditor != nil || window?.firstResponder === searchField
    }

    var isSearchFieldFocusedWithText: Bool {
        isSearchFieldFocused && !searchField.stringValue.isEmpty
    }

    var isSearchFieldFocusedWithSelection: Bool {
        (searchEditor?.selectedRange().length ?? 0) > 0
    }

    var isSearchFieldComposingText: Bool {
        searchEditor?.hasMarkedText() ?? false
    }

    func clearSearchField() {
        searchField.stringValue = ""
        if let editor = searchField.currentEditor() as? NSTextView {
            editor.string = ""
        }
        refresh()
    }

    /// 写回剪贴板后回调，用于让 `ClipboardMonitor` 跳过这次自己造成的变化。
    var onPasteboardWrite: ((Int) -> Void)?

    init(store: HistoryStore, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.store = store

        let panel = ShortcutPanel(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: Self.minimumSize.width + 100,
                height: Self.minimumSize.height + 80
            ),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.title = "ClipTiny · 剪贴板历史"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        [.closeButton, .miniaturizeButton, .zoomButton].forEach {
            panel.standardWindowButton($0)?.isHidden = true
        }
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.minSize = Self.minimumSize

        super.init(window: panel)
        panel.delegate = self
        configureUI()
        restoreWindowFrame()
        refresh()

        panel.controller = self

        previewView.onTogglePin = { [weak self] in self?.togglePinSelectedItem() }
        previewView.onOpenLink = { [weak self] in self?.openSelectedItemLink() }
        previewView.onRevealInFinder = { [weak self] in self?.revealSelectedItemInFinder() }
        previewView.onSaveImage = { [weak self] in _ = self?.saveSelectedImage() }
        previewView.onCopyColorValue = { [weak self] value in
            self?.copyArbitraryString(value)
            self?.toastView.show(symbol: "checkmark.circle.fill", tint: .systemGreen, message: "已复制 \(value)")
        }
        store.onChange = { [weak self] in
            guard let self, !self.isDeletingSelectedItem else { return }
            self.refresh()
        }
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func toggle() {
        if window?.isVisible == true {
            hide()
        } else {
            show()
        }
    }

    func show() {
        previousApp = NSWorkspace.shared.frontmostApplication
        isOptionModifierPressed = false
        tableView.resetPointerTracking()
        positionWindow()
        refresh()

        NSApplication.shared.activate()
        window?.makeKeyAndOrderFront(nil)
        if !filteredItems.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            tableView.scrollRowToVisible(0)
        }
        tableView.noteKeyboardNavigation()
        focusSearch()
    }

    func hide() {
        isOptionModifierPressed = false
        lastDeletedRecord = nil
        toastView.dismiss(immediate: true)
        updatePasteButtonAppearance()
        saveWindowFrame()
        store.flushSync()
        window?.orderOut(nil)
        clearSearchField()
        previousApp?.activate()
    }

    func windowWillClose(_ notification: Notification) {
        saveWindowFrame()
        store.flushSync()
    }

    fileprivate func updateOptionModifierState(isPressed: Bool) {
        guard isOptionModifierPressed != isPressed else { return }
        isOptionModifierPressed = isPressed
        updatePasteButtonAppearance()
    }

    private func updatePasteButtonAppearance() {
        let row = tableView.selectedRow
        let canPlainPaste = isOptionModifierPressed
            && filteredItems.indices.contains(row)
            && !filteredItems[row].isImage
            && !filteredItems[row].isFile
        pasteButton.title = canPlainPaste ? "纯文本" : "粘贴"
        pasteButton.usesAlternateAccent = canPlainPaste
        pasteButton.toolTip = canPlainPaste
            ? "纯文本清理空白粘贴 (⌥回车)"
            : "粘贴到刚才的应用（回车，按住 ⌥ 纯文本粘贴）"
        pasteButton.needsDisplay = true
    }

    private func positionWindow() {
        guard let panel = window else { return }
        let modeString = defaults.string(forKey: Self.windowPositionModeKey)
            ?? WindowPositionMode.centerAndRemember.rawValue
        let mode = WindowPositionMode(rawValue: modeString) ?? .centerAndRemember

        switch mode {
        case .centerAndRemember:
            break
        case .followMouse:
            positionNearMouse(panel: panel)
        case .followFocusedElement:
            if !positionNearFocusedElement(panel: panel) {
                positionNearMouse(panel: panel)
            }
        }
    }

    private func positionNearMouse(panel: NSWindow) {
        let mouseLoc = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSPointInRect(mouseLoc, $0.frame) }
            ?? NSScreen.main ?? panel.screen
        guard let screen else { return }
        let vis = screen.visibleFrame
        let size = panel.frame.size
        var x = mouseLoc.x - size.width * 0.3
        var y = mouseLoc.y - size.height * 0.1
        x = max(vis.minX + 10, min(x, vis.maxX - size.width - 10))
        y = max(vis.minY + 10, min(y, vis.maxY - size.height - 10))
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func positionNearFocusedElement(panel: NSWindow) -> Bool {
        var focused: CFTypeRef?
        guard
            AXUIElementCopyAttributeValue(
                AXUIElementCreateSystemWide(),
                kAXFocusedUIElementAttribute as CFString,
                &focused
            ) == .success,
            let value = focused,
            CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return false }

        let element = value as! AXUIElement
        var posVal: CFTypeRef?
        var sizeVal: CFTypeRef?

        guard
            AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posVal) == .success,
            AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeVal) == .success,
            let posAX = posVal, let sizeAX = sizeVal
        else { return false }

        var screenPoint = CGPoint.zero
        var elemSize = CGSize.zero
        guard
            AXValueGetValue(posAX as! AXValue, .cgPoint, &screenPoint),
            AXValueGetValue(sizeAX as! AXValue, .cgSize, &elemSize)
        else { return false }

        guard let primary = NSScreen.screens.first else { return false }
        let primaryHeight = primary.frame.height
        let cocoaY = primaryHeight - (screenPoint.y + elemSize.height)

        let targetScreen = NSScreen.screens.first {
            NSPointInRect(NSPoint(x: screenPoint.x, y: cocoaY), $0.frame)
        } ?? primary

        let vis = targetScreen.visibleFrame
        let size = panel.frame.size
        var x = screenPoint.x
        var y = cocoaY - size.height - 10
        if y < vis.minY {
            y = (primaryHeight - screenPoint.y) + 10
        }

        x = max(vis.minX + 10, min(x, vis.maxX - size.width - 10))
        y = max(vis.minY + 10, min(y, vis.maxY - size.height - 10))
        panel.setFrameOrigin(NSPoint(x: x, y: y))
        return true
    }

    private func restoreWindowFrame() {
        guard let panel = window else { return }
        guard let saved = defaults.string(forKey: Self.windowFrameKey) else {
            panel.center()
            return
        }

        let savedFrame = NSRectFromString(saved)
        let screen = NSScreen.screens.first { $0.visibleFrame.intersects(savedFrame) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let screen else { panel.center(); return }

        let vis = screen.visibleFrame
        let width = min(max(savedFrame.width, Self.minimumSize.width), vis.width - 40, 1200)
        let height = min(max(savedFrame.height, Self.minimumSize.height), vis.height - 40, 800)
        let x = max(vis.minX + 10, min(savedFrame.origin.x, vis.maxX - width - 10))
        let y = max(vis.minY + 10, min(savedFrame.origin.y, vis.maxY - height - 10))

        panel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: false)
    }

    private func saveWindowFrame() {
        guard let frame = window?.frame else { return }
        defaults.set(NSStringFromRect(frame), forKey: Self.windowFrameKey)
    }

    private func configureUI() {
        guard let contentView = window?.contentView else { return }

        let glass = NSGlassEffectView()
        glass.style = .regular
        glass.cornerRadius = 22
        let surface = NSView()
        glass.contentView = surface
        glass.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(glass)
        NSLayoutConstraint.activate([
            glass.topAnchor.constraint(equalTo: contentView.topAnchor),
            glass.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            glass.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
        ])

        searchField.placeholderString = "搜索文本、拼音、链接或文件…"
        searchField.font = .systemFont(ofSize: 16.5, weight: .regular)
        searchField.isBordered = false
        searchField.drawsBackground = false
        searchField.focusRingType = .none
        (searchField.cell as? NSSearchFieldCell)?.searchButtonCell = nil
        searchField.sendsSearchStringImmediately = true
        searchField.delegate = self
        searchField.setAccessibilityLabel("搜索剪贴板历史")

        searchIcon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        searchIcon.symbolConfiguration = .init(pointSize: 16.5, weight: .medium)
        searchIcon.contentTintColor = .secondaryLabelColor

        closeButton.target = self
        closeButton.action = #selector(closeHistory)
        closeButton.toolTip = "关闭历史窗口 (Esc)"
        closeButton.setAccessibilityLabel("关闭历史窗口")

        kindFilter.selectedSegment = 0
        kindFilter.segmentStyle = .capsule
        kindFilter.segmentDistribution = .fillEqually
        kindFilter.controlSize = .small
        kindFilter.font = .systemFont(ofSize: 11.5, weight: .medium)
        kindFilter.target = self
        kindFilter.action = #selector(changeKindFilter)
        kindFilter.setAccessibilityLabel("记录类型")

        countLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        countLabel.textColor = .tertiaryLabelColor
        countLabel.alignment = .right

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("content"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.style = .plain
        tableView.rowHeight = 58
        tableView.intercellSpacing = .zero
        tableView.backgroundColor = .clear
        tableView.selectionHighlightStyle = .regular
        tableView.focusRingType = .none
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(tableViewClicked)
        tableView.doubleAction = #selector(activateSelectedItem)
        tableView.setDraggingSourceOperationMask(.copy, forLocal: false)
        tableView.activateSelection = { [weak self] in self?.pasteSelectedItem(plainText: false) }
        tableView.pastePlainText = { [weak self] in self?.pasteSelectedItem(plainText: true) }
        tableView.deleteSelection = { [weak self] in self?.deleteSelectedItem() }
        tableView.buildContextMenu = { [weak self] row in self?.makeContextMenu(forRow: row) }
        tableView.setAccessibilityLabel("剪贴板历史记录")

        let scrollView = NSScrollView()
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsets(top: 2, left: 0, bottom: 6, right: 0)
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(clipViewDidScroll(_:)),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )

        configureEmptyState(
            listEmptyState, iconView: listEmptyIcon, symbol: "tray", title: listEmptyTitle, detail: listEmptyDetail
        )
        clearSearchButton.bezelStyle = .accessoryBarAction
        clearSearchButton.controlSize = .small
        clearSearchButton.font = .systemFont(ofSize: 11.5, weight: .medium)
        clearSearchButton.target = self
        clearSearchButton.action = #selector(clearSearchButtonTapped)
        clearSearchButton.isHidden = true
        listEmptyState.addArrangedSubview(clearSearchButton)

        pasteButton.title = "粘贴"
        pasteButton.image = NSImage(systemSymbolName: "return", accessibilityDescription: nil)
        pasteButton.target = self
        pasteButton.action = #selector(activateSelectedItem)
        pasteButton.toolTip = "粘贴到刚才的应用（回车，按住 ⌥ 纯文本粘贴）"

        let footer = NSStackView(views: [
            shortcutHint("↑↓", "选择"),
            shortcutHint("⌘F", "搜索"),
            shortcutHint("⌘C", "复制"),
            shortcutHint("⌘P", "置顶", tint: .systemOrange),
            shortcutHint("⌘⌫", "删除")
        ])
        footer.orientation = .horizontal
        footer.spacing = 14
        footer.alignment = .centerY

        let brand = NSTextField(labelWithString: "ClipTiny")
        brand.font = .systemFont(ofSize: 11.5, weight: .semibold)
        brand.textColor = .tertiaryLabelColor

        let headerGuide = NSLayoutGuide()
        let listRegion = NSLayoutGuide()
        surface.addLayoutGuide(headerGuide)
        surface.addLayoutGuide(listRegion)

        let topDivider = makeDivider()
        let columnDivider = makeDivider()
        let bottomDivider = makeDivider()

        [searchIcon, searchField, closeButton, kindFilter, countLabel, scrollView, listEmptyState,
         previewView, pasteButton, footer, brand,
         topDivider, columnDivider, bottomDivider, toastView].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            surface.addSubview($0)
        }

        NSLayoutConstraint.activate([
            headerGuide.topAnchor.constraint(equalTo: surface.topAnchor),
            headerGuide.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            headerGuide.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
            headerGuide.heightAnchor.constraint(equalToConstant: 58),

            searchIcon.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 24),
            searchIcon.centerYAnchor.constraint(equalTo: headerGuide.centerYAnchor),
            searchIcon.widthAnchor.constraint(equalToConstant: 18),
            searchIcon.heightAnchor.constraint(equalToConstant: 18),

            searchField.leadingAnchor.constraint(equalTo: searchIcon.trailingAnchor, constant: 10),
            searchField.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -14),
            searchField.centerYAnchor.constraint(equalTo: headerGuide.centerYAnchor),

            closeButton.centerYAnchor.constraint(equalTo: headerGuide.centerYAnchor),
            closeButton.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -20),
            closeButton.widthAnchor.constraint(equalToConstant: 50),
            closeButton.heightAnchor.constraint(equalToConstant: 23),

            topDivider.topAnchor.constraint(equalTo: headerGuide.bottomAnchor),
            topDivider.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            topDivider.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
            topDivider.heightAnchor.constraint(equalToConstant: 1),

            listRegion.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            listRegion.topAnchor.constraint(equalTo: topDivider.bottomAnchor),
            listRegion.widthAnchor.constraint(equalTo: surface.widthAnchor, multiplier: 0.48),
            listRegion.heightAnchor.constraint(equalToConstant: 0),

            columnDivider.leadingAnchor.constraint(equalTo: listRegion.trailingAnchor),
            columnDivider.widthAnchor.constraint(equalToConstant: 1),
            columnDivider.topAnchor.constraint(equalTo: topDivider.bottomAnchor),
            columnDivider.bottomAnchor.constraint(equalTo: bottomDivider.topAnchor),

            kindFilter.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 18),
            kindFilter.topAnchor.constraint(equalTo: topDivider.bottomAnchor, constant: 12),
            kindFilter.widthAnchor.constraint(equalToConstant: 224),
            kindFilter.heightAnchor.constraint(equalToConstant: 24),

            countLabel.centerYAnchor.constraint(equalTo: kindFilter.centerYAnchor),
            countLabel.trailingAnchor.constraint(equalTo: columnDivider.leadingAnchor, constant: -16),

            scrollView.topAnchor.constraint(equalTo: kindFilter.bottomAnchor, constant: 10),
            scrollView.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 6),
            scrollView.trailingAnchor.constraint(equalTo: columnDivider.leadingAnchor, constant: -6),
            scrollView.bottomAnchor.constraint(equalTo: bottomDivider.topAnchor, constant: -8),

            listEmptyState.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
            listEmptyState.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),
            listEmptyState.widthAnchor.constraint(lessThanOrEqualTo: scrollView.widthAnchor, constant: -24),

            previewView.topAnchor.constraint(equalTo: kindFilter.topAnchor),
            previewView.leadingAnchor.constraint(equalTo: columnDivider.trailingAnchor, constant: 14),
            previewView.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -16),
            previewView.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor),

            bottomDivider.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -42),
            bottomDivider.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            bottomDivider.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
            bottomDivider.heightAnchor.constraint(equalToConstant: 1),

            brand.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 24),
            brand.centerYAnchor.constraint(equalTo: surface.bottomAnchor, constant: -21),
            footer.leadingAnchor.constraint(equalTo: brand.trailingAnchor, constant: 16),
            footer.centerYAnchor.constraint(equalTo: brand.centerYAnchor),

            pasteButton.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -18),
            pasteButton.centerYAnchor.constraint(equalTo: brand.centerYAnchor),
            pasteButton.heightAnchor.constraint(equalToConstant: 24),

            toastView.centerXAnchor.constraint(equalTo: surface.centerXAnchor),
            toastView.bottomAnchor.constraint(equalTo: bottomDivider.topAnchor, constant: -12)
        ])
    }

    private func makeDivider() -> NSBox {
        let box = NSBox()
        box.boxType = .custom
        box.borderWidth = 0
        box.fillColor = NSColor.dynamic(
            light: NSColor.black.withAlphaComponent(0.075),
            dark: NSColor.white.withAlphaComponent(0.095)
        )
        return box
    }

    private func makeContextMenu(forRow row: Int) -> NSMenu? {
        guard filteredItems.indices.contains(row) else { return nil }
        let item = filteredItems[row]
        let kind = detectContentKind(item: item)

        let menu = NSMenu()

        let pasteItem = NSMenuItem(
            title: "粘贴",
            action: #selector(contextPasteRegular),
            keyEquivalent: "\r"
        )
        pasteItem.keyEquivalentModifierMask = []
        pasteItem.image = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: nil)
        pasteItem.target = self
        menu.addItem(pasteItem)

        if !item.isImage && !item.isFile {
            let plainItem = NSMenuItem(
                title: "纯文本粘贴",
                action: #selector(contextPastePlainText),
                keyEquivalent: "\r"
            )
            plainItem.keyEquivalentModifierMask = [.option]
            plainItem.image = NSImage(systemSymbolName: "text.badge.checkmark", accessibilityDescription: nil)
            plainItem.target = self
            menu.addItem(plainItem)
        }

        let copyItem = NSMenuItem(
            title: "仅复制",
            action: #selector(contextCopyOnly),
            keyEquivalent: "c"
        )
        copyItem.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil)
        copyItem.target = self
        menu.addItem(copyItem)

        if case .link = kind {
            let openItem = NSMenuItem(
                title: "在浏览器中打开",
                action: #selector(openSelectedItemLink),
                keyEquivalent: "o"
            )
            openItem.image = NSImage(systemSymbolName: "safari", accessibilityDescription: nil)
            openItem.target = self
            menu.addItem(openItem)
        } else if case .file = kind {
            let revealItem = NSMenuItem(
                title: "在访达中显示",
                action: #selector(revealSelectedItemInFinder),
                keyEquivalent: "r"
            )
            revealItem.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
            revealItem.target = self
            menu.addItem(revealItem)
        } else if case .image = kind {
            let saveItem = NSMenuItem(
                title: "图片另存为…",
                action: #selector(contextSaveImage),
                keyEquivalent: "s"
            )
            saveItem.image = NSImage(systemSymbolName: "square.and.arrow.down", accessibilityDescription: nil)
            saveItem.target = self
            menu.addItem(saveItem)
        }

        menu.addItem(.separator())

        let pinItem = NSMenuItem(
            title: item.isPinned ? "取消置顶" : "置顶记录",
            action: #selector(contextTogglePin),
            keyEquivalent: "p"
        )
        pinItem.image = NSImage(systemSymbolName: item.isPinned ? "pin.slash" : "pin", accessibilityDescription: nil)
        pinItem.target = self
        menu.addItem(pinItem)

        menu.addItem(.separator())

        let deleteItem = NSMenuItem(
            title: "删除记录",
            action: #selector(contextDeleteItem),
            keyEquivalent: "\u{08}"
        )
        deleteItem.image = NSImage(systemSymbolName: "trash", accessibilityDescription: nil)
        deleteItem.target = self
        menu.addItem(deleteItem)

        return menu
    }

    @objc private func contextPasteRegular() { pasteSelectedItem(plainText: false) }
    @objc private func contextPastePlainText() { pasteSelectedItem(plainText: true) }
    @objc private func contextCopyOnly() { copySelectedItem() }
    @objc private func contextTogglePin() { togglePinSelectedItem() }
    @objc private func contextDeleteItem() { deleteSelectedItem() }
    @objc private func contextSaveImage() { _ = saveSelectedImage() }

    @objc private func clearSearchButtonTapped() {
        clearSearchField()
        focusSearch()
    }

    @objc private func closeHistory() {
        hide()
    }

    @objc private func tableViewClicked() {
        focusSearch()
    }

    private func shortcutHint(_ key: String, _ title: String, tint: NSColor? = nil) -> NSView {
        let keyBadge = KeycapBadgeView(key: key, tint: tint)
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: 11, weight: .medium)
        titleLabel.textColor = .secondaryLabelColor

        let stack = NSStackView(views: [keyBadge, titleLabel])
        stack.orientation = .horizontal
        stack.spacing = 5
        stack.alignment = .centerY
        return stack
    }

    private func configureEmptyState(
        _ stack: NSStackView,
        iconView: NSImageView,
        symbol: String,
        title: NSTextField,
        detail: NSTextField
    ) {
        iconView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        iconView.symbolConfiguration = .init(pointSize: 30, weight: .light)
        iconView.contentTintColor = .tertiaryLabelColor
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.heightAnchor.constraint(equalToConstant: 40).isActive = true

        title.font = .systemFont(ofSize: 14, weight: .medium)
        title.textColor = .secondaryLabelColor

        detail.font = .systemFont(ofSize: 12)
        detail.textColor = .tertiaryLabelColor
        detail.alignment = .center
        detail.maximumNumberOfLines = 2
        detail.lineBreakMode = .byWordWrapping

        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 8
        [iconView, title, detail].forEach { stack.addArrangedSubview($0) }
    }

    private var currentTrimmedQuery: String {
        searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func refresh() {
        let selectedID = filteredItems.indices.contains(tableView.selectedRow)
            ? filteredItems[tableView.selectedRow].id
            : nil

        let query = currentTrimmedQuery
        searchIcon.contentTintColor = query.isEmpty ? .secondaryLabelColor : .controlAccentColor

        filteredItems = store.items.filter { item in
            let matchesKind: Bool
            switch kindFilter.selectedSegment {
            case 1: matchesKind = item.kind == .text
            case 2: matchesKind = item.isImage
            case 3: matchesKind = item.isFile
            default: matchesKind = true
            }
            guard matchesKind else { return false }
            guard !query.isEmpty else { return true }
            return PinyinHelper.queryMatches(query, text: item.searchableText)
        }
        countLabel.stringValue = "\(filteredItems.count) 条"
        listEmptyState.isHidden = !filteredItems.isEmpty

        updateEmptyStateContent(query: query)
        tableView.reloadData()

        if let selectedID,
           let index = filteredItems.firstIndex(where: { $0.id == selectedID }) {
            tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        } else if !filteredItems.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        } else {
            tableView.deselectAll(nil)
        }
        updatePreview()
    }

    private func updateEmptyStateContent(query: String) {
        if !query.isEmpty {
            listEmptyIcon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
            listEmptyTitle.stringValue = "没有找到相关记录"
            listEmptyDetail.stringValue = "换个关键词，或按 ⌘1 查看全部类型"
            clearSearchButton.isHidden = false
        } else {
            listEmptyIcon.image = NSImage(systemSymbolName: "tray", accessibilityDescription: nil)
            listEmptyTitle.stringValue = kindFilter.selectedSegment == 0
                ? "还没有复制记录" : "暂无\(kindFilter.label(forSegment: kindFilter.selectedSegment) ?? "")记录"
            listEmptyDetail.stringValue = "复制文本、图片或文件后，会显示在这里"
            clearSearchButton.isHidden = true
        }
    }

    fileprivate func focusSearch() {
        window?.makeFirstResponder(searchField)
    }

    private func stepRow(by offset: Int) {
        guard !filteredItems.isEmpty else { return }
        tableView.noteKeyboardNavigation()
        let row = min(max(tableView.selectedRow + offset, 0), filteredItems.count - 1)
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        tableView.scrollRowToVisible(row)
    }

    func controlTextDidChange(_ obj: Notification) {
        refresh()
    }

    func control(
        _ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector
    ) -> Bool {
        guard control === searchField, !textView.hasMarkedText() else { return false }
        switch NSStringFromSelector(commandSelector) {
        case "moveDown:":
            stepRow(by: 1); return true
        case "moveUp:":
            stepRow(by: -1); return true
        case "pageDown:":
            stepRow(by: 6); return true
        case "pageUp:":
            stepRow(by: -6); return true
        case "moveToBeginningOfDocument:":
            stepRow(by: -max(1, filteredItems.count)); return true
        case "moveToEndOfDocument:":
            stepRow(by: max(1, filteredItems.count)); return true
        case "insertNewline:":
            if NSApp.currentEvent?.modifierFlags.contains(.option) == true {
                pasteSelectedItem(plainText: true)
            } else {
                pasteSelectedItem(plainText: false)
            }
            return true
        case "deleteToBeginningOfLine:", "deleteToBeginningOfParagraph:":
            guard !searchField.stringValue.isEmpty else { return false }
            clearSearchField()
            return true
        case "deleteBackward:":
            guard NSApp.currentEvent?.modifierFlags.contains(.command) == true else { return false }
            if !searchField.stringValue.isEmpty {
                clearSearchField()
            } else {
                deleteSelectedItem()
            }
            return true
        case "cancelOperation:":
            if !searchField.stringValue.isEmpty {
                clearSearchField()
            } else {
                hide()
            }
            return true
        case "insertTab:":
            if !filteredItems.isEmpty {
                window?.makeFirstResponder(tableView)
                return true
            }
            return false
        default:
            return false
        }
    }

    @objc private func changeKindFilter() {
        refresh()
    }

    fileprivate func selectKindFilter(_ index: Int) {
        guard index >= 0 && index < kindFilter.segmentCount else { return }
        kindFilter.selectedSegment = index
        refresh()
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        filteredItems.count
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updatePreview()
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard filteredItems.indices.contains(row) else { return nil }
        let item = filteredItems[row]
        switch item.kind {
        case .text:
            return item.text as NSString
        case .file:
            if let url = item.fileURL {
                return url as NSURL
            }
            return item.text as NSString
        case .image:
            guard let png = store.images.pngData(for: item.id) else { return nil }
            let pbItem = NSPasteboardItem()
            pbItem.setData(png, forType: .png)
            if let tiff = NSImage(data: png)?.tiffRepresentation {
                pbItem.setData(tiff, forType: .tiff)
            }
            return pbItem
        }
    }

    func tableView(
        _ tableView: NSTableView,
        viewFor tableColumn: NSTableColumn?,
        row: Int
    ) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("HistoryCell")
        let cell = tableView.makeView(withIdentifier: identifier, owner: self) as? HistoryCellView
            ?? HistoryCellView()
        cell.identifier = identifier
        let item = filteredItems[row]
        let itemID = item.id
        cell.configure(
            item: item,
            thumbnail: item.isImage ? store.images.thumbnail(for: item.id) : nil,
            highlightQuery: currentTrimmedQuery
        )
        cell.onQuickPin = { [weak self] in self?.togglePin(itemID: itemID) }
        cell.onQuickDelete = { [weak self] in self?.deleteItem(itemID: itemID) }
        return cell
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let identifier = NSUserInterfaceItemIdentifier("HistoryRow")
        let rowView = (tableView.makeView(withIdentifier: identifier, owner: self) as? HistoryRowView)
            ?? HistoryRowView()
        rowView.identifier = identifier
        let isLastPinned = filteredItems.indices.contains(row)
            && filteredItems[row].isPinned
            && filteredItems.indices.contains(row + 1)
            && !filteredItems[row + 1].isPinned
        rowView.showsPinnedDivider = isLastPinned
        return rowView
    }

    @objc private func clipViewDidScroll(_ notification: Notification) {
        tableView.enumerateAvailableRowViews { rowView, _ in
            (rowView as? HistoryRowView)?.updateHoverState()
        }
    }

    private func updatePreview() {
        let row = tableView.selectedRow
        updatePasteButtonAppearance()
        guard filteredItems.indices.contains(row) else {
            previewView.showEmptyState()
            pasteButton.isEnabled = false
            return
        }
        pasteButton.isEnabled = true
        let item = filteredItems[row]
        previewView.display(item: item, images: store.images, highlightQuery: currentTrimmedQuery)
    }

    @objc private func activateSelectedItem() {
        let usePlain = isOptionModifierPressed || NSApp.currentEvent?.modifierFlags.contains(.option) == true
        pasteSelectedItem(plainText: usePlain)
    }

    private func copyArbitraryString(_ string: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(string, forType: .string)
        onPasteboardWrite?(pasteboard.changeCount)
    }

    fileprivate func copySelectedItem() {
        let row = tableView.selectedRow
        guard filteredItems.indices.contains(row) else { return }
        guard writeToPasteboard(filteredItems[row], plainText: false) else { return }
        hide()
    }

    fileprivate func deleteSelectedItem() {
        let row = tableView.selectedRow
        guard filteredItems.indices.contains(row) else { return }
        deleteRow(at: row)
    }

    private func deleteItem(itemID: UUID) {
        guard let row = filteredItems.firstIndex(where: { $0.id == itemID }) else { return }
        deleteRow(at: row)
    }

    private func deleteRow(at row: Int) {
        guard filteredItems.indices.contains(row) else { return }
        let item = filteredItems[row]

        isDeletingSelectedItem = true
        defer { isDeletingSelectedItem = false }

        let deleted = store.delete(id: item.id)
        lastDeletedRecord = deleted

        filteredItems.remove(at: row)
        tableView.removeRows(at: IndexSet(integer: row), withAnimation: .effectFade)

        if !filteredItems.isEmpty {
            let nextRow = min(row, filteredItems.count - 1)
            tableView.selectRowIndexes(IndexSet(integer: nextRow), byExtendingSelection: false)
        } else {
            tableView.deselectAll(nil)
        }
        countLabel.stringValue = "\(filteredItems.count) 条"
        let query = currentTrimmedQuery
        updateEmptyStateContent(query: query)
        listEmptyState.isHidden = !filteredItems.isEmpty
        updatePreview()

        if deleted != nil {
            toastView.show(
                symbol: "trash",
                tint: .secondaryLabelColor,
                message: "已删除记录",
                actionTitle: "撤销 ⌘Z",
                duration: 3.8
            ) { [weak self] in
                self?.undoLastDeletion()
            }
        }
    }

    fileprivate func undoLastDeletion() {
        guard let record = lastDeletedRecord else { return }
        lastDeletedRecord = nil
        store.restore(record)
        refresh()
        if let idx = filteredItems.firstIndex(where: { $0.id == record.item.id }) {
            tableView.selectRowIndexes(IndexSet(integer: idx), byExtendingSelection: false)
            tableView.scrollRowToVisible(idx)
            updatePreview()
        }
        toastView.show(symbol: "arrow.uturn.backward.circle.fill", tint: .systemGreen, message: "已恢复记录")
    }

    fileprivate func togglePinSelectedItem() {
        let row = tableView.selectedRow
        guard filteredItems.indices.contains(row) else { return }
        togglePin(itemID: filteredItems[row].id)
    }

    private func togglePin(itemID: UUID) {
        let wasPinned = store.items.first(where: { $0.id == itemID })?.isPinned ?? false
        tableView.noteKeyboardNavigation()
        store.togglePin(id: itemID)
        refresh()
        if let idx = filteredItems.firstIndex(where: { $0.id == itemID }) {
            tableView.selectRowIndexes(IndexSet(integer: idx), byExtendingSelection: false)
            tableView.scrollRowToVisible(idx)
            updatePreview()
        }
        toastView.show(
            symbol: wasPinned ? "pin.slash" : "pin.fill",
            tint: wasPinned ? .secondaryLabelColor : .systemOrange,
            message: wasPinned ? "已取消置顶" : "已置顶"
        )
    }

    @discardableResult
    fileprivate func saveSelectedImage() -> Bool {
        let row = tableView.selectedRow
        guard filteredItems.indices.contains(row), filteredItems[row].isImage else { return false }
        let item = filteredItems[row]
        guard let pngData = store.images.pngData(for: item.id) else { return false }

        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [.png]
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        savePanel.nameFieldStringValue = "ClipTiny-\(formatter.string(from: item.createdAt)).png"
        savePanel.canCreateDirectories = true

        guard let hostWindow = window else { return false }
        savePanel.beginSheetModal(for: hostWindow) { [weak self] response in
            guard response == .OK, let url = savePanel.url else { return }
            do {
                try pngData.write(to: url, options: .atomic)
                self?.toastView.show(symbol: "checkmark.circle.fill", tint: .systemGreen, message: "图片已保存")
            } catch {
                self?.toastView.show(symbol: "exclamationmark.triangle.fill", tint: .systemOrange, message: "保存失败")
            }
        }
        return true
    }

    @objc fileprivate func openSelectedItemLink() {
        let row = tableView.selectedRow
        guard filteredItems.indices.contains(row) else { return }
        let trimmed = filteredItems[row].text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmed), ["https", "http"].contains(url.scheme?.lowercased() ?? "") {
            NSWorkspace.shared.open(url)
            hide()
        }
    }

    @objc fileprivate func revealSelectedItemInFinder() {
        let row = tableView.selectedRow
        guard filteredItems.indices.contains(row) else { return }
        let item = filteredItems[row]
        if let url = item.fileURL {
            NSWorkspace.shared.activateFileViewerSelecting([url])
            hide()
        }
    }

    fileprivate func pasteSelectedItem(plainText: Bool = false) {
        let row = tableView.selectedRow
        guard filteredItems.indices.contains(row) else { return }
        let item = filteredItems[row]
        let effectivePlain = plainText && !item.isImage && !item.isFile
        guard writeToPasteboard(item, plainText: effectivePlain) else { return }

        hide()

        guard PasteService.accessibilityAutomationAllowed(defaults: defaults) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
            PasteService.pasteWhenCursorAvailable(attemptsLeft: 10)
        }
    }

    private func writeToPasteboard(_ item: HistoryItem, plainText: Bool) -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()

        if plainText {
            let cleanedText = PasteService.formatPlainText(item.text)
            pasteboard.setString(cleanedText, forType: .string)
            onPasteboardWrite?(pasteboard.changeCount)
            return true
        }

        switch item.kind {
        case .text:
            pasteboard.setString(item.text, forType: .string)
        case .image:
            guard let png = store.images.pngData(for: item.id) else { return false }
            pasteboard.declareTypes([.png, .tiff], owner: nil)
            pasteboard.setData(png, forType: .png)
            if let tiff = NSImage(data: png)?.tiffRepresentation {
                pasteboard.setData(tiff, forType: .tiff)
            }
        case .file:
            if let url = item.fileURL {
                pasteboard.writeObjects([url as NSURL])
                pasteboard.setString(url.path, forType: .string)
            } else {
                pasteboard.setString(item.text, forType: .string)
            }
        }
        onPasteboardWrite?(pasteboard.changeCount)
        return true
    }
}
