import AppKit
import ApplicationServices
import Carbon

@MainActor
struct InsertionTarget {
    enum Route {
        case copyOnly(CopyReason), secure, insert(InsertionTarget)
    }

    enum CopyReason {
        case requested, accessibilityRequired, noEditableFocus, unsupportedEditor, destinationChanged, writeUnconfirmed
        case focusUnverified, editorPasteOff, pasteUnavailable

        var detail: String? {
            switch self {
            case .requested: "Copy mode was selected. Start with your shortcut or the floating indicator to insert into an editor."
            case .accessibilityRequired: "Enable Accessibility in Dictation Settings to insert into other apps."
            case .noEditableFocus: "Focus a text field before starting dictation to insert there."
            case .unsupportedEditor: "This editor did not expose a writable text selection to macOS."
            case .destinationChanged: "The editor or cursor changed during dictation."
            case .focusUnverified: "Could not verify that the editor and cursor were still in the same place."
            case .writeUnconfirmed: "Check the editor before copying. macOS could not confirm insertion."
            case .editorPasteOff: "Enable Paste into VS Code and Codex in Dictation Settings to insert into this editor."
            case .pasteUnavailable: "Couldn’t safely use the clipboard for this editor."
            }
        }
    }

    private enum Focus {
        case matched(AXUIElement, CFRange), changed, unavailable
    }

    private enum Method { case accessibility, paste }
    private static let pasteEditors: Set<String> = ["com.microsoft.VSCode", "com.openai.codex"]

    let pid: pid_t
    private let focusAnchor: AXUIElement
    private let field: AXUIElement
    private let window: AXUIElement
    private let selection: CFRange
    private let method: Method

    static func probe(allowEditorPaste: Bool) -> Route {
        guard !IsSecureEventInputEnabled() else { return .secure }
        guard AXIsProcessTrusted() else { return .copyOnly(.accessibilityRequired) }
        guard let (pid, app, focused) = frontmostField() else { return .copyOnly(.noEditableFocus) }

        let candidates = editors(around: focused)
        guard !candidates.contains(where: isProtected) else { return .secure }
        let bundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
        let compatibleApp = bundle.map { pasteEditors.contains($0) } ?? false
        var eligibleForPaste = false
        for field in candidates {
            guard let selection = selectedRange(in: field),
                  let window = window(of: field, in: app) else { continue }
            let pasteEligible = compatibleApp && canPaste(into: field)
            eligibleForPaste = eligibleForPaste || pasteEligible
            let method: Method
            if pasteEligible, allowEditorPaste {
                method = .paste
            } else if canWriteSelection(in: field) {
                method = .accessibility
            } else {
                continue
            }
            return .insert(Self(pid: pid, focusAnchor: focused, field: field, window: window,
                                selection: selection, method: method))
        }
        if eligibleForPaste, !allowEditorPaste {
            return .copyOnly(.editorPasteOff)
        }
        return .copyOnly(candidates.contains(where: isTextEditor) ? .unsupportedEditor : .noEditableFocus)
    }

    static func secureInputIsActive() -> Bool {
        if IsSecureEventInputEnabled() { return true }
        guard AXIsProcessTrusted(), let (_, _, field) = frontmostField() else { return false }
        return editors(around: field).contains(where: isProtected)
    }

    // A temporarily unavailable AX response is rechecked at delivery. Only a
    // positively observed focus or caret change invalidates the target early.
    func focusHasChanged() -> Bool {
        switch checkFocus() {
        case .changed: true
        case .matched(_, let current): !holdsSelection(current)
        case .unavailable: false
        }
    }

    func insert(_ text: String, using editorPaste: EditorPaste) async -> CopyReason? {
        guard AXIsProcessTrusted() else { return .accessibilityRequired }
        let focused: AXUIElement
        switch checkFocus() {
        case .matched(let field, let current):
            guard holdsSelection(current) else { return .destinationChanged }
            focused = field
        case .changed: return .destinationChanged
        case .unavailable: return .focusUnverified
        }
        if method == .paste {
            let result = await editorPaste.send(text, to: pid) {
                guard case .matched(let field, let current) = checkFocus() else { return false }
                return holdsSelection(current) && Self.canPaste(into: field) && stillFrontmost
            }
            switch result {
            case .focusChanged: return .destinationChanged
            case .unavailable: return .pasteUnavailable
            case .sent:
                // Key events have no delivery acknowledgement. A changed selection
                // in the same editor is observable evidence the paste took effect.
                guard case .matched(_, let current) = checkFocus(), !holdsSelection(current) else {
                    return .writeUnconfirmed
                }
                return nil
            }
        }
        guard Self.canWriteSelection(in: focused) else { return .unsupportedEditor }
        guard stillFrontmost else { return .destinationChanged }
        let result = AXUIElementSetAttributeValue(focused, kAXSelectedTextAttribute as CFString, text as CFString)
        if result == .success { return nil }
        return result == .cannotComplete || result == .failure ? .writeUnconfirmed : .unsupportedEditor
    }

