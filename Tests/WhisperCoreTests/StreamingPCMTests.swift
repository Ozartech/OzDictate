import AVFoundation
import Foundation
import Testing
@testable import WhisperCore

@Test(arguments: [24_000.0, 44_100.0, 48_000.0])
func irregularInputMatchesAContinuousConversion(rate: Double) throws {
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
    let frames = Int(rate) * 3
    let signal = (0..<frames).map { index in Float(sin(Double(index) * 2 * .pi * 1137 / rate) * 0.5) }
    let sizes = [4096, 127, 2048, 431, 1537]
    let streamed = try convert(signal, format: format, chunkSizes: sizes)
    let complete = try convert(signal, format: format, chunkSizes: [frames])
    #expect(streamed.count == complete.count)
    #expect(abs(streamed.count - 48_000) <= 1)
    let squaredError = zip(streamed, complete).reduce(0.0) { sum, pair in
        let delta = Double(pair.0 - pair.1)
        return sum + delta * delta
    }
    #expect(sqrt(squaredError / Double(complete.count)) < 0.001)
}

@Test func converterDrainsOnlyOnceAndRejectsAnInputFormatChange() throws {
    let first = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
    let second = try #require(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
    let converter = StreamingPCMConverter()
    let stereo = try #require(AVAudioPCMBuffer(pcmFormat: first, frameCapacity: 3000))
    stereo.frameLength = 3000
    let channels = try #require(stereo.floatChannelData)
    for frame in 0..<3000 { channels[0][frame] = 0.1; channels[1][frame] = 0.3 }

    let head = try converter.append(stereo)
    let other = try #require(AVAudioPCMBuffer(pcmFormat: second, frameCapacity: 3000))
    other.frameLength = 3000
    #expect(throws: SpeechFailure.audioConversion) { _ = try converter.append(other) }
    let output = head + (try converter.finish())
    #expect(output.allSatisfy { $0.format.channelCount == 1 && $0.format.sampleRate == 16_000 })
    #expect(output.reduce(0) { $0 + Int($1.frameLength) } == 1000)
    #expect(try converter.finish().isEmpty)
    #expect(throws: SpeechFailure.audioConversion) { _ = try converter.append(stereo) }
}

private func convert(_ signal: [Float], format: AVAudioFormat, chunkSizes: [Int]) throws -> [Float] {
    let converter = StreamingPCMConverter()
    var position = 0
    var index = 0
    var output: [Float] = []
    func collect(_ buffers: [AVAudioPCMBuffer]) {
        for buffer in buffers {
            output.append(contentsOf: UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
        }
    }
    while position < signal.count {
        let size = min(signal.count - position, chunkSizes[index % chunkSizes.count])
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(size)))
        buffer.frameLength = AVAudioFrameCount(size)
        let channel = try #require(buffer.floatChannelData)
        signal.withUnsafeBufferPointer { channel[0].update(from: $0.baseAddress! + position, count: size) }
        collect(try converter.append(buffer))
        position += size
        index += 1
    }
    collect(try converter.finish())
    return output
}
