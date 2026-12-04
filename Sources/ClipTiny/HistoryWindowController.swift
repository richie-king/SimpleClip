import AppKit
import ApplicationServices
import UniformTypeIdentifiers

enum WindowPositionMode: String, CaseIterable {
    case centerAndRemember = "remember", followMouse = "mouse", followFocusedElement = "cursor"
}

final class ShortcutPanel: NSPanel {
    weak var controller: HistoryWindowController?

    override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        controller?.updateOptionModifierState(isPressed: event.modifierFlags.intersection([.command, .option, .control]) == .option)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if mods == .command, let key = event.charactersIgnoringModifiers?.lowercased() {
            switch key {
            case "f": controller?.focusSearch(); return true
            case "w": controller?.hide(); return true
            case "c": if controller?.isSearchFieldFocusedWithSelection == true { return false }; controller?.copySelectedItem(); return true
            case "1", "2", "3", "4": if let n = Int(key) { controller?.selectKindFilter(n - 1); return true }
            case "o": controller?.openSelectedItemLink(); return true
            case "r": controller?.revealSelectedItemInFinder(); return true
            case "p": controller?.togglePinSelectedItem(); return true
            case "s": if controller?.saveSelectedImage() == true { return true }
            case "z": if controller?.canUndoDeletion == true { controller?.undoLastDeletion(); return true }
            default: break
            }
            if event.keyCode == 51 {
                if controller?.isSearchFieldFocusedWithText == true || controller?.isSearchFieldComposingText == true { return false }
                controller?.deleteSelectedItem(); return true
            }
        } else if mods == .option && (event.keyCode == 36 || event.keyCode == 76) {
            controller?.pasteSelectedItem(plainText: true); return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) { controller?.hide() }
}

final class KeyboardTableView: NSTableView {
    var activateSelection: (() -> Void)?, pastePlainText: (() -> Void)?, deleteSelection: (() -> Void)?
    var buildContextMenu: ((Int) -> NSMenu?)?
    private var mouseTrackingArea: NSTrackingArea?, lastMouseWindowLocation: NSPoint?

    func noteKeyboardNavigation() { lastMouseWindowLocation = window?.mouseLocationOutsideOfEventStream }
    func resetPointerTracking() { lastMouseWindowLocation = nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let mouseTrackingArea { removeTrackingArea(mouseTrackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeInActiveApp, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area); mouseTrackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        guard window?.isVisible == true else { return }
        let loc = event.locationInWindow
        if let prev = lastMouseWindowLocation, hypot(loc.x - prev.x, loc.y - prev.y) < 1.5 { return }
        lastMouseWindowLocation = loc
        let r = row(at: convert(loc, from: nil))
        if r >= 0 && r < numberOfRows && r != selectedRow { selectRowIndexes(IndexSet(integer: r), byExtendingSelection: false) }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let r = row(at: convert(event.locationInWindow, from: nil))
        guard r >= 0 && r < numberOfRows else { return nil }
        if r != selectedRow { selectRowIndexes(IndexSet(integer: r), byExtendingSelection: false) }
        return buildContextMenu?(r)
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76: event.modifierFlags.contains(.option) ? pastePlainText?() : activateSelection?()
        case 53: (window as? ShortcutPanel)?.controller?.hide()
        case 48: (window as? ShortcutPanel)?.controller?.focusSearch()
        case 117: deleteSelection?()
        default: noteKeyboardNavigation(); super.keyDown(with: event)
        }
    }
}

private enum KeycapStyle {
    static let fill = NSColor.dynamic(light: NSColor.white.withAlphaComponent(0.76), dark: NSColor.white.withAlphaComponent(0.09))
    static let hoverFill = NSColor.dynamic(light: NSColor.white.withAlphaComponent(0.95), dark: NSColor.white.withAlphaComponent(0.16))
    static let pressedFill = NSColor.dynamic(light: NSColor.black.withAlphaComponent(0.06), dark: NSColor.white.withAlphaComponent(0.22))
    static let stroke = NSColor.dynamic(light: NSColor.black.withAlphaComponent(0.12), dark: NSColor.white.withAlphaComponent(0.16))
    static let labelColor = NSColor.labelColor.dynamicAlpha(0.82)
}

final class KeycapBadgeView: NSView {
    private let key: String, tintColor: NSColor?
    private static let font = NSFont.monospacedSystemFont(ofSize: 10, weight: .semibold)
    init(key: String, tint: NSColor? = nil) { self.key = key; self.tintColor = tint; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var intrinsicContentSize: NSSize { NSSize(width: max(20, ceil((key as NSString).size(withAttributes: [.font: Self.font]).width) + 10), height: 18) }
    override func draw(_ dirtyRect: NSRect) {
        let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.25, dy: 0.25), xRadius: 5, yRadius: 5)
        KeycapStyle.fill.setFill(); p.fill(); KeycapStyle.stroke.setStroke(); p.lineWidth = 0.5; p.stroke()
        let attrs: [NSAttributedString.Key: Any] = [.font: Self.font, .foregroundColor: tintColor ?? KeycapStyle.labelColor]
        let sz = (key as NSString).size(withAttributes: attrs)
        (key as NSString).draw(at: NSPoint(x: round((bounds.width - sz.width) * 0.5), y: round((bounds.height - sz.height) * 0.5)), withAttributes: attrs)
    }
}

