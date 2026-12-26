import AppKit
import ApplicationServices
import Carbon

@MainActor
struct InsertionTarget {
    enum Route {
        case copyOnly(CopyReason), secure, insert(InsertionTarget)
    }

    enum Delivery {
        case inserted, pasteSent, copyOnly(CopyReason)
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

    enum Protection: Equatable {
        case protectedField, editableField, unverified

        func blocksDictation(secureEventInput: Bool) -> Bool {
            self == .protectedField || (self == .unverified && secureEventInput)
        }
    }

    enum Selection {
        case range(CFRange), unreported, multiple

        func allowsDelivery(to current: Selection) -> Bool {
            switch (self, current) {
            case let (.range(original), .range(current)):
                original.location == current.location && original.length == current.length
            case (.unreported, .unreported), (.unreported, .range): true
            default: false
            }
        }

        func hasMoved(to current: Selection) -> Bool {
            switch (self, current) {
            case (.range, .range), (_, .multiple): !allowsDelivery(to: current)
            default: false
            }
        }
    }

    private enum Focus {
        case matched(AXUIElement, Selection), changed, unavailable
    }

    @MainActor
    private struct ActiveField {
        let pid: pid_t
        let window: AXUIElement?
        let candidates: [AXUIElement]

        func blocksDictation() -> Bool {
            let secureEventInput = IsSecureEventInputEnabled()
            let protection: Protection
            // Secure Event Input is system-wide. A background application can leave it enabled.
            if candidates.contains(where: { InsertionTarget.isProtected($0) }) {
                protection = .protectedField
            } else if secureEventInput, window != nil, candidates.contains(where: { InsertionTarget.isEditableTextField($0) }) {
                protection = .editableField
            } else {
                protection = .unverified
            }
            return protection.blocksDictation(secureEventInput: secureEventInput)
        }
    }

    private enum Method { case accessibility, paste }
    private static let codexBundle = "com.openai.codex"
    private static let pasteEditors: Set<String> = ["com.microsoft.VSCode", codexBundle]
    private static var preparedCodex: NSRunningApplication?

    let pid: pid_t
    private let field: AXUIElement
    private let window: AXUIElement
    private let selection: Selection
    private let method: Method

    static func probe(allowEditorPaste: Bool) -> Route {
        guard AXIsProcessTrusted() else {
            return IsSecureEventInputEnabled() ? .secure : .copyOnly(.accessibilityRequired)
        }
        if allowEditorPaste, let app = NSWorkspace.shared.frontmostApplication { prepareEditor(app) }
        guard let focus = frontmostField() else {
            return IsSecureEventInputEnabled() ? .secure : .copyOnly(.noEditableFocus)
        }
        guard !focus.blocksDictation() else { return .secure }
        guard let window = focus.window else { return .copyOnly(.focusUnverified) }

        let bundle = NSRunningApplication(processIdentifier: focus.pid)?.bundleIdentifier
        let compatibleApp = bundle.map { pasteEditors.contains($0) } ?? false
        var eligibleForPaste = false
        for field in focus.candidates {
            let selection = selection(in: field)
            if case .multiple = selection { return .copyOnly(.focusUnverified) }
            let pasteEligible = compatibleApp && isPasteEditor(field)
            eligibleForPaste = eligibleForPaste || pasteEligible
            let method: Method
            if pasteEligible, allowEditorPaste {
                method = .paste
            } else if case .range = selection, canWriteSelection(in: field) {
                method = .accessibility
            } else {
                continue
            }
            return .insert(Self(pid: focus.pid, field: field, window: window,
                                selection: selection, method: method))
        }
        if eligibleForPaste, !allowEditorPaste {
            return .copyOnly(.editorPasteOff)
        }
        return .copyOnly(focus.candidates.contains(where: isTextEditor) ? .unsupportedEditor : .noEditableFocus)
    }

    static func prepareEditor(_ app: NSRunningApplication) {
        guard app.bundleIdentifier == codexBundle, AXIsProcessTrusted(),
              preparedCodex?.processIdentifier != app.processIdentifier || preparedCodex?.isTerminated == true
        else { return }
        // Ask Electron to expose the editor to assistive apps before the hotkey is pressed.
        let target = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(target, 0.08)
        if AXUIElementSetAttributeValue(target, "AXManualAccessibility" as CFString, kCFBooleanTrue) == .success {
            preparedCodex = app
        }
    }

    static func secureInputIsActive() -> Bool {
        guard AXIsProcessTrusted(), let focus = frontmostField() else { return IsSecureEventInputEnabled() }
        return focus.blocksDictation()
    }

    // A temporarily unavailable AX response is rechecked at delivery. Only a
    // positively observed focus or caret change invalidates the target early.
    func focusHasChanged() -> Bool {
        switch checkFocus() {
        case .changed: true
        case .matched(_, let current): selection.hasMoved(to: current)
        case .unavailable: false
        }
    }

