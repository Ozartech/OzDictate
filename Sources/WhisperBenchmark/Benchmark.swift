import AVFoundation
import Darwin
import Foundation
import WhisperCore

private struct Sample: Codable {
    let filename: String
    let audioSeconds: Double
    let firstPartialAfterAudioSeconds: Double?
    let finalizationSeconds: Double
    let processingSeconds: Double
    let wordErrors: Int
    let referenceWords: Int
}

private struct Report: Codable {
    let model: String
    let revision: String
    let paced: Bool
    let loadSeconds: Double
    let cpuSeconds: Double
    let totalWallSeconds: Double
    let aggregateWER: Double
    let baselineFootprintBytes: UInt64
    let sampledPeakFootprintBytes: UInt64
    let footprintAfterReleaseBytes: UInt64
    let samples: [Sample]
}

@main
struct Benchmark {
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        guard (3...4).contains(args.count), let model = SpeechModel(rawValue: args[0]),
              args.count == 3 || args[3] == "--paced" else {
            print("Usage: whisper-benchmark <parakeet|nemotron> <model-root> <references.tsv> [--paced]")
            exit(2)
        }
        do {
            let report = try await run(model: model, root: URL(fileURLWithPath: args[1]),
                                       list: URL(fileURLWithPath: args[2]), paced: args.count == 4)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            print(String(decoding: try encoder.encode(report), as: UTF8.self))
        } catch {
            FileHandle.standardError.write(Data(("Benchmark failed: \(error.localizedDescription)\n").utf8))
            exit(1)
        }
    }

    private static func run(model: SpeechModel, root: URL, list: URL, paced: Bool) async throws -> Report {
        let rows = try String(contentsOf: list, encoding: .utf8).split(whereSeparator: \.isNewline)
        guard !rows.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        let baseline = ProcessMemory.footprint() ?? 0
        var peak = baseline
        let start = ContinuousClock.now
        let cpuStart = cpuSeconds()
        let (loadSeconds, samples) = try await measureModel(
            model, root: root, base: list.deletingLastPathComponent(), rows: rows, paced: paced, peak: &peak
        )
        let cpu = cpuSeconds() - cpuStart
        let elapsed = seconds(start.duration(to: .now))
        try await Task.sleep(for: .seconds(2))
        let errors = samples.reduce(0) { $0 + $1.wordErrors }
        let words = samples.reduce(0) { $0 + $1.referenceWords }
        return Report(
            model: model.rawValue, revision: model.expectedRevision, paced: paced, loadSeconds: loadSeconds,
            cpuSeconds: cpu, totalWallSeconds: elapsed, aggregateWER: Double(errors) / Double(words),
            baselineFootprintBytes: baseline, sampledPeakFootprintBytes: peak,
            footprintAfterReleaseBytes: ProcessMemory.footprint() ?? 0, samples: samples
        )
    }

    private static func measureModel(
        _ model: SpeechModel, root: URL, base: URL, rows: [Substring], paced: Bool, peak: inout UInt64
    ) async throws -> (Double, [Sample]) {
        let start = ContinuousClock.now
        let engine = try await SpeechEngine.load(model, from: root)
        let load = seconds(start.duration(to: .now))
        peak = max(peak, ProcessMemory.footprint() ?? 0)
        var samples: [Sample] = []
        for row in rows {
            let columns = row.split(separator: "\t", maxSplits: 1)
            guard columns.count == 2, !words(String(columns[1])).isEmpty else { throw CocoaError(.fileReadCorruptFile) }
            let filename = String(columns[0])
            try await engine.reset()
            let sample = try await stream(
                base.appendingPathComponent(filename), reference: String(columns[1]),
                through: engine, paced: paced, peak: &peak
            )
            samples.append(sample)
        }
        return (load, samples)
    }

    private static func stream(
        _ url: URL, reference: String, through engine: SpeechEngine, paced: Bool, peak: inout UInt64
    ) async throws -> Sample {
        let file = try AVAudioFile(forReading: url)
        let sampleRate = file.processingFormat.sampleRate
        let chunkFrames = AVAudioFrameCount(sampleRate * 0.1)
        let start = ContinuousClock.now
        var firstPartial: Double?
        var processing = 0.0
        while file.framePosition < file.length {
            guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunkFrames)
            else { throw CocoaError(.fileReadCorruptFile) }
            try file.read(into: buffer)
            guard buffer.frameLength > 0 else { throw CocoaError(.fileReadCorruptFile) }
            let delivered = Double(file.framePosition) / sampleRate
            if paced { try await ContinuousClock().sleep(until: start.advanced(by: .seconds(delivered))) }
            let tick = ContinuousClock.now
            let partial = try await engine.ingest(AudioChunk(owned: buffer))
            let decodeTime = seconds(tick.duration(to: .now))
            processing += decodeTime
            if let partial, !partial.isEmpty, firstPartial == nil, file.framePosition < file.length {
                firstPartial = paced ? seconds(start.duration(to: .now)) : delivered + decodeTime
            }
            peak = max(peak, ProcessMemory.footprint() ?? 0)
        }
        let end = ContinuousClock.now
        let output = try await engine.finish()
        let finalization = seconds(end.duration(to: .now))
        peak = max(peak, ProcessMemory.footprint() ?? 0)
        let expected = words(reference)
        return Sample(filename: url.lastPathComponent, audioSeconds: Double(file.length) / sampleRate,
                      firstPartialAfterAudioSeconds: firstPartial, finalizationSeconds: finalization,
                      processingSeconds: processing + finalization,
                      wordErrors: editDistance(words(output), expected), referenceWords: expected.count)
    }

    private static func seconds(_ duration: Duration) -> Double {
        let c = duration.components
        return Double(c.seconds) + Double(c.attoseconds) / 1e18
    }

    private static func cpuSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
            + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
    }

    private static func words(_ text: String) -> [Substring] {
        text.lowercased().replacingOccurrences(of: "’", with: "'")
            .split { !($0.isLetter || $0.isNumber || $0 == "'") }
    }

    private static func editDistance(_ actual: [Substring], _ expected: [Substring]) -> Int {
        var previous = Array(0...expected.count)
        for (i, word) in actual.enumerated() {
            var row = [i + 1]
            for (j, reference) in expected.enumerated() {
                row.append(min(previous[j + 1] + 1, row[j] + 1, previous[j] + (word == reference ? 0 : 1)))
            }
            previous = row
        }
        return previous[expected.count]
    }
}