final class KeycapCloseButton: HoverButton {
    private static let font = NSFont.monospacedSystemFont(ofSize: 10.5, weight: .semibold)
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect); title = "esc"; bezelStyle = .inline
        image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "关闭")
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func draw(_ dirtyRect: NSRect) {
        let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
        (isHighlighted ? KeycapStyle.pressedFill : (isHovered ? KeycapStyle.hoverFill : KeycapStyle.fill)).setFill(); p.fill()
        KeycapStyle.stroke.setStroke(); p.lineWidth = 0.5; p.stroke()
        let fg: NSColor = isHovered ? .labelColor : .secondaryLabelColor
        let attrs: [NSAttributedString.Key: Any] = [.font: Self.font, .foregroundColor: fg]
        let text = title as NSString, sz = text.size(withAttributes: attrs), side: CGFloat = 8.5, gap: CGFloat = 4
        let x = round((bounds.width - (side + gap + sz.width)) * 0.5)
        let cfg = NSImage.SymbolConfiguration(pointSize: 8.5, weight: .bold).applying(.init(paletteColors: [fg]))
        image?.withSymbolConfiguration(cfg)?.draw(in: NSRect(x: x, y: round((bounds.height - side) * 0.5), width: side, height: side))
        text.draw(at: NSPoint(x: x + side + gap, y: round((bounds.height - sz.height) * 0.5)), withAttributes: attrs)
    }
}

final class PrimaryActionButton: HoverButton {
    private static let font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
    private static let disabledFill = NSColor.labelColor.dynamicAlpha(0.08)
    var usesAlternateAccent = false { didSet { if oldValue != usesAlternateAccent { needsDisplay = true } } }
    override var intrinsicContentSize: NSSize { NSSize(width: max(78, ceil((title as NSString).size(withAttributes: [.font: Self.font]).width) + 34), height: 24) }
    override func draw(_ dirtyRect: NSRect) {
        let p = NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7)
        if !isEnabled { Self.disabledFill.setFill(); p.fill() } else {
            (usesAlternateAccent ? NSColor.systemOrange : .controlAccentColor).withAlphaComponent(isHighlighted ? 0.80 : (isHovered ? 1.0 : 0.92)).setFill(); p.fill()
            let hi = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.25, dy: 0.25), xRadius: 7, yRadius: 7)
            NSColor.white.withAlphaComponent(0.18).setStroke(); hi.lineWidth = 0.5; hi.stroke()
        }
        let fg: NSColor = isEnabled ? .white : .tertiaryLabelColor
        let attrs: [NSAttributedString.Key: Any] = [.font: Self.font, .foregroundColor: fg]
        let text = title as NSString, sz = text.size(withAttributes: attrs), side: CGFloat = 10, gap: CGFloat = 5
        let x = round((bounds.width - (sz.width + gap + side)) * 0.5)
        text.draw(at: NSPoint(x: x, y: round((bounds.height - sz.height) * 0.5)), withAttributes: attrs)
        let cfg = NSImage.SymbolConfiguration(pointSize: 9.5, weight: .bold).applying(.init(paletteColors: [fg]))
        image?.withSymbolConfiguration(cfg)?.draw(in: NSRect(x: x + sz.width + gap, y: round((bounds.height - side) * 0.5), width: side, height: side))
    }
}

final class FloatingToastView: NSView {
    private let iconView = NSImageView(), messageLabel = NSTextField(labelWithString: "")
    private let actionButton = NSButton(title: "", target: nil, action: nil)
    private var actionHandler: (() -> Void)?, dismissTimer: Timer?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect); alphaValue = 0; isHidden = true
        let glass = NSGlassEffectView(); glass.style = .regular; glass.cornerRadius = 15
        let surface = NSView(); glass.contentView = surface; addAutoLayoutSubviews([glass])
        iconView.symbolConfiguration = .init(pointSize: 11.5, weight: .semibold)
        messageLabel.font = .systemFont(ofSize: 11.5, weight: .medium)
        actionButton.bezelStyle = .accessoryBarAction; actionButton.controlSize = .small; actionButton.font = .systemFont(ofSize: 11, weight: .semibold)
        actionButton.contentTintColor = .controlAccentColor; actionButton.target = self; actionButton.action = #selector(actionTapped); actionButton.isHidden = true
        let stack = NSStackView(views: [iconView, messageLabel, actionButton])
        stack.alignment = .centerY; stack.spacing = 7; stack.detachesHiddenViews = true; surface.addAutoLayoutSubviews([stack])
        NSLayoutConstraint.activate(glass.pinEdges(to: self) + stack.pinEdges(to: surface, inset: NSEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)))
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(symbol: String, tint: NSColor = .controlAccentColor, message: String, actionTitle: String? = nil, duration: TimeInterval = 1.6, action: (() -> Void)? = nil) {
        dismissTimer?.invalidate()
        iconView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil); iconView.contentTintColor = tint
        messageLabel.stringValue = message; actionHandler = action
        actionButton.title = actionTitle ?? ""; actionButton.isHidden = (actionTitle == nil); isHidden = false
        NSAnimationContext.runAnimationGroup { $0.duration = 0.16; animator().alphaValue = 1 }
        dismissTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in self?.dismiss() }
    }

    func dismiss(immediate: Bool = false) {
        dismissTimer?.invalidate(); dismissTimer = nil; actionHandler = nil
        if immediate { alphaValue = 0; isHidden = true; return }
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.18; animator().alphaValue = 0 }) { [weak self] in
            if self?.alphaValue == 0 { self?.isHidden = true }
        }
    }
    @objc private func actionTapped() { let h = actionHandler; dismiss(immediate: true); h?() }
}

final class HistoryWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate, NSSearchFieldDelegate {
    private static let windowFrameKey = "HistoryWindowFrame", windowPositionModeKey = "WindowPositionMode"
    private static let minimumSize = NSSize(width: 760, height: 440)
    private static let saveDateFormatter: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyyMMdd-HHmmss"; return f }()

