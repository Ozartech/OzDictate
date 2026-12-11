import AppKit
import SwiftUI
import WhisperCore

@MainActor
final class HistoryModel: ObservableObject {
    @Published var saving: HistorySaving {
        didSet { UserDefaults.standard.set(saving.rawValue, forKey: "historySaving") }
    }
    @Published private(set) var entries: [HistoryEntry] = []
    @Published private(set) var message = ""
    private let store = DictationHistory()

    init() {
        saving = UserDefaults.standard.string(forKey: "historySaving").flatMap(HistorySaving.init(rawValue:)) ?? .off
    }

    func refresh() async {
        do {
            entries = try await store.entries()
            message = ""
        } catch {
            message = "History couldn’t be opened."
        }
    }

    func save(id: UUID, date: Date, transcript: String, isPartial: Bool, audio: DictationAudio?) async {
        guard saving != .off else { return }
        do {
            let requestedAudio = saving == .recordings ? audio : nil
            entries = try await store.save(id: id, date: date, transcript: transcript,
                                           isPartial: isPartial, audio: requestedAudio)
            message = requestedAudio != nil && entries.first(where: { $0.id == id })?.audioDuration == nil
                ? "The transcript was saved. Audio couldn’t be saved." : ""
        } catch {
            message = "This dictation couldn’t be saved to History."
        }
    }

    func delete(_ id: UUID) async {
        do {
            try await store.remove(id)
            await refresh()
        } catch {
            message = "This dictation couldn’t be deleted."
        }
    }

    func audioURL(_ id: UUID) async -> URL? { await store.audioURL(for: id) }

    func copy(_ entry: HistoryEntry) {
        let item = NSPasteboardItem()
        guard item.setString(entry.transcript, forType: .string) else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        message = pasteboard.writeObjects([item]) ? "Transcript copied." : "Transcript couldn’t be copied."
    }
}
