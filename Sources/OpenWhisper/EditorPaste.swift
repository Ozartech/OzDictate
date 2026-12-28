import AppKit
import ApplicationServices
import Carbon
import CoreGraphics

@MainActor
final class EditorPaste {
    enum Result: Equatable { case sent, focusChanged, unavailable }

    private static let marker = NSPasteboard.PasteboardType("com.ozartech.openwhisper.temporary-paste")
    private static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    private static let excludedTypes: Set<NSPasteboard.PasteboardType> = [
        transient, NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"),
        NSPasteboard.PasteboardType("com.apple.pasteboard.promised-file-url"),
        NSPasteboard.PasteboardType("com.apple.pasteboard.promised-file-content-type"),
    ]
    private static let snapshotLimit = 16 * 1024 * 1024

    private struct Lease {
        let items: [NSPasteboardItem]
        let changeCount: Int
        let token: Data
    }

    private let board: NSPasteboard
    private var lease: Lease?

    init(board: NSPasteboard = .general) { self.board = board }

    func send(_ text: String, to pid: pid_t, while focused: () -> Bool) async -> Result {
        guard text.rangeOfCharacter(from: .controlCharacters) == nil else { return .unavailable }
        let menuItem = Self.pasteMenuItem(for: pid)
        return await withTemporaryText(text, while: focused) {
            if let menuItem {
                let result = AXUIElementPerformAction(menuItem, kAXPressAction as CFString)
                switch result {
                case .success, .cannotComplete: return true
                case .actionUnsupported, .notImplemented, .invalidUIElement: break
                default: return false
                }
            }
            guard CGPreflightPostEventAccess(), let source = CGEventSource(stateID: .privateState),
                  let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
            else { return false }
            down.flags = .maskCommand
            up.flags = .maskCommand
            down.postToPid(pid)
            up.postToPid(pid)
            return true
        }
    }

    func withTemporaryText(_ text: String, while focused: () -> Bool, post: () -> Bool) async -> Result {
        guard lease == nil else { return .unavailable }
        if #available(macOS 15.4, *), board.accessBehavior == .alwaysDeny { return .unavailable }
        guard !Task.isCancelled, focused() else { return .focusChanged }
        let originalChangeCount = board.changeCount
        guard let items = snapshot() else { return .unavailable }

        let token = Data(UUID().uuidString.utf8)
        let payload = NSPasteboardItem()
        guard payload.setString(text, forType: .string), payload.setData(token, forType: Self.marker),
              payload.setData(Data(), forType: Self.transient),
              board.changeCount == originalChangeCount else { return .unavailable }
        guard !Task.isCancelled, focused() else { return .focusChanged }
        guard board.changeCount == originalChangeCount else { return .unavailable }
        let cleared = board.prepareForNewContents(with: .currentHostOnly)
        guard board.writeObjects([payload]) else {
            if board.changeCount == cleared, !items.isEmpty { _ = board.writeObjects(items) }
            return .unavailable
        }
        lease = Lease(items: items, changeCount: board.changeCount, token: token)
        defer { restoreClipboard(ownedBy: token) }

        guard !Task.isCancelled, focused() else { return .focusChanged }
        guard board.changeCount == lease?.changeCount, board.data(forType: Self.marker) == token
        else { return .unavailable }
        guard post() else { return .unavailable }
        // Electron can read the pasteboard asynchronously after accepting the command.
        try? await Task.sleep(for: .milliseconds(350))
        return .sent
    }

    private static func pasteMenuItem(for pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.08)
        guard let bar = attribute(kAXMenuBarAttribute, of: app), CFGetTypeID(bar) == AXUIElementGetTypeID()
        else { return nil }
        let menus = children(of: bar as! AXUIElement).flatMap { children(of: $0) }
        return menus.lazy.flatMap { children(of: $0) }.first { item in
            (attribute(kAXMenuItemCmdCharAttribute, of: item) as? String)?.lowercased() == "v"
                && (attribute(kAXMenuItemCmdModifiersAttribute, of: item) as? Int) == 0
                && (attribute(kAXEnabledAttribute, of: item) as? Bool) == true
        }
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        attribute(kAXChildrenAttribute, of: element) as? [AXUIElement] ?? []
    }

    private static func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &result) == .success else { return nil }
        return result
    }

    func restoreClipboard() {
        guard let lease else { return }
        self.lease = nil
        guard board.changeCount == lease.changeCount, board.data(forType: Self.marker) == lease.token else { return }
        board.prepareForNewContents(with: .currentHostOnly)
        if !lease.items.isEmpty { _ = board.writeObjects(lease.items) }
    }

    private func restoreClipboard(ownedBy token: Data) {
        if lease?.token == token { restoreClipboard() }
    }

    private func snapshot() -> [NSPasteboardItem]? {
        let types = board.types ?? []
        guard Self.excludedTypes.isDisjoint(with: types) else { return nil }
        guard let original = board.pasteboardItems else { return types.isEmpty ? [] : nil }
        var remaining = Self.snapshotLimit
        var result: [NSPasteboardItem] = []
        for item in original {
            guard !item.types.isEmpty, Self.excludedTypes.isDisjoint(with: item.types) else { return nil }
            let copy = NSPasteboardItem()
            for type in item.types {
                guard let bytes = item.data(forType: type), bytes.count <= remaining, copy.setData(bytes, forType: type)
                else { return nil }
                remaining -= bytes.count
            }
            result.append(copy)
        }
        return result
    }
}