    private let defaults: UserDefaults, store: HistoryStore
    private let searchField = NSSearchField(), searchIcon = NSImageView(), closeButton = KeycapCloseButton(frame: .zero)
    private let tableView = KeyboardTableView(), countLabel = NSTextField(labelWithString: "")
    private let kindFilter = NSSegmentedControl(labels: ["全部", "文本", "图片", "文件"], trackingMode: .selectOne, target: nil, action: nil)
    private let listEmptyState = NSStackView(), listEmptyIcon = NSImageView()
    private let listEmptyTitle = NSTextField(labelWithString: "还没有复制记录")
    private let listEmptyDetail = NSTextField(labelWithString: "复制文本、图片或文件后，会显示在这里")
    private let clearSearchButton = NSButton(title: "清除搜索条件", target: nil, action: nil)
    private let previewView = HistoryPreviewCardView(), pasteButton = PrimaryActionButton(frame: .zero), toastView = FloatingToastView()

    private var filteredItems: [HistoryItem] = [], previousApp: NSRunningApplication?, lastDeletedRecord: HistoryStore.DeletedRecord?
    private var isDeletingSelectedItem = false, isOptionModifierPressed = false

    var onPasteboardWrite: ((Int) -> Void)?
    private var searchEditor: NSTextView? { searchField.currentEditor() as? NSTextView }
    var canUndoDeletion: Bool { lastDeletedRecord != nil && !isSearchFieldFocusedWithText }
    var isSearchFieldFocused: Bool { searchEditor != nil || window?.firstResponder === searchField }
    var isSearchFieldFocusedWithText: Bool { isSearchFieldFocused && !searchField.stringValue.isEmpty }
    var isSearchFieldFocusedWithSelection: Bool { (searchEditor?.selectedRange().length ?? 0) > 0 }
    var isSearchFieldComposingText: Bool { searchEditor?.hasMarkedText() ?? false }
    private var currentTrimmedQuery: String { searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }

    init(store: HistoryStore, defaults: UserDefaults = .standard) {
        self.defaults = defaults; self.store = store
        let panel = ShortcutPanel(
            contentRect: NSRect(x: 0, y: 0, width: Self.minimumSize.width + 100, height: Self.minimumSize.height + 80),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false
        )
        panel.title = "ClipTiny · 剪贴板历史"; panel.isOpaque = false; panel.backgroundColor = .clear
        panel.hasShadow = true; panel.titleVisibility = .hidden; panel.titlebarAppearsTransparent = true
        [.closeButton, .miniaturizeButton, .zoomButton].forEach { panel.standardWindowButton($0)?.isHidden = true }
        panel.isReleasedWhenClosed = false; panel.isMovableByWindowBackground = true; panel.level = .floating; panel.minSize = Self.minimumSize
        super.init(window: panel)
        panel.delegate = self; panel.controller = self
        configureUI(); restoreWindowFrame(); refresh()

        previewView.onTogglePin = { [weak self] in self?.togglePinSelectedItem() }
        previewView.onOpenLink = { [weak self] in self?.openSelectedItemLink() }
        previewView.onRevealInFinder = { [weak self] in self?.revealSelectedItemInFinder() }
        previewView.onSaveImage = { [weak self] in _ = self?.saveSelectedImage() }
        previewView.onCopyColorValue = { [weak self] val in
            self?.copyArbitraryString(val); self?.toastView.show(symbol: "checkmark.circle.fill", tint: .systemGreen, message: "已复制 \(val)")
        }
        store.onChange = { [weak self] in guard let self, !self.isDeletingSelectedItem else { return }; self.refresh() }
    }