    private func checkFocus() -> Focus {
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled() else { return .unavailable }
        if let frontmost = NSWorkspace.shared.frontmostApplication, frontmost.processIdentifier != pid { return .changed }
        guard let (pid, app, focused) = Self.frontmostField() else { return .unavailable }
        guard self.pid == pid, CFEqual(focused, focusAnchor) else { return .changed }
        let candidates = Self.editors(around: focused)
        guard !candidates.contains(where: Self.isProtected) else { return .changed }
        guard let candidate = candidates.first(where: { CFEqual($0, field) }),
              let currentWindow = Self.window(of: candidate, in: app), let current = Self.selectedRange(in: candidate)
        else { return .unavailable }
        guard CFEqual(window, currentWindow) else { return .changed }
        return .matched(candidate, current)
    }

    private var stillFrontmost: Bool {
        !IsSecureEventInputEnabled() && NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
    }

    private func holdsSelection(_ current: CFRange) -> Bool {
        selection.location == current.location && selection.length == current.length
    }

    private static func canPaste(into field: AXUIElement) -> Bool {
        guard isTextEditor(field), value(kAXEnabledAttribute, in: field) as? Bool != false else { return false }
        return value("AXEditable", in: field) as? Bool == true || canSet(kAXValueAttribute, in: field)
    }

    private static func canWriteSelection(in field: AXUIElement) -> Bool {
        guard value(kAXEnabledAttribute, in: field) as? Bool != false else { return false }
        return canSet(kAXSelectedTextAttribute, in: field)
    }

    private static func canSet(_ attribute: String, in field: AXUIElement) -> Bool {
        var writable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(field, attribute as CFString, &writable) == .success
            && writable.boolValue
    }

    private static func isProtected(_ field: AXUIElement) -> Bool {
        value(kAXSubroleAttribute, in: field) as? String == kAXSecureTextFieldSubrole
            || value(kAXRoleAttribute, in: field) as? String == kAXSecureTextFieldSubrole
            || (value("AXProtectedContent", in: field) as? Bool == true)
    }

    private static func frontmostField() -> (pid_t, AXUIElement, AXUIElement)? {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier, pid != getpid()
        else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.08)
        if let field = element(kAXFocusedUIElementAttribute, in: app) { return (pid, app, field) }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.08)
        guard let field = element(kAXFocusedUIElementAttribute, in: system) else { return nil }
        var fieldPID: pid_t = 0
        guard AXUIElementGetPid(field, &fieldPID) == .success, fieldPID == pid else { return nil }
        return (pid, app, field)
    }

    private static func window(of field: AXUIElement, in app: AXUIElement) -> AXUIElement? {
        element(kAXWindowAttribute, in: field) ?? element(kAXFocusedWindowAttribute, in: app)
    }

    private static func editors(around focused: AXUIElement) -> [AXUIElement] {
        var result = [focused]
        if let child = element(kAXFocusedUIElementAttribute, in: focused), !CFEqual(child, focused) {
            result.insert(child, at: 0)
        }
        if let parent = element(kAXParentAttribute, in: focused), isTextEditor(parent) || isProtected(parent) {
            result.append(parent)
        }
        return result
    }

    private static func isTextEditor(_ field: AXUIElement) -> Bool {
        guard let role = value(kAXRoleAttribute, in: field) as? String else { return false }
        return role == kAXTextFieldRole || role == kAXTextAreaRole
    }

    private static func selectedRange(in field: AXUIElement) -> CFRange? {
        if let parts = value(kAXSelectedTextRangesAttribute, in: field) as? [CFTypeRef], !parts.isEmpty {
            return parts.count == 1 ? range(from: parts[0]) : nil
        }
        return value(kAXSelectedTextRangeAttribute, in: field).flatMap(range(from:))
    }

    private static func range(from result: CFTypeRef) -> CFRange? {
        guard CFGetTypeID(result) == AXValueGetTypeID() else { return nil }
        let axValue = result as! AXValue
        var selection = CFRange()
        guard AXValueGetValue(axValue, .cfRange, &selection), selection.location >= 0, selection.length >= 0 else {
            return nil
        }
        return selection
    }

    private static func element(_ attribute: String, in parent: AXUIElement) -> AXUIElement? {
        guard let result = value(attribute, in: parent), CFGetTypeID(result) == AXUIElementGetTypeID() else {
            return nil
        }
        return (result as! AXUIElement)
    }

    private static func value(_ attribute: String, in element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
    }
}
