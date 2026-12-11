@preconcurrency import AVFoundation
import os

/// A session owns a single converter so fractional timing and filter history
/// carry across microphone buffers. Only a real end of capture drains its tail.
final class StreamingPCMConverter {
    private let outputFormat = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
    private var inputFormat: AVAudioFormat?
    private var converter: AVAudioConverter?
    private var finished = false

    func append(_ input: AVAudioPCMBuffer) throws -> [AVAudioPCMBuffer] {
        guard !finished else { throw SpeechFailure.audioConversion }
        guard input.frameLength > 0 else { return [] }
        if let inputFormat {
            guard input.format == inputFormat else { throw SpeechFailure.audioConversion }
        } else {
            inputFormat = input.format
            if input.format != outputFormat {
                guard let converter = AVAudioConverter(from: input.format, to: outputFormat)
                else { throw SpeechFailure.audioConversion }
                converter.downmix = true
                converter.sampleRateConverterAlgorithm = AVSampleRateConverterAlgorithm_Mastering
                converter.sampleRateConverterQuality = AVAudioQuality.medium.rawValue
                self.converter = converter
            }
        }
        guard let converter else { return [input] }
        let estimate = ceil(Double(input.frameLength) * outputFormat.sampleRate / input.format.sampleRate)
        let capacity = AVAudioFrameCount(min(Double(UInt32.max / 4), estimate + 4096))
        return try Self.convert(converter, input: input, capacity: capacity)
    }

    func finish() throws -> [AVAudioPCMBuffer] {
        guard !finished else { return [] }
        finished = true
        guard let converter else { return [] }
        return try Self.convert(converter, input: nil, capacity: 4096)
    }

    private static func convert(
        _ converter: AVAudioConverter, input: AVAudioPCMBuffer?, capacity: AVAudioFrameCount
    ) throws -> [AVAudioPCMBuffer] {
        let sent = OSAllocatedUnfairLock(initialState: false)
        // Core Audio calls this block synchronously. The caller retains the
        // buffer and never mutates it while conversion is in progress.
        nonisolated(unsafe) let source = input
        let feed: AVAudioConverterInputBlock = { _, status in
            if let source, sent.withLock({ sent in
                defer { sent = true }
                return !sent
            }) {
                status.pointee = .haveData
                return source
            }
            status.pointee = source == nil ? .endOfStream : .noDataNow
            return nil
        }

        var converted: [AVAudioPCMBuffer] = []
        while true {
            guard let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: capacity)
            else { throw SpeechFailure.audioConversion }
            var error: NSError?
            let status = converter.convert(to: output, error: &error, withInputFrom: feed)
            guard status != .error else { throw error ?? SpeechFailure.audioConversion }
            if output.frameLength > 0 { converted.append(output) }
            if status == .inputRanDry || status == .endOfStream { return converted }
            guard output.frameLength > 0 else { throw SpeechFailure.audioConversion }
        }
    }
}
