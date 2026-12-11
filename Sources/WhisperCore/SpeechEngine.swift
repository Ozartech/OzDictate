@preconcurrency import AVFoundation
import CoreML
import FluidAudio
import Foundation

public enum SpeechModel: String, CaseIterable, Sendable {
    case parakeet, nemotron

    public var title: String {
        switch self {
        case .parakeet: "Parakeet Unified"
        case .nemotron: "Nemotron Streaming"
        }
    }

    public var expectedRevision: String {
        switch self {
        case .parakeet: "d32e972dd4315f1dc3f6be28fb2aab0ab3e80358"
        case .nemotron: "0651794847e50f9687bcaa096c3f8ec696ac6fc4"
        }
    }

    public static var modelsDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "Open Whisper/Models", directoryHint: .isDirectory)
    }

    public func isInstalled(in root: URL = Self.modelsDirectory) -> Bool {
        let marker = root.appending(path: rawValue).appending(path: ".revision")
        return (try? String(contentsOf: marker, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines) == expectedRevision
    }
}

public enum SpeechFailure: LocalizedError, Equatable {
    case missingModel, microphoneUnavailable, audioBacklog, memoryBudget, audioConversion

    public var errorDescription: String? {
        switch self {
        case .missingModel: "Install the selected speech model before dictating."
        case .microphoneUnavailable: "The microphone isn’t available. Check the system input in Sound settings."
        case .audioBacklog: "Speech processing fell behind. The available text is ready for review."
        case .memoryBudget: "Dictation stopped after reaching the memory target."
        case .audioConversion: "The microphone audio format changed or couldn’t be converted."
        }
    }
}

/// An owned copy of PCM data. The producer transfers the buffer to the speech
/// actor and never mutates it afterward. AVAudioEngine tap buffers are borrowed.
public struct AudioChunk: @unchecked Sendable {
    let pcm: AVAudioPCMBuffer

    public init(owned buffer: AVAudioPCMBuffer) {
        self.pcm = buffer
    }

    public init?(copying buffer: AVAudioPCMBuffer, prefix: AVAudioFrameCount? = nil) {
        let frames = prefix ?? buffer.frameLength
        guard frames > 0, frames <= buffer.frameLength,
              let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: frames) else {
            return nil
        }
        copy.frameLength = frames
        let source = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
        let destination = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        for channel in source.indices {
            let bytes = destination[channel].mDataByteSize
            guard bytes <= source[channel].mDataByteSize,
                  let input = source[channel].mData, let output = destination[channel].mData else { return nil }
            memcpy(output, input, Int(bytes))
        }
        pcm = copy
    }

    public static func framesBeforeStop(in buffer: AVAudioPCMBuffer, start: UInt64, stop: UInt64) -> AVAudioFrameCount {
        guard stop > start else { return 0 }
        let duration = AVAudioTime.seconds(forHostTime: stop - start)
        let frames = (duration * buffer.format.sampleRate).rounded(.down)
        return AVAudioFrameCount(min(Double(buffer.frameLength), frames))
    }
}

public actor SpeechEngine {
    private let manager: any StreamingAsrManager
    private var lastPartial = ""
    private var pcmConverter = StreamingPCMConverter()
    private var historyAudio: DictationAudioCapture?

    private init(manager: any StreamingAsrManager) {
        self.manager = manager
    }

    public static func load(_ model: SpeechModel, from root: URL = SpeechModel.modelsDirectory) async throws -> SpeechEngine {
        guard model.isInstalled(in: root) else { throw SpeechFailure.missingModel }
        // Upstream debug logging includes recognition text. Keep it out of all sinks.
        AppLogger.minimumLevel = .fault
        AppLogger.mirrorsToConsole = false
        let local = root.appending(path: model.rawValue, directoryHint: .isDirectory)
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuAndNeuralEngine
        switch model {
        case .parakeet:
            let config = UnifiedConfig(leftFrames: 70, chunkFrames: 2, rightFrames: 2)
            let manager = StreamingUnifiedAsrManager(configuration: configuration, config: config)
            try await manager.loadModels(from: local)
            return SpeechEngine(manager: manager)
        case .nemotron:
            let manager = StreamingNemotronAsrManager(configuration: configuration, requestedChunkSize: .ms560)
            try await manager.loadModels(from: local)
            return SpeechEngine(manager: manager)
        }
    }

    public func reset(saveAudio: Bool = false) async throws {
        lastPartial = ""
        pcmConverter = StreamingPCMConverter()
        historyAudio = saveAudio ? DictationAudioCapture() : nil
        try await manager.reset()
    }

    public func ingest(_ chunk: consuming AudioChunk) async throws -> String? {
        try Task.checkCancellation()
        for buffer in try pcmConverter.append(chunk.pcm) {
            historyAudio?.append(buffer)
            try await manager.appendAudio(buffer)
            try await manager.processBufferedAudio()
        }
        let partial = await manager.getPartialTranscript()
        guard partial != lastPartial else { return nil }
        lastPartial = partial
        return partial
    }

    public func takeHistoryAudio() -> DictationAudio? {
        defer { historyAudio = nil }
        return historyAudio?.snapshot()
    }

    public func finish() async throws -> String {
        try Task.checkCancellation()
        for buffer in try pcmConverter.finish() {
            historyAudio?.append(buffer)
            try await manager.appendAudio(buffer)
            try await manager.processBufferedAudio()
        }
        return try await manager.finish().trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public enum ProcessMemory {
    public static let targetBytes: UInt64 = 5_000_000_000

    public static func footprint() -> UInt64? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? info.phys_footprint : nil
    }
}
