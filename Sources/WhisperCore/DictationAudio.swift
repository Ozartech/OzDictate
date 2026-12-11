@preconcurrency import AVFoundation
import Foundation

public struct DictationAudio: Sendable {
    static let sampleRate = 16_000
    public let isLimited: Bool
    let pcm: Data

    public var duration: TimeInterval { Double(pcm.count) / Double(Self.sampleRate * 2) }

    func write(to url: URL) throws {
        var header = Data("RIFF".utf8)
        header.appendLittleEndian(UInt32(pcm.count + 36))
        header.append(contentsOf: "WAVEfmt ".utf8)
        header.appendLittleEndian(UInt32(16))
        header.appendLittleEndian(UInt16(1))
        header.appendLittleEndian(UInt16(1))
        header.appendLittleEndian(UInt32(Self.sampleRate))
        header.appendLittleEndian(UInt32(Self.sampleRate * 2))
        header.appendLittleEndian(UInt16(2))
        header.appendLittleEndian(UInt16(16))
        header.append(contentsOf: "data".utf8)
        header.appendLittleEndian(UInt32(pcm.count))
        header.append(pcm)
        try header.write(to: url, options: .atomic)
    }
}

struct DictationAudioCapture {
    // 30 minutes of mono PCM uses less than 58 MB. Recognition can continue past this limit.
    private static let maximumFrames = DictationAudio.sampleRate * 30 * 60
    private let frameLimit: Int
    private var pcm = Data()
    private var limited = false

    init(frameLimit: Int? = nil) { self.frameLimit = frameLimit ?? Self.maximumFrames }

    mutating func append(_ buffer: AVAudioPCMBuffer) {
        guard let samples = buffer.floatChannelData?[0] else { return }
        let count = min(frameLimit - pcm.count / 2, Int(buffer.frameLength))
        if count < Int(buffer.frameLength) { limited = true }
        guard count > 0 else { return }

        let encoded = (0..<count).map { index -> Int16 in
            let sample = samples[index]
            guard sample.isFinite else { return 0 }
            return Int16((min(max(sample, -1), 1) * Float(Int16.max)).rounded()).littleEndian
        }
        encoded.withUnsafeBytes { pcm.append(contentsOf: $0) }
    }

    func snapshot() -> DictationAudio? { pcm.isEmpty ? nil : DictationAudio(isLimited: limited, pcm: pcm) }
}

private extension Data {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        var encoded = value.littleEndian
        Swift.withUnsafeBytes(of: &encoded) { append(contentsOf: $0) }
    }
}
