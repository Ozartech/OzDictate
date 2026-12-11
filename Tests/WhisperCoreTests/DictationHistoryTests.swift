import AVFoundation
import Foundation
import Testing
@testable import WhisperCore

@Test func transcriptHistoryCanBeReopenedAndDeleted() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let first = DictationHistory(root: root)
    #expect(try await first.entries().isEmpty)
    #expect(!FileManager.default.fileExists(atPath: root.path))

    let id = UUID()
    try await first.save(id: id, date: .now, transcript: "Synthetic transcript", isPartial: false, audio: nil)
    let reopened = DictationHistory(root: root)
    let entries = try await reopened.entries()
    #expect(entries.map(\.transcript) == ["Synthetic transcript"])
    #expect(await reopened.audioURL(for: id) == nil)

    try await reopened.remove(id)
    #expect(try await reopened.entries().isEmpty)
    try await reopened.remove(id)
}

@Test func recordingIsPlayableAndBothFilesAreDeletedTogether() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = DictationHistory(root: root)
    let id = UUID()
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
    let pcm = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 160))
    pcm.frameLength = 160
    pcm.floatChannelData![0].initialize(repeating: 0.2, count: 160)

    var capture = DictationAudioCapture(frameLimit: 80)
    capture.append(pcm)
    let audio = try #require(capture.snapshot())
    #expect(audio.isLimited)

    let entries = try await store.save(id: id, date: .now, transcript: "Audio test", isPartial: false, audio: audio)
    #expect(entries.first?.audioWasLimited == true)
    let saved = await store.audioURL(for: id)
    let url = try #require(saved)
    let metadata = url.deletingLastPathComponent().appending(path: "entry.json")
    for privateFile in [url, metadata] {
        let attributes = try FileManager.default.attributesOfItem(atPath: privateFile.path)
        #expect(attributes[.posixPermissions] as? Int == 0o600)
    }
    let file = try AVAudioFile(forReading: url)
    #expect(file.fileFormat.sampleRate == 16_000)
    #expect(file.length == 80)

    try await store.remove(id)
    #expect(!FileManager.default.fileExists(atPath: url.path))
}

@Test func historySkipsLinkedEntriesAndAudio() async throws {
    let files = FileManager.default
    let temporary = files.temporaryDirectory.appending(path: UUID().uuidString)
    let root = temporary.appending(path: "history")
    let outside = temporary.appending(path: "outside")
    defer { try? files.removeItem(at: temporary) }

    let other = DictationHistory(root: outside)
    let linkedEntry = UUID()
    try await other.save(id: linkedEntry, date: .now, transcript: "External synthetic transcript", isPartial: false,
                         audio: DictationAudio(isLimited: false, pcm: Data(repeating: 0, count: 16)))
    let externalAudio = try #require(await other.audioURL(for: linkedEntry))

    let store = DictationHistory(root: root)
    let original = UUID()
    try await store.save(id: original, date: .now, transcript: "Local synthetic transcript", isPartial: false, audio: nil)
    try files.createSymbolicLink(at: root.appending(path: linkedEntry.uuidString),
                                 withDestinationURL: externalAudio.deletingLastPathComponent())
    try files.createSymbolicLink(at: root.appending(path: original.uuidString).appending(path: "audio.wav"),
                                 withDestinationURL: externalAudio)

    #expect(try await store.entries().map(\.id) == [original])
    #expect(await store.audioURL(for: linkedEntry) == nil)
    #expect(await store.audioURL(for: original) == nil)
    try await store.remove(linkedEntry)
    #expect(files.fileExists(atPath: externalAudio.path))
}

@Test func historyRejectsARedirectedStorageRoot() async throws {
    let files = FileManager.default
    let temporary = files.temporaryDirectory.appending(path: UUID().uuidString)
    let root = temporary.appending(path: "history")
    let outside = temporary.appending(path: "outside")
    defer { try? files.removeItem(at: temporary) }
    try files.createDirectory(at: outside, withIntermediateDirectories: true)
    try files.createSymbolicLink(at: root, withDestinationURL: outside)

    let store = DictationHistory(root: root)
    await #expect(throws: CocoaError.self) { try await store.entries() }
    await #expect(throws: CocoaError.self) {
        try await store.save(id: UUID(), date: .now, transcript: "Private synthetic transcript",
                             isPartial: false, audio: nil)
    }
    #expect(try files.contentsOfDirectory(atPath: outside.path).isEmpty)
}

@Test func retentionAndStorageCapRemoveOldestEntries() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let now = Date.now
    let expired = UUID()
    let older = UUID()
    let newer = UUID()
    let store = DictationHistory(root: root, retention: 86_400, maximumBytes: 400)
    try await store.save(id: expired, date: now.addingTimeInterval(-100_000),
                         transcript: "Expired", isPartial: false, audio: nil)

    let audio = DictationAudio(isLimited: false, pcm: Data(repeating: 0, count: 160))
    try await store.save(id: older, date: now.addingTimeInterval(-20), transcript: "Older", isPartial: false, audio: audio)
    try await store.save(id: newer, date: now, transcript: "Newer", isPartial: false, audio: audio)

    let entries = try await store.entries()
    #expect(entries.map(\.id) == [newer])
    #expect(await store.audioURL(for: older) == nil)
    #expect(!FileManager.default.fileExists(atPath: root.appending(path: expired.uuidString).path))
}
