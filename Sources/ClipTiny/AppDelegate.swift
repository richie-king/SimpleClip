import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store: HistoryStore
    private let defaults: UserDefaults

    override convenience init() {
        self.init(store: HistoryStore(), defaults: .standard)
    }

    init(store: HistoryStore, defaults: UserDefaults) {
        self.store = store
        self.defaults = defaults
        super.init()
    }

    private var monitor: ClipboardMonitor!
    private var hotKey: GlobalHotKey!
    private var historyWindow: HistoryWindowController!
    private var statusItem: NSStatusItem!

    private let blacklistMenu = NSMenu()
    private var launchAtLoginItem: NSMenuItem!
    private var clearHistoryItem: NSMenuItem!
    private var maximumCountMenu: NSMenu!
    private var positionMenu: NSMenu!
    private var lastObservedExternalApp: NSRunningApplication?
    private var workspaceObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        lastObservedExternalApp = currentExternalApp()
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
            self?.lastObservedExternalApp = app
        }

        historyWindow = HistoryWindowController(store: store, defaults: defaults)
        monitor = ClipboardMonitor(store: store, defaults: defaults)
        historyWindow.onPasteboardWrite = { [weak self] changeCount in
            self?.monitor.acknowledgeOwnWrite(changeCount: changeCount)
        }
        hotKey = GlobalHotKey { [weak self] in
            self?.historyWindow.toggle()
        }
        monitor.start()
        configureStatusItem()
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
        }
        monitor.stop()
        store.flushSync()
    }

    private func currentExternalApp() -> NSRunningApplication? {
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.bundleIdentifier != Bundle.main.bundleIdentifier else {
            return lastObservedExternalApp
        }
        return front
    }

    private func configureStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(
            systemSymbolName: "clipboard",
            accessibilityDescription: "ClipTiny"
        )

        let menu = NSMenu()
        menu.delegate = self

        let open = NSMenuItem(
            title: "打开剪贴板历史",
            action: #selector(openHistory),
            keyEquivalent: "V"
        )
        open.keyEquivalentModifierMask = [.command, .shift]
        open.image = NSImage(systemSymbolName: "macwindow", accessibilityDescription: nil)
        open.target = self
        menu.addItem(open)
        menu.addItem(.separator())

        // 1. 保留条目数
        let maximumCount = NSMenuItem(title: "保留条目数", action: nil, keyEquivalent: "")
        maximumCount.image = NSImage(systemSymbolName: "tray.full", accessibilityDescription: nil)
        maximumCountMenu = NSMenu()
        for count in HistoryStore.availableMaximumCounts {
            let item = NSMenuItem(
                title: "\(count) 条",
                action: #selector(setMaximumCount(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.tag = count
            maximumCountMenu.addItem(item)
        }
        maximumCount.submenu = maximumCountMenu
        menu.addItem(maximumCount)

        // 2. 窗口弹出位置偏好
        let positionItem = NSMenuItem(title: "窗口弹出位置", action: nil, keyEquivalent: "")
        positionItem.image = NSImage(systemSymbolName: "uiwindow.split.2x1", accessibilityDescription: nil)
        positionMenu = NSMenu()
        let modes: [(WindowPositionMode, String)] = [
            (.centerAndRemember, "居中 / 记忆位置"),
            (.followMouse, "跟随鼠标指针"),
            (.followFocusedElement, "跟随输入光标")
        ]
        for (mode, label) in modes {
            let item = NSMenuItem(
                title: label,
                action: #selector(setWindowPositionMode(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = mode.rawValue
            positionMenu.addItem(item)
        }
        positionItem.submenu = positionMenu
        menu.addItem(positionItem)

        // 3. 应用黑名单设置
        let blacklistMenuItem = NSMenuItem(title: "排除应用", action: nil, keyEquivalent: "")
        blacklistMenuItem.image = NSImage(systemSymbolName: "eye.slash", accessibilityDescription: nil)
        blacklistMenuItem.submenu = blacklistMenu
        menu.addItem(blacklistMenuItem)

        // 4. 开机自启动能力 (SMAppService)
        launchAtLoginItem = NSMenuItem(
            title: "开机启动",
            action: #selector(toggleLaunchAtLogin(_:)),
            keyEquivalent: ""
        )
        launchAtLoginItem.image = NSImage(systemSymbolName: "power", accessibilityDescription: nil)
        launchAtLoginItem.target = self
        menu.addItem(launchAtLoginItem)

        menu.addItem(.separator())

        clearHistoryItem = NSMenuItem(
            title: "清空历史",
            action: #selector(clearHistory),
            keyEquivalent: ""
        )
        clearHistoryItem.image = NSImage(systemSymbolName: "trash", accessibilityDescription: nil)
        clearHistoryItem.target = self
        menu.addItem(clearHistoryItem)

        menu.addItem(.separator())

        let quit = NSMenuItem(
            title: "退出 ClipTiny",
            action: #selector(quit),
            keyEquivalent: "q"
        )
        quit.target = self
        menu.addItem(quit)
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        maximumCountMenu.items.forEach {
            $0.state = $0.tag == store.maximumCount ? .on : .off
        }

        let currentMode = defaults.string(forKey: "WindowPositionMode")
            ?? WindowPositionMode.centerAndRemember.rawValue
        positionMenu.items.forEach {
            $0.state = ($0.representedObject as? String) == currentMode ? .on : .off
        }

        launchAtLoginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off

        let count = store.items.count
        clearHistoryItem.title = count > 0 ? "清空历史（\(count) 条）" : "清空历史"
        clearHistoryItem.isEnabled = count > 0

        rebuildBlacklistMenu()
    }

    private func rebuildBlacklistMenu() {
        blacklistMenu.removeAllItems()
        let blacklist = defaults.stringArray(forKey: ClipboardMonitor.blacklistDefaultsKey) ?? []

        if let targetApp = currentExternalApp(), let bundleId = targetApp.bundleIdentifier {
            let appName = targetApp.localizedName ?? bundleId
            let alreadyExcluded = blacklist.contains(bundleId)
            let excludeItem = NSMenuItem(
                title: alreadyExcluded ? "已排除：\(appName)" : "排除「\(appName)」",
                action: alreadyExcluded ? nil : #selector(excludeTargetApp(_:)),
                keyEquivalent: ""
            )
            excludeItem.target = self
            excludeItem.representedObject = bundleId
            excludeItem.isEnabled = !alreadyExcluded
            if let icon = targetApp.icon?.copy() as? NSImage {
                icon.size = NSSize(width: 16, height: 16)
                excludeItem.image = icon
            }
            blacklistMenu.addItem(excludeItem)
        } else {
            let emptyApp = NSMenuItem(title: "未检测到前台应用", action: nil, keyEquivalent: "")
            emptyApp.isEnabled = false
            blacklistMenu.addItem(emptyApp)
        }

        if !blacklist.isEmpty {
            blacklistMenu.addItem(.separator())
            let header = NSMenuItem(title: "点击移除已排除应用：", action: nil, keyEquivalent: "")
            header.isEnabled = false
            blacklistMenu.addItem(header)

            for bundleId in blacklist {
                let item = NSMenuItem(
                    title: appDisplayName(for: bundleId),
                    action: #selector(removeExcludedApp(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = bundleId
                item.state = .on
                if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
                    let icon = NSWorkspace.shared.icon(forFile: appURL.path)
                    icon.size = NSSize(width: 16, height: 16)
                    item.image = icon
                }
                blacklistMenu.addItem(item)
            }

            blacklistMenu.addItem(.separator())
            let clearAll = NSMenuItem(
                title: "清空全部已排除应用",
                action: #selector(clearBlacklistApps),
                keyEquivalent: ""
            )
            clearAll.target = self
            blacklistMenu.addItem(clearAll)
        }
    }

    private func appDisplayName(for bundleIdentifier: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            return bundleIdentifier
        }
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    @objc private func openHistory() {
        historyWindow.show()
    }

    @objc private func clearHistory() {
        store.clear()
    }

    @objc private func setMaximumCount(_ sender: NSMenuItem) {
        store.setMaximumCount(sender.tag)
    }

    @objc private func setWindowPositionMode(_ sender: NSMenuItem) {
        guard let mode = sender.representedObject as? String else { return }
        defaults.set(mode, forKey: "WindowPositionMode")
    }

    @objc private func excludeTargetApp(_ sender: NSMenuItem) {
        guard let bundleId = sender.representedObject as? String else { return }
        var blacklist = defaults.stringArray(forKey: ClipboardMonitor.blacklistDefaultsKey) ?? []
        if !blacklist.contains(bundleId) {
            blacklist.append(bundleId)
            defaults.set(blacklist, forKey: ClipboardMonitor.blacklistDefaultsKey)
        }
    }

    @objc private func removeExcludedApp(_ sender: NSMenuItem) {
        guard let bundleId = sender.representedObject as? String else { return }
        var blacklist = defaults.stringArray(forKey: ClipboardMonitor.blacklistDefaultsKey) ?? []
        blacklist.removeAll { $0 == bundleId }
        if blacklist.isEmpty {
            defaults.removeObject(forKey: ClipboardMonitor.blacklistDefaultsKey)
        } else {
            defaults.set(blacklist, forKey: ClipboardMonitor.blacklistDefaultsKey)
        }
    }

    @objc private func clearBlacklistApps() {
        defaults.removeObject(forKey: ClipboardMonitor.blacklistDefaultsKey)
    }

    @objc private func toggleLaunchAtLogin(_ sender: NSMenuItem) {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            NSLog("ClipTiny 切换开机启动状态失败：%@", error.localizedDescription)
        }
    }

    @objc private func quit() {
        store.flushSync()
        NSApp.terminate(nil)
    }
}
