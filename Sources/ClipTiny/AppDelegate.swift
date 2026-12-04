import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store: HistoryStore, defaults: UserDefaults
    private var monitor: ClipboardMonitor!, hotKey: GlobalHotKey!, historyWindow: HistoryWindowController!, statusItem: NSStatusItem!
    private let blacklistMenu = NSMenu(), maximumCountMenu = NSMenu(), positionMenu = NSMenu()
    private var launchAtLoginItem: NSMenuItem!, clearHistoryItem: NSMenuItem!
    private var lastExternalApp: NSRunningApplication?, workspaceObserver: NSObjectProtocol?

    override convenience init() { self.init(store: HistoryStore(), defaults: .standard) }
    init(store: HistoryStore, defaults: UserDefaults) { self.store = store; self.defaults = defaults; super.init() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        lastExternalApp = currentExternalApp()
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
               app.bundleIdentifier != Bundle.main.bundleIdentifier { self?.lastExternalApp = app }
        }
        historyWindow = HistoryWindowController(store: store, defaults: defaults)
        monitor = ClipboardMonitor(store: store, defaults: defaults)
        historyWindow.onPasteboardWrite = { [weak self] in self?.monitor.acknowledgeOwnWrite(changeCount: $0) }
        hotKey = GlobalHotKey { [weak self] in self?.historyWindow.toggle() }
        monitor.start()
        configureStatusItem()
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let workspaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver) }
        monitor.stop(); store.flushSync()
    }

    private func currentExternalApp() -> NSRunningApplication? {
        guard let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier != Bundle.main.bundleIdentifier else { return lastExternalApp }
        return front
    }

    private func makeItem(_ title: String, symbol: String? = nil, action: Selector? = nil, key: String = "", mods: NSEvent.ModifierFlags? = nil, submenu: NSMenu? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        if let mods { item.keyEquivalentModifierMask = mods }
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        if action != nil { item.target = self }
        item.submenu = submenu
        return item
    }

    private func configureStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "clipboard", accessibilityDescription: "ClipTiny")
        let menu = NSMenu(); menu.delegate = self
        for count in HistoryStore.availableMaximumCounts {
            let item = makeItem("\(count) 条", action: #selector(setMaximumCount(_:))); item.tag = count; maximumCountMenu.addItem(item)
        }
        for (mode, label) in [(WindowPositionMode.centerAndRemember, "居中 / 记忆位置"), (.followMouse, "跟随鼠标指针"), (.followFocusedElement, "跟随输入光标")] {
            let item = makeItem(label, action: #selector(setWindowPositionMode(_:))); item.representedObject = mode.rawValue; positionMenu.addItem(item)
        }
        launchAtLoginItem = makeItem("开机启动", symbol: "power", action: #selector(toggleLaunchAtLogin(_:)))
        clearHistoryItem = makeItem("清空历史", symbol: "trash", action: #selector(clearHistory))
        [
            makeItem("打开剪贴板历史", symbol: "macwindow", action: #selector(openHistory), key: "V", mods: [.command, .shift]), .separator(),
            makeItem("保留条目数", symbol: "tray.full", submenu: maximumCountMenu),
            makeItem("窗口弹出位置", symbol: "uiwindow.split.2x1", submenu: positionMenu),
            makeItem("排除应用", symbol: "eye.slash", submenu: blacklistMenu),
            launchAtLoginItem!, .separator(), clearHistoryItem!, .separator(),
            makeItem("退出 ClipTiny", action: #selector(quit), key: "q")
        ].forEach(menu.addItem)
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        maximumCountMenu.items.forEach { $0.state = $0.tag == store.maximumCount ? .on : .off }
        let mode = defaults.string(forKey: "WindowPositionMode") ?? WindowPositionMode.centerAndRemember.rawValue
        positionMenu.items.forEach { $0.state = ($0.representedObject as? String) == mode ? .on : .off }
        launchAtLoginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        let count = store.items.count
        clearHistoryItem.title = count > 0 ? "清空历史（\(count) 条）" : "清空历史"
        clearHistoryItem.isEnabled = count > 0
        rebuildBlacklistMenu()
    }

    private func rebuildBlacklistMenu() {
        blacklistMenu.removeAllItems()
        let blacklist = defaults.stringArray(forKey: ClipboardMonitor.blacklistDefaultsKey) ?? []
        if let app = currentExternalApp(), let bid = app.bundleIdentifier {
            let name = app.localizedName ?? bid, excluded = blacklist.contains(bid)
            let item = makeItem(excluded ? "已排除：\(name)" : "排除「\(name)」", action: excluded ? nil : #selector(excludeTargetApp(_:)))
            item.representedObject = bid; item.isEnabled = !excluded
            if let icon = app.icon?.copy() as? NSImage { icon.size = NSSize(width: 16, height: 16); item.image = icon }
            blacklistMenu.addItem(item)
        } else {
            let empty = makeItem("未检测到前台应用"); empty.isEnabled = false; blacklistMenu.addItem(empty)
        }
        guard !blacklist.isEmpty else { return }
        blacklistMenu.addItem(.separator())
        let header = makeItem("点击移除已排除应用："); header.isEnabled = false; blacklistMenu.addItem(header)
        for bid in blacklist {
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid)
            let name = url.map { FileManager.default.displayName(atPath: $0.path) }.map { $0.hasSuffix(".app") ? String($0.dropLast(4)) : $0 } ?? bid
            let item = makeItem(name, action: #selector(removeExcludedApp(_:))); item.representedObject = bid; item.state = .on
            if let url { let icon = NSWorkspace.shared.icon(forFile: url.path); icon.size = NSSize(width: 16, height: 16); item.image = icon }
            blacklistMenu.addItem(item)
        }
        blacklistMenu.addItem(.separator())
        blacklistMenu.addItem(makeItem("清空全部已排除应用", action: #selector(clearBlacklistApps)))
    }

    @objc private func openHistory() { historyWindow.show() }
    @objc private func clearHistory() { store.clear() }
    @objc private func setMaximumCount(_ sender: NSMenuItem) { store.setMaximumCount(sender.tag) }
    @objc private func setWindowPositionMode(_ sender: NSMenuItem) { if let m = sender.representedObject as? String { defaults.set(m, forKey: "WindowPositionMode") } }
    @objc private func excludeTargetApp(_ sender: NSMenuItem) {
        guard let bid = sender.representedObject as? String else { return }
        var list = defaults.stringArray(forKey: ClipboardMonitor.blacklistDefaultsKey) ?? []
        if !list.contains(bid) { list.append(bid); defaults.set(list, forKey: ClipboardMonitor.blacklistDefaultsKey) }
    }
    @objc private func removeExcludedApp(_ sender: NSMenuItem) {
        guard let bid = sender.representedObject as? String else { return }
        var list = defaults.stringArray(forKey: ClipboardMonitor.blacklistDefaultsKey) ?? []
        list.removeAll { $0 == bid }
        list.isEmpty ? defaults.removeObject(forKey: ClipboardMonitor.blacklistDefaultsKey) : defaults.set(list, forKey: ClipboardMonitor.blacklistDefaultsKey)
    }
    @objc private func clearBlacklistApps() { defaults.removeObject(forKey: ClipboardMonitor.blacklistDefaultsKey) }
    @objc private func toggleLaunchAtLogin(_ sender: NSMenuItem) {
        do { SMAppService.mainApp.status == .enabled ? try SMAppService.mainApp.unregister() : try SMAppService.mainApp.register() }
        catch { NSLog("ClipTiny 切换开机启动状态失败：%@", error.localizedDescription) }
    }
    @objc private func quit() { store.flushSync(); NSApp.terminate(nil) }
}
