import Foundation
import Testing
@testable import OpenWhisper

@MainActor
@Test func protectionUsesTheFocusedFieldWhenSecureInputIsSystemWide() {
    #expect(InsertionTarget.Protection.protectedField.blocksDictation(secureEventInput: false))
    #expect(InsertionTarget.Protection.protectedField.blocksDictation(secureEventInput: true))
    #expect(!InsertionTarget.Protection.editableField.blocksDictation(secureEventInput: true))
    #expect(InsertionTarget.Protection.unverified.blocksDictation(secureEventInput: true))
    #expect(!InsertionTarget.Protection.unverified.blocksDictation(secureEventInput: false))
}

@MainActor
@Test func anExposedCaretMustMatchWhenDeliveringDictation() {
    let original = InsertionTarget.Selection.range(CFRange(location: 4, length: 0))
    let moved = InsertionTarget.Selection.range(CFRange(location: 7, length: 0))
    #expect(original.allowsDelivery(to: original))
    #expect(!original.allowsDelivery(to: moved))
    #expect(!original.allowsDelivery(to: .unreported))
    #expect(!original.allowsDelivery(to: .multiple))
    #expect(original.hasMoved(to: moved))
    #expect(!original.hasMoved(to: .unreported))
}

@MainActor
@Test func unreportedCaretAllowsAnOptedInPasteButCannotAcknowledgeIt() {
    let start = InsertionTarget.Selection.unreported
    let range = InsertionTarget.Selection.range(CFRange(location: 4, length: 0))
    #expect(start.allowsDelivery(to: .unreported))
    #expect(start.allowsDelivery(to: range))
    #expect(!start.allowsDelivery(to: .multiple))
    #expect(!start.hasMoved(to: range))
}