    deinit { NotificationCenter.default.removeObserver(self) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func clearSearchField() { searchField.stringValue = ""; searchEditor?.string = ""; refresh() }
    func toggle() { window?.isVisible == true ? hide() : show() }

    func show() {
        previousApp = NSWorkspace.shared.frontmostApplication; isOptionModifierPressed = false
        tableView.resetPointerTracking(); positionWindow(); refresh()
        NSApplication.shared.activate(); window?.makeKeyAndOrderFront(nil)
        if !filteredItems.isEmpty { selectRow(0, scroll: true) }
        tableView.noteKeyboardNavigation(); focusSearch()
    }

    func hide() {
        isOptionModifierPressed = false; lastDeletedRecord = nil; toastView.dismiss(immediate: true)
        updatePasteButtonAppearance(); saveWindowFrame(); store.flushSync()
        window?.orderOut(nil); clearSearchField(); previousApp?.activate()
    }

    func windowWillClose(_ notification: Notification) { saveWindowFrame(); store.flushSync() }
    fileprivate func updateOptionModifierState(isPressed: Bool) {
        guard isOptionModifierPressed != isPressed else { return }
        isOptionModifierPressed = isPressed; updatePasteButtonAppearance()
    }

    private func updatePasteButtonAppearance() {
        let row = tableView.selectedRow
        let plain = isOptionModifierPressed && filteredItems.indices.contains(row) && !filteredItems[row].isImage && !filteredItems[row].isFile
        pasteButton.title = plain ? "纯文本" : "粘贴"; pasteButton.usesAlternateAccent = plain
        pasteButton.toolTip = plain ? "纯文本清理空白粘贴 (⌥回车)" : "粘贴到刚才的应用（回车，按住 ⌥ 纯文本粘贴）"; pasteButton.needsDisplay = true
    }

    private func clampOrigin(_ x: CGFloat, _ y: CGFloat, size: NSSize, in screen: NSScreen) -> NSPoint {
        let v = screen.visibleFrame
        return NSPoint(x: max(v.minX + 10, min(x, v.maxX - size.width - 10)), y: max(v.minY + 10, min(y, v.maxY - size.height - 10)))
    }

    private func positionWindow() {
        guard let panel = window else { return }
        let mode = WindowPositionMode(rawValue: defaults.string(forKey: Self.windowPositionModeKey) ?? "") ?? .centerAndRemember
        if mode == .followMouse { positionNearMouse(panel) }
        else if mode == .followFocusedElement && !positionNearFocusedElement(panel) { positionNearMouse(panel) }
    }

    private func positionNearMouse(_ panel: NSWindow) {
        let m = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSPointInRect(m, $0.frame) }) ?? NSScreen.main ?? panel.screen else { return }
        let s = panel.frame.size
        panel.setFrameOrigin(clampOrigin(m.x - s.width * 0.3, m.y - s.height * 0.1, size: s, in: screen))
    }

    private func positionNearFocusedElement(_ panel: NSWindow) -> Bool {
        var focused: CFTypeRef?, posVal: CFTypeRef?, sizeVal: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let val = focused, CFGetTypeID(val) == AXUIElementGetTypeID() else { return false }
        let el = val as! AXUIElement
        guard AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &posVal) == .success,
              AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &sizeVal) == .success,
              let posAX = posVal, let sizeAX = sizeVal else { return false }
        var pt = CGPoint.zero, elSize = CGSize.zero
        guard AXValueGetValue(posAX as! AXValue, .cgPoint, &pt), AXValueGetValue(sizeAX as! AXValue, .cgSize, &elSize),
              let primary = NSScreen.screens.first else { return false }
        let primaryH = primary.frame.height, cocoaY = primaryH - (pt.y + elSize.height)
        let screen = NSScreen.screens.first { NSPointInRect(NSPoint(x: pt.x, y: cocoaY), $0.frame) } ?? primary
        let s = panel.frame.size
        var y = cocoaY - s.height - 10
        if y < screen.visibleFrame.minY { y = (primaryH - pt.y) + 10 }
        panel.setFrameOrigin(clampOrigin(pt.x, y, size: s, in: screen)); return true
    }

    private func restoreWindowFrame() {
        guard let panel = window else { return }
        guard let saved = defaults.string(forKey: Self.windowFrameKey) else { panel.center(); return }
        let rect = NSRectFromString(saved)
        guard let screen = NSScreen.screens.first(where: { $0.visibleFrame.intersects(rect) }) ?? NSScreen.main ?? NSScreen.screens.first else { panel.center(); return }
        let v = screen.visibleFrame
        let size = NSSize(width: min(max(rect.width, Self.minimumSize.width), v.width - 40, 1200), height: min(max(rect.height, Self.minimumSize.height), v.height - 40, 800))
        panel.setFrame(NSRect(origin: clampOrigin(rect.origin.x, rect.origin.y, size: size, in: screen), size: size), display: false)
    }

    private func saveWindowFrame() { if let frame = window?.frame { defaults.set(NSStringFromRect(frame), forKey: Self.windowFrameKey) } }

    private func configureUI() {
        guard let contentView = window?.contentView else { return }
        let glass = NSGlassEffectView(); glass.style = .regular; glass.cornerRadius = 22
        let surface = NSView(); glass.contentView = surface; contentView.addAutoLayoutSubviews([glass])
        NSLayoutConstraint.activate(glass.pinEdges(to: contentView))

        searchField.placeholderString = "搜索文本、拼音、链接或文件…"; searchField.font = .systemFont(ofSize: 16.5)
        searchField.isBordered = false; searchField.drawsBackground = false; searchField.focusRingType = .none
        (searchField.cell as? NSSearchFieldCell)?.searchButtonCell = nil
        searchField.sendsSearchStringImmediately = true; searchField.delegate = self; searchField.setAccessibilityLabel("搜索剪贴板历史")

        searchIcon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        searchIcon.symbolConfiguration = .init(pointSize: 16.5, weight: .medium); searchIcon.contentTintColor = .secondaryLabelColor
        closeButton.target = self; closeButton.action = #selector(closeHistory); closeButton.toolTip = "关闭历史窗口 (Esc)"; closeButton.setAccessibilityLabel("关闭历史窗口")

        kindFilter.selectedSegment = 0; kindFilter.segmentStyle = .capsule; kindFilter.segmentDistribution = .fillEqually
        kindFilter.controlSize = .small; kindFilter.font = .systemFont(ofSize: 11.5, weight: .medium)
        kindFilter.target = self; kindFilter.action = #selector(changeKindFilter); kindFilter.setAccessibilityLabel("记录类型")
        countLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium); countLabel.textColor = .tertiaryLabelColor; countLabel.alignment = .right

        let col = NSTableColumn(identifier: .init("content")); col.resizingMask = .autoresizingMask
        tableView.addTableColumn(col); tableView.headerView = nil; tableView.style = .plain; tableView.rowHeight = 58
        tableView.intercellSpacing = .zero; tableView.backgroundColor = .clear; tableView.selectionHighlightStyle = .regular
        tableView.focusRingType = .none; tableView.dataSource = self; tableView.delegate = self
        tableView.target = self; tableView.action = #selector(tableViewClicked); tableView.doubleAction = #selector(activateSelectedItem)
        tableView.setDraggingSourceOperationMask(.copy, forLocal: false); tableView.setAccessibilityLabel("剪贴板历史记录")
        tableView.activateSelection = { [weak self] in self?.pasteSelectedItem(plainText: false) }
        tableView.pastePlainText = { [weak self] in self?.pasteSelectedItem(plainText: true) }
        tableView.deleteSelection = { [weak self] in self?.deleteSelectedItem() }
        tableView.buildContextMenu = { [weak self] in self?.makeContextMenu(forRow: $0) }

        let scrollView = NSScrollView()
        scrollView.documentView = tableView; scrollView.hasVerticalScroller = true; scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay; scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsets(top: 2, left: 0, bottom: 6, right: 0); scrollView.drawsBackground = false; scrollView.borderType = .noBorder
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(clipViewDidScroll(_:)), name: NSView.boundsDidChangeNotification, object: scrollView.contentView)

        listEmptyIcon.image = NSImage(systemSymbolName: "tray", accessibilityDescription: nil)
        listEmptyIcon.symbolConfiguration = .init(pointSize: 30, weight: .light); listEmptyIcon.contentTintColor = .tertiaryLabelColor
        listEmptyIcon.translatesAutoresizingMaskIntoConstraints = false; listEmptyIcon.heightAnchor.constraint(equalToConstant: 40).isActive = true
        listEmptyTitle.font = .systemFont(ofSize: 14, weight: .medium); listEmptyTitle.textColor = .secondaryLabelColor
        listEmptyDetail.font = .systemFont(ofSize: 12); listEmptyDetail.textColor = .tertiaryLabelColor
        listEmptyDetail.alignment = .center; listEmptyDetail.maximumNumberOfLines = 2; listEmptyDetail.lineBreakMode = .byWordWrapping
        clearSearchButton.bezelStyle = .accessoryBarAction; clearSearchButton.controlSize = .small; clearSearchButton.font = .systemFont(ofSize: 11.5, weight: .medium)
        clearSearchButton.target = self; clearSearchButton.action = #selector(clearSearchButtonTapped); clearSearchButton.isHidden = true
        listEmptyState.orientation = .vertical; listEmptyState.alignment = .centerX; listEmptyState.spacing = 8
        [listEmptyIcon, listEmptyTitle, listEmptyDetail, clearSearchButton].forEach(listEmptyState.addArrangedSubview)

        pasteButton.title = "粘贴"; pasteButton.image = NSImage(systemSymbolName: "return", accessibilityDescription: nil)
        pasteButton.target = self; pasteButton.action = #selector(activateSelectedItem); pasteButton.toolTip = "粘贴到刚才的应用（回车，按住 ⌥ 纯文本粘贴）"

        let footer = NSStackView(views: [
            shortcutHint("↑↓", "选择"), shortcutHint("⌘F", "搜索"), shortcutHint("⌘C", "复制"),
            shortcutHint("⌘P", "置顶", tint: .systemOrange), shortcutHint("⌘⌫", "删除")
        ])
        footer.spacing = 14; footer.alignment = .centerY
        let brand = NSTextField(labelWithString: "ClipTiny"); brand.font = .systemFont(ofSize: 11.5, weight: .semibold); brand.textColor = .tertiaryLabelColor

        let headerGuide = NSLayoutGuide(), listRegion = NSLayoutGuide()
        surface.addLayoutGuide(headerGuide); surface.addLayoutGuide(listRegion)
        let topDiv = makeDivider(), colDiv = makeDivider(), botDiv = makeDivider()
        surface.addAutoLayoutSubviews([searchIcon, searchField, closeButton, kindFilter, countLabel, scrollView, listEmptyState, previewView, pasteButton, footer, brand, topDiv, colDiv, botDiv, toastView])
        NSLayoutConstraint.activate([
            headerGuide.topAnchor.constraint(equalTo: surface.topAnchor), headerGuide.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            headerGuide.trailingAnchor.constraint(equalTo: surface.trailingAnchor), headerGuide.heightAnchor.constraint(equalToConstant: 58),
            searchIcon.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 24), searchIcon.centerYAnchor.constraint(equalTo: headerGuide.centerYAnchor),
            searchIcon.widthAnchor.constraint(equalToConstant: 18), searchIcon.heightAnchor.constraint(equalToConstant: 18),
            searchField.leadingAnchor.constraint(equalTo: searchIcon.trailingAnchor, constant: 10),
            searchField.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -14), searchField.centerYAnchor.constraint(equalTo: headerGuide.centerYAnchor),
            closeButton.centerYAnchor.constraint(equalTo: headerGuide.centerYAnchor), closeButton.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -20),
            closeButton.widthAnchor.constraint(equalToConstant: 50), closeButton.heightAnchor.constraint(equalToConstant: 23),
            topDiv.topAnchor.constraint(equalTo: headerGuide.bottomAnchor), topDiv.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            topDiv.trailingAnchor.constraint(equalTo: surface.trailingAnchor), topDiv.heightAnchor.constraint(equalToConstant: 1),
            listRegion.leadingAnchor.constraint(equalTo: surface.leadingAnchor), listRegion.topAnchor.constraint(equalTo: topDiv.bottomAnchor),
            listRegion.widthAnchor.constraint(equalTo: surface.widthAnchor, multiplier: 0.48), listRegion.heightAnchor.constraint(equalToConstant: 0),
            colDiv.leadingAnchor.constraint(equalTo: listRegion.trailingAnchor), colDiv.widthAnchor.constraint(equalToConstant: 1),
            colDiv.topAnchor.constraint(equalTo: topDiv.bottomAnchor), colDiv.bottomAnchor.constraint(equalTo: botDiv.topAnchor),
            kindFilter.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 18), kindFilter.topAnchor.constraint(equalTo: topDiv.bottomAnchor, constant: 12),
            kindFilter.widthAnchor.constraint(equalToConstant: 224), kindFilter.heightAnchor.constraint(equalToConstant: 24),
            countLabel.centerYAnchor.constraint(equalTo: kindFilter.centerYAnchor), countLabel.trailingAnchor.constraint(equalTo: colDiv.leadingAnchor, constant: -16),
            scrollView.topAnchor.constraint(equalTo: kindFilter.bottomAnchor, constant: 10), scrollView.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 6),
            scrollView.trailingAnchor.constraint(equalTo: colDiv.leadingAnchor, constant: -6), scrollView.bottomAnchor.constraint(equalTo: botDiv.topAnchor, constant: -8),
            listEmptyState.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor), listEmptyState.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),
            listEmptyState.widthAnchor.constraint(lessThanOrEqualTo: scrollView.widthAnchor, constant: -24),
            previewView.topAnchor.constraint(equalTo: kindFilter.topAnchor), previewView.leadingAnchor.constraint(equalTo: colDiv.trailingAnchor, constant: 14),
            previewView.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -16), previewView.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor),
            botDiv.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -42), botDiv.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            botDiv.trailingAnchor.constraint(equalTo: surface.trailingAnchor), botDiv.heightAnchor.constraint(equalToConstant: 1),
            brand.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 24), brand.centerYAnchor.constraint(equalTo: surface.bottomAnchor, constant: -21),
            footer.leadingAnchor.constraint(equalTo: brand.trailingAnchor, constant: 16), footer.centerYAnchor.constraint(equalTo: brand.centerYAnchor),
            pasteButton.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -18), pasteButton.centerYAnchor.constraint(equalTo: brand.centerYAnchor),
            pasteButton.heightAnchor.constraint(equalToConstant: 24),
            toastView.centerXAnchor.constraint(equalTo: surface.centerXAnchor), toastView.bottomAnchor.constraint(equalTo: botDiv.topAnchor, constant: -12)
        ])
    }

    private func makeDivider() -> NSBox {
        let b = NSBox(); b.boxType = .custom; b.borderWidth = 0
        b.fillColor = NSColor.dynamic(light: NSColor.black.withAlphaComponent(0.075), dark: NSColor.white.withAlphaComponent(0.095)); return b
    }

    private func shortcutHint(_ key: String, _ title: String, tint: NSColor? = nil) -> NSView {
        let lbl = NSTextField(labelWithString: title); lbl.font = .systemFont(ofSize: 11, weight: .medium); lbl.textColor = .secondaryLabelColor
        let s = NSStackView(views: [KeycapBadgeView(key: key, tint: tint), lbl]); s.spacing = 5; s.alignment = .centerY; return s
    }

    private func makeContextMenu(forRow row: Int) -> NSMenu? {
        guard filteredItems.indices.contains(row) else { return nil }
        let item = filteredItems[row], menu = NSMenu()
        func add(_ t: String, _ sym: String, _ act: Selector, _ key: String, _ mods: NSEvent.ModifierFlags? = nil) {
            let mi = NSMenuItem(title: t, action: act, keyEquivalent: key)
            if let mods { mi.keyEquivalentModifierMask = mods }
            mi.image = NSImage(systemSymbolName: sym, accessibilityDescription: nil); mi.target = self; menu.addItem(mi)
        }
        add("粘贴", "doc.on.clipboard", #selector(ctxPaste), "\r", [])
        if !item.isImage && !item.isFile { add("纯文本粘贴", "text.badge.checkmark", #selector(ctxPlain), "\r", [.option]) }
        add("仅复制", "doc.on.doc", #selector(ctxCopy), "c")
        switch detectContentKind(item: item) {
        case .link: add("在浏览器中打开", "safari", #selector(openSelectedItemLink), "o")
        case .file: add("在访达中显示", "folder", #selector(revealSelectedItemInFinder), "r")
        case .image: add("图片另存为…", "square.and.arrow.down", #selector(ctxSave), "s")
        default: break
        }
        menu.addItem(.separator())
        add(item.isPinned ? "取消置顶" : "置顶记录", item.isPinned ? "pin.slash" : "pin", #selector(ctxPin), "p")
        menu.addItem(.separator())
        add("删除记录", "trash", #selector(ctxDelete), "\u{08}")
        return menu
    }

    @objc private func ctxPaste() { pasteSelectedItem(plainText: false) }
    @objc private func ctxPlain() { pasteSelectedItem(plainText: true) }
    @objc private func ctxCopy() { copySelectedItem() }
    @objc private func ctxPin() { togglePinSelectedItem() }
    @objc private func ctxDelete() { deleteSelectedItem() }
    @objc private func ctxSave() { _ = saveSelectedImage() }
    @objc private func clearSearchButtonTapped() { clearSearchField(); focusSearch() }
    @objc private func closeHistory() { hide() }
    @objc private func tableViewClicked() { focusSearch() }
    @objc private func changeKindFilter() { refresh() }
    @objc private func clipViewDidScroll(_ notification: Notification) { tableView.enumerateAvailableRowViews { rv, _ in (rv as? HistoryRowView)?.updateHoverState() } }
    @objc private func activateSelectedItem() { pasteSelectedItem(plainText: isOptionModifierPressed || NSApp.currentEvent?.modifierFlags.contains(.option) == true) }

    private func selectRow(_ index: Int, scroll: Bool = false) {
        tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        if scroll { tableView.scrollRowToVisible(index) }
    }

    private func selectAndReveal(itemID: UUID) {
        if let idx = filteredItems.firstIndex(where: { $0.id == itemID }) {
            selectRow(idx, scroll: true); updatePreview()
        }
    }

    private func refresh() {
        let selectedID = filteredItems.indices.contains(tableView.selectedRow) ? filteredItems[tableView.selectedRow].id : nil
        let query = currentTrimmedQuery, prepared = query.isEmpty ? nil : PinyinHelper.PreparedQuery(query), seg = kindFilter.selectedSegment
        searchIcon.contentTintColor = query.isEmpty ? .secondaryLabelColor : .controlAccentColor
        filteredItems = store.items.filter { item in
            if (seg == 1 && item.kind != .text) || (seg == 2 && !item.isImage) || (seg == 3 && !item.isFile) { return false }
            return prepared.map { PinyinHelper.queryMatches($0, text: item.searchableText) } ?? true
        }
        countLabel.stringValue = "\(filteredItems.count) 条"; listEmptyState.isHidden = !filteredItems.isEmpty
        updateEmptyStateContent(query: query); tableView.reloadData()
        if let selectedID, let idx = filteredItems.firstIndex(where: { $0.id == selectedID }) { selectRow(idx) }
        else if !filteredItems.isEmpty { selectRow(0) }
        else { tableView.deselectAll(nil) }
        updatePreview()
    }

    private func updateEmptyStateContent(query: String) {
        let searching = !query.isEmpty
        listEmptyIcon.image = NSImage(systemSymbolName: searching ? "magnifyingglass" : "tray", accessibilityDescription: nil)
        listEmptyTitle.stringValue = searching ? "没有找到相关记录" : (kindFilter.selectedSegment == 0 ? "还没有复制记录" : "暂无\(kindFilter.label(forSegment: kindFilter.selectedSegment) ?? "")记录")
        listEmptyDetail.stringValue = searching ? "换个关键词，或按 ⌘1 查看全部类型" : "复制文本、图片或文件后，会显示在这里"
        clearSearchButton.isHidden = !searching
    }

    fileprivate func focusSearch() { window?.makeFirstResponder(searchField) }
    private func stepRow(by offset: Int) {
        guard !filteredItems.isEmpty else { return }
        tableView.noteKeyboardNavigation()
        selectRow(min(max(tableView.selectedRow + offset, 0), filteredItems.count - 1), scroll: true)
    }

    func controlTextDidChange(_ obj: Notification) { refresh() }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        guard control === searchField, !textView.hasMarkedText() else { return false }
        switch NSStringFromSelector(sel) {
        case "moveDown:": stepRow(by: 1); return true
        case "moveUp:": stepRow(by: -1); return true
        case "pageDown:": stepRow(by: 6); return true
        case "pageUp:": stepRow(by: -6); return true
        case "moveToBeginningOfDocument:": stepRow(by: -max(1, filteredItems.count)); return true
        case "moveToEndOfDocument:": stepRow(by: max(1, filteredItems.count)); return true
        case "insertNewline:": pasteSelectedItem(plainText: NSApp.currentEvent?.modifierFlags.contains(.option) == true); return true
        case "deleteToBeginningOfLine:", "deleteToBeginningOfParagraph:": guard !searchField.stringValue.isEmpty else { return false }; clearSearchField(); return true
        case "deleteBackward:": guard NSApp.currentEvent?.modifierFlags.contains(.command) == true else { return false }; searchField.stringValue.isEmpty ? deleteSelectedItem() : clearSearchField(); return true
        case "cancelOperation:": searchField.stringValue.isEmpty ? hide() : clearSearchField(); return true
        case "insertTab:": guard !filteredItems.isEmpty else { return false }; window?.makeFirstResponder(tableView); return true
        default: return false
        }
    }

    fileprivate func selectKindFilter(_ index: Int) { guard (0..<kindFilter.segmentCount).contains(index) else { return }; kindFilter.selectedSegment = index; refresh() }
    func numberOfRows(in tableView: NSTableView) -> Int { filteredItems.count }
    func tableViewSelectionDidChange(_ notification: Notification) { updatePreview() }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard filteredItems.indices.contains(row) else { return nil }
        let item = filteredItems[row]
        switch item.kind {
        case .text: return item.text as NSString
        case .file: return (item.fileURL as NSURL?) ?? (item.text as NSString)
        case .image:
            guard let png = store.images.pngData(for: item.id) else { return nil }
            let pb = NSPasteboardItem(); pb.setData(png, forType: .png)
            if let tiff = NSImage(data: png)?.tiffRepresentation { pb.setData(tiff, forType: .tiff) }
            return pb
        }
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("HistoryCell")
        let cell = (tableView.makeView(withIdentifier: id, owner: self) as? HistoryCellView) ?? HistoryCellView()
        cell.identifier = id; let item = filteredItems[row], itemID = item.id
        cell.configure(item: item, thumbnail: item.isImage ? store.images.thumbnail(for: itemID) : nil, highlightQuery: currentTrimmedQuery)
        cell.onQuickPin = { [weak self] in self?.togglePin(itemID: itemID) }
        cell.onQuickDelete = { [weak self] in self?.deleteItem(itemID: itemID) }
        return cell
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let id = NSUserInterfaceItemIdentifier("HistoryRow")
        let rv = (tableView.makeView(withIdentifier: id, owner: self) as? HistoryRowView) ?? HistoryRowView()
        rv.identifier = id
        rv.showsPinnedDivider = filteredItems.indices.contains(row) && filteredItems[row].isPinned && filteredItems.indices.contains(row + 1) && !filteredItems[row + 1].isPinned
        return rv
    }

    private func updatePreview() {
        let row = tableView.selectedRow; updatePasteButtonAppearance()
        guard filteredItems.indices.contains(row) else { previewView.showEmptyState(); pasteButton.isEnabled = false; return }
        pasteButton.isEnabled = true; previewView.display(item: filteredItems[row], images: store.images, highlightQuery: currentTrimmedQuery)
    }

    private func copyArbitraryString(_ string: String) {
        let pb = NSPasteboard.general; pb.clearContents(); pb.setString(string, forType: .string); onPasteboardWrite?(pb.changeCount)
    }

    fileprivate func copySelectedItem() {
        let row = tableView.selectedRow
        if filteredItems.indices.contains(row), writeToPasteboard(filteredItems[row], plainText: false) { hide() }
    }

    fileprivate func deleteSelectedItem() { deleteRow(at: tableView.selectedRow) }
    private func deleteItem(itemID: UUID) { if let r = filteredItems.firstIndex(where: { $0.id == itemID }) { deleteRow(at: r) } }

    private func deleteRow(at row: Int) {
        guard filteredItems.indices.contains(row) else { return }
        isDeletingSelectedItem = true; defer { isDeletingSelectedItem = false }
        let deleted = store.delete(id: filteredItems[row].id); lastDeletedRecord = deleted
        filteredItems.remove(at: row); tableView.removeRows(at: IndexSet(integer: row), withAnimation: .effectFade)
        if !filteredItems.isEmpty { selectRow(min(row, filteredItems.count - 1)) }
        else { tableView.deselectAll(nil) }
        countLabel.stringValue = "\(filteredItems.count) 条"; updateEmptyStateContent(query: currentTrimmedQuery)
        listEmptyState.isHidden = !filteredItems.isEmpty; updatePreview()
        if deleted != nil {
            toastView.show(symbol: "trash", tint: .secondaryLabelColor, message: "已删除记录", actionTitle: "撤销 ⌘Z", duration: 3.8) { [weak self] in self?.undoLastDeletion() }
        }
    }

    fileprivate func undoLastDeletion() {
        guard let record = lastDeletedRecord else { return }
        lastDeletedRecord = nil; store.restore(record); refresh(); selectAndReveal(itemID: record.item.id)
        toastView.show(symbol: "arrow.uturn.backward.circle.fill", tint: .systemGreen, message: "已恢复记录")
    }

    fileprivate func togglePinSelectedItem() {
        let row = tableView.selectedRow
        if filteredItems.indices.contains(row) { togglePin(itemID: filteredItems[row].id) }
    }

    private func togglePin(itemID: UUID) {
        let wasPinned = store.items.first { $0.id == itemID }?.isPinned ?? false
        tableView.noteKeyboardNavigation(); store.togglePin(id: itemID); refresh(); selectAndReveal(itemID: itemID)
        toastView.show(symbol: wasPinned ? "pin.slash" : "pin.fill", tint: wasPinned ? .secondaryLabelColor : .systemOrange, message: wasPinned ? "已取消置顶" : "已置顶")
    }

    @discardableResult
    fileprivate func saveSelectedImage() -> Bool {
        let row = tableView.selectedRow
        guard filteredItems.indices.contains(row), filteredItems[row].isImage,
              let png = store.images.pngData(for: filteredItems[row].id), let hostWindow = window else { return false }
        let panel = NSSavePanel(); panel.allowedContentTypes = [.png]; panel.canCreateDirectories = true
        panel.nameFieldStringValue = "ClipTiny-\(Self.saveDateFormatter.string(from: filteredItems[row].createdAt)).png"
        panel.beginSheetModal(for: hostWindow) { [weak self] res in
            guard res == .OK, let url = panel.url else { return }
            do { try png.write(to: url, options: .atomic); self?.toastView.show(symbol: "checkmark.circle.fill", tint: .systemGreen, message: "图片已保存") }
            catch { self?.toastView.show(symbol: "exclamationmark.triangle.fill", tint: .systemOrange, message: "保存失败") }
        }
        return true
    }

    @objc fileprivate func openSelectedItemLink() {
        let row = tableView.selectedRow
        guard filteredItems.indices.contains(row),
              let url = URL(string: filteredItems[row].text.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["https", "http"].contains(url.scheme?.lowercased() ?? "") else { return }
        NSWorkspace.shared.open(url); hide()
    }

    @objc fileprivate func revealSelectedItemInFinder() {
        let row = tableView.selectedRow
        guard filteredItems.indices.contains(row), let url = filteredItems[row].fileURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url]); hide()
    }

    fileprivate func pasteSelectedItem(plainText: Bool = false) {
        let row = tableView.selectedRow
        guard filteredItems.indices.contains(row) else { return }
        let item = filteredItems[row]
        guard writeToPasteboard(item, plainText: plainText && !item.isImage && !item.isFile) else { return }
        hide()
        guard PasteService.accessibilityAutomationAllowed(defaults: defaults) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { PasteService.pasteWhenCursorAvailable(attemptsLeft: 10) }
    }

    private func writeToPasteboard(_ item: HistoryItem, plainText: Bool) -> Bool {
        let pb = NSPasteboard.general; pb.clearContents()
        if plainText { pb.setString(PasteService.formatPlainText(item.text), forType: .string); onPasteboardWrite?(pb.changeCount); return true }
        switch item.kind {
        case .text: pb.setString(item.text, forType: .string)
        case .image:
            guard let png = store.images.pngData(for: item.id) else { return false }
            pb.declareTypes([.png, .tiff], owner: nil); pb.setData(png, forType: .png)
            if let tiff = NSImage(data: png)?.tiffRepresentation { pb.setData(tiff, forType: .tiff) }
        case .file:
            if let url = item.fileURL { pb.writeObjects([url as NSURL]); pb.setString(url.path, forType: .string) }
            else { pb.setString(item.text, forType: .string) }
        }
        onPasteboardWrite?(pb.changeCount); return true
    }
}
