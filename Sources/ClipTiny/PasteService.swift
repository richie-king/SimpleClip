import AppKit
import ApplicationServices

enum FocusedElementTextStatus { case textInput, nonText, unavailable }

enum PasteService {
    private static let promptedKey = "AccessibilityPermissionPrompted"
    private static let nonTextRoles: Set<String> = [
        "AXButton", "AXCheckBox", "AXRadioButton", "AXMenuItem", "AXStaticText",
        "AXImage", "AXList", "AXTable", "AXOutline", "AXBrowser", "AXScrollArea",
        "AXToolbar", "AXWindow", "AXSheet", "AXDialog", "AXDesktop", "AXSplitGroup"
    ]

    static func accessibilityAutomationAllowed(defaults: UserDefaults) -> Bool {
        if AXIsProcessTrusted() { return true }
        guard !defaults.bool(forKey: promptedKey) else { return false }
        defaults.set(true, forKey: promptedKey)
        return AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    static func focusedElementTextStatus() -> FocusedElementTextStatus {
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let value = focused, CFGetTypeID(value) == AXUIElementGetTypeID() else { return .unavailable }
        let el = value as! AXUIElement
        var settable = DarwinBoolean(false)
        if AXUIElementIsAttributeSettable(el, kAXValueAttribute as CFString, &settable) == .success, settable.boolValue { return .textInput }
        var sel: CFTypeRef?, role: CFTypeRef?
        if AXUIElementCopyAttributeValue(el, kAXSelectedTextRangeAttribute as CFString, &sel) == .success { return .textInput }
        guard AXUIElementCopyAttributeValue(el, kAXRoleAttribute as CFString, &role) == .success, let name = role as? String else { return .unavailable }
        return [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(name) ? .textInput : (nonTextRoles.contains(name) ? .nonText : .unavailable)
    }

    static func pasteWhenCursorAvailable(attemptsLeft: Int) {
        let status = focusedElementTextStatus()
        if case .textInput = status { postPasteShortcut(); return }
        guard attemptsLeft > 1 else {
            if case .unavailable = status, NSWorkspace.shared.frontmostApplication?.processIdentifier != ProcessInfo.processInfo.processIdentifier { postPasteShortcut() }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { pasteWhenCursorAvailable(attemptsLeft: attemptsLeft - 1) }
    }

    static func postPasteShortcut() {
        guard let src = CGEventSource(stateID: .combinedSessionState),
              let down = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: false) else { return }
        down.flags = .maskCommand; up.flags = .maskCommand
        down.post(tap: .cgSessionEventTap); up.post(tap: .cgSessionEventTap)
    }

    static func formatPlainText(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var out = [UInt8](), newlines = 0
        out.reserveCapacity(trimmed.utf8.count)
        for b in trimmed.utf8 {
            if b == 10 { newlines += 1; if newlines <= 2 { out.append(b) } }
            else { newlines = 0; out.append(b) }
        }
        return String(decoding: out, as: UTF8.self)
    }
}
