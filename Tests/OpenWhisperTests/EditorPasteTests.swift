import AppKit
import Testing
@testable import OpenWhisper

@MainActor
@Test func temporaryPasteRestoresClipboardItemsAndRepresentations() async throws {
    let board = NSPasteboard(name: .init(UUID().uuidString))
    defer { board.releaseGlobally() }
    let first = NSPasteboardItem()
    let alternate = NSPasteboard.PasteboardType("org.openwhisper.test-format")
    let alternateBytes = Data([1, 2, 3])
    #expect(first.setString("Clipboard before", forType: .string))
    #expect(first.setData(alternateBytes, forType: alternate))
    let second = NSPasteboardItem()
    #expect(second.setString("Second item", forType: .string))
    #expect(board.writeObjects([first, second]))

    let paste = EditorPaste(board: board)
    let result = await paste.withTemporaryText("Dictated text", while: { true }) {
        #expect(board.string(forType: .string) == "Dictated text")
        return true
    }
    #expect(result == .sent)
    let restored = try #require(board.pasteboardItems)
    #expect(restored.map { $0.string(forType: .string) } == ["Clipboard before", "Second item"])
    #expect(restored.first?.data(forType: alternate) == alternateBytes)
}

@MainActor
@Test func temporaryPasteDoesNotOverwriteANewerClipboardCopy() async {
    let board = NSPasteboard(name: .init(UUID().uuidString))
    defer { board.releaseGlobally() }
    #expect(board.setString("Before", forType: .string))
    let paste = EditorPaste(board: board)

    _ = await paste.withTemporaryText("Dictated text", while: { true }) {
        board.clearContents()
        #expect(board.setString("Copied during paste", forType: .string))
        return true
    }
    #expect(board.string(forType: .string) == "Copied during paste")
}

@MainActor
@Test func movingFocusBeforePastePreventsPostingAndRestoresClipboard() async {
    let board = NSPasteboard(name: .init(UUID().uuidString))
    defer { board.releaseGlobally() }
    #expect(board.setString("Before focus moved", forType: .string))
    let paste = EditorPaste(board: board)

    let result = await paste.withTemporaryText("Dictated text", while: {
        // Simulate losing focus after staging the text and before posting.
        board.string(forType: .string) != "Dictated text"
    }, post: {
        Issue.record("Paste was posted after focus moved")
        return true
    })
    #expect(result == .focusChanged)
    #expect(board.string(forType: .string) == "Before focus moved")
}

@MainActor
@Test func rejectedPasteRestoresClipboard() async {
    let board = NSPasteboard(name: .init(UUID().uuidString))
    defer { board.releaseGlobally() }
    #expect(board.setString("Before", forType: .string))
    let paste = EditorPaste(board: board)
    let result = await paste.withTemporaryText("Dictated text", while: { true }, post: { false })
    #expect(result == .unavailable)
    #expect(board.string(forType: .string) == "Before")
}
