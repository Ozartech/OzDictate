import AVFoundation
import Foundation
import Testing
@testable import WhisperCore

@Test func smartCleanupLeavesTechnicalInstructionsIntact() {
    let text = "Do not run build_42 on us-east-1, um, until /tmp/Release-7.json contains 19.4."
    #expect(TranscriptCleanup.apply(text, mode: .smart) ==
            "Do not run build_42 on us-east-1, until /tmp/Release-7.json contains 19.4.")
}

@Test func literalDictationRetainsFillersAndRawModesPreserveWhitespace() {
    let quoted = "Um, quote “um, uh, 100,” and type A-123."
    #expect(TranscriptCleanup.apply(quoted, mode: .smart) == quoted)
    let untrimmed = "  Um, keep um and UH-12.\n"
    #expect(TranscriptCleanup.apply(untrimmed, mode: .raw) == untrimmed)
    #expect(TranscriptCleanup.apply(untrimmed, mode: .live) == untrimmed)
}

@Test func supportsMultipleHesitationsAndSingleWordUtterances() {
    #expect(TranscriptCleanup.apply("Um, uh, Please keep it.", mode: .smart) == "Please keep it.")
    #expect(TranscriptCleanup.apply("Um.", mode: .smart) == "Um.")
    #expect(TranscriptCleanup.apply("Answer, um, uh, when ready.", mode: .smart) == "Answer, when ready.")
}

@Test func smartCleanupRemovesRepeatedFillersWithoutCommas() {
    #expect(TranscriptCleanup.apply("I have got um um um an open window.", mode: .smart) == "I have got an open window.")
    #expect(TranscriptCleanup.apply("The Codex um insertion test um past", mode: .smart) == "The Codex insertion test past")
    #expect(TranscriptCleanup.apply("Um um, uh check if it can type text.", mode: .smart) == "check if it can type text.")
    #expect(TranscriptCleanup.apply("It’s ready um uh.", mode: .smart) == "It’s ready.")
    #expect(TranscriptCleanup.apply("Um um uh.", mode: .smart).isEmpty)
    #expect(TranscriptCleanup.apply("Type um um um in the sample.", mode: .smart) == "Type um um um in the sample.")
    #expect(TranscriptCleanup.apply("The phrase “um um” is deliberate.", mode: .smart) == "The phrase “um um” is deliberate.")
    #expect(TranscriptCleanup.apply("Use /tmp/um um-like identifiers.", mode: .smart) == "Use /tmp/um um-like identifiers.")
}

@Test func missingMarkerFailsBeforeAttemptingModelLoad() async {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    await #expect(throws: SpeechFailure.missingModel) {
        _ = try await SpeechEngine.load(.nemotron, from: root)
    }
}

@Test func modelManifestMatchesAppRevisionsAndFitsStorageBudget() throws {
    let project = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let data = try Data(contentsOf: project.appending(path: "Models/manifest.json"))
    struct Manifest: Decodable {
        let storageBudgetBytes: Int
        let applicationReserveBytes: Int
        let models: [String: Model]
        struct Model: Decodable {
            let revision: String
            let files: [File]
        }
        struct File: Decodable {
            let bytes: Int
            let hash: String
        }
    }
    let manifest = try JSONDecoder().decode(Manifest.self, from: data)
    var bytes = manifest.applicationReserveBytes
    for model in SpeechModel.allCases {
        let entry = try #require(manifest.models[model.rawValue])
        #expect(entry.revision == model.expectedRevision)
        #expect(entry.files.count > 1)
        for file in entry.files {
            #expect(file.hash.wholeMatch(of: /[a-f0-9]{64}/) != nil)
        }
        bytes += entry.files.reduce(0) { $0 + $1.bytes }
    }
    #expect(bytes < manifest.storageBudgetBytes)
}

@Test func microphoneChunkOwnsAnIndependentStereoCopy() throws {
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4))
    let channels = try #require(buffer.floatChannelData)
    buffer.frameLength = 4
    for sample in 0..<4 {
        channels[0][sample] = Float(sample)
        channels[1][sample] = Float(-sample)
    }
    let copy = try #require(AudioChunk(copying: buffer))
    let copiedChannels = try #require(copy.pcm.floatChannelData)
    channels[0][1] = 99
    channels[1][3] = 99
    #expect(copy.pcm.frameLength == 4)
    #expect(copiedChannels[0][1] == 1)
    #expect(copiedChannels[1][3] == -3)
}

@Test func delayedMicrophoneBufferKeepsOnlyFramesBeforeStop() throws {
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_800))
    buffer.frameLength = 4_800
    let channels = try #require(buffer.floatChannelData)
    for frame in 0..<4_800 {
        channels[0][frame] = Float(frame)
        channels[1][frame] = -Float(frame)
    }

    let start = AVAudioTime.hostTime(forSeconds: 5)
    let stop = start + AVAudioTime.hostTime(forSeconds: 0.05001)
    let frames = AudioChunk.framesBeforeStop(in: buffer, start: start, stop: stop)
    #expect(frames == 2_400)
    let chunk = try #require(AudioChunk(copying: buffer, prefix: frames))
    let captured = try #require(chunk.pcm.floatChannelData)
    #expect(chunk.pcm.frameLength == frames)
    #expect(captured[0][2_399] == 2_399)
    #expect(captured[1][2_399] == -2_399)
    #expect(buffer.frameLength == 4_800)
    #expect(AudioChunk.framesBeforeStop(in: buffer, start: stop, stop: start) == 0)
    #expect(AudioChunk.framesBeforeStop(in: buffer, start: start,
                                      stop: start + AVAudioTime.hostTime(forSeconds: 1)) == 4_800)
}