    func insert(_ text: String, using editorPaste: EditorPaste) async -> Delivery {
        guard AXIsProcessTrusted() else { return .copyOnly(.accessibilityRequired) }
        let focused: AXUIElement
        switch checkFocus() {
        case .matched(let field, let current):
            guard selection.allowsDelivery(to: current) else { return .copyOnly(.focusUnverified) }
            focused = field
        case .changed: return .copyOnly(.destinationChanged)
        case .unavailable: return .copyOnly(.focusUnverified)
        }
        if method == .paste {
            var beforePaste = selection
            let result = await editorPaste.send(text, to: pid) {
                guard case .matched(let field, let current) = checkFocus(), selection.allowsDelivery(to: current),
                      Self.isPasteEditor(field), stillFrontmost else { return false }
                beforePaste = current
                return true
            }
            switch result {
            case .focusChanged: return .copyOnly(.destinationChanged)
            case .unavailable: return .copyOnly(.pasteUnavailable)
            case .sent:
                // Key events have no delivery acknowledgement. A changed selection
                // in the same editor is observable evidence the paste took effect.
                guard case .matched(_, let current) = checkFocus(), beforePaste.hasMoved(to: current) else {
                    return .pasteSent
                }
                return .inserted
            }
        }
        guard Self.canWriteSelection(in: focused) else { return .copyOnly(.unsupportedEditor) }
        guard stillFrontmost else { return .copyOnly(.destinationChanged) }
        let result = AXUIElementSetAttributeValue(focused, kAXSelectedTextAttribute as CFString, text as CFString)
        if result == .success { return .inserted }
        return .copyOnly(result == .cannotComplete || result == .failure ? .writeUnconfirmed : .unsupportedEditor)
    }

    private func checkFocus() -> Focus {
        guard AXIsProcessTrusted() else { return .unavailable }
        if let frontmost = NSWorkspace.shared.frontmostApplication, frontmost.processIdentifier != pid { return .changed }
        guard let focus = Self.frontmostField(), let currentWindow = focus.window else { return .unavailable }
        guard pid == focus.pid, CFEqual(window, currentWindow), !focus.blocksDictation(),
              let candidate = focus.candidates.first(where: { CFEqual($0, field) }) else { return .changed }
        return .matched(candidate, Self.selection(in: candidate))
    }

    private var stillFrontmost: Bool {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
    }

    private static func isEditableTextField(_ field: AXUIElement) -> Bool {
        guard isTextEditor(field), value(kAXEnabledAttribute, in: field) as? Bool != false else { return false }
        if let editable = value("AXEditable", in: field) as? Bool { return editable }
        return canSet(kAXValueAttribute, in: field) || canSet(kAXSelectedTextAttribute, in: field)
    }

    private static func isPasteEditor(_ field: AXUIElement) -> Bool {
        if isEditableTextField(field) { return true }
        // Chromium contenteditable controls can expose the editable root on a focused descendant.
        guard value(kAXEnabledAttribute, in: field) as? Bool != false,
              value("AXEditable", in: field) as? Bool != false,
              let root = element("AXEditableAncestor", in: field), !isProtected(root) else { return false }
        return value(kAXEnabledAttribute, in: root) as? Bool != false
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

    private static func frontmostField() -> ActiveField? {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier, pid != getpid()
        else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.08)
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.08)
        // Prefer the live system focus. If it names another process, focus is in transition.
        guard let field = element(kAXFocusedUIElementAttribute, in: system)
                ?? element(kAXFocusedUIElementAttribute, in: app), belongs(field, to: pid) else { return nil }
        let activeWindow = element(kAXFocusedWindowAttribute, in: app)
        let fieldWindow = element(kAXWindowAttribute, in: field)
        if let activeWindow, let fieldWindow, !CFEqual(activeWindow, fieldWindow) { return nil }
        let window = activeWindow ?? fieldWindow
        let candidates = editors(around: field).filter { candidate in
            guard belongs(candidate, to: pid) else { return false }
            guard let window, let candidateWindow = element(kAXWindowAttribute, in: candidate) else { return true }
            return CFEqual(window, candidateWindow)
        }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return nil }
        return ActiveField(pid: pid, window: window, candidates: candidates)
    }

    private static func belongs(_ element: AXUIElement, to pid: pid_t) -> Bool {
        var owner: pid_t = 0
        return AXUIElementGetPid(element, &owner) == .success && owner == pid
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

    private static func selection(in field: AXUIElement) -> Selection {
        if let parts = value(kAXSelectedTextRangesAttribute, in: field) as? [CFTypeRef], !parts.isEmpty {
            if parts.count != 1 { return .multiple }
            if let selection = range(from: parts[0]) { return .range(selection) }
        }
        if let selection = value(kAXSelectedTextRangeAttribute, in: field).flatMap(range(from:)) {
            return .range(selection)
        }
        return .unreported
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
