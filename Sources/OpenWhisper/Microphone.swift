@preconcurrency import AVFoundation
import AudioToolbox
import Darwin
import WhisperCore
import os

@MainActor
final class Microphone {
    typealias AudioStream = AsyncThrowingStream<AudioChunk, any Error>
    private struct TapTimes {
        var capturedThrough: UInt64?
        var stopAt: UInt64?
        var didStart = false
        var didDrain = false
    }

    private var engine: AVAudioEngine?
    private var continuation: AudioStream.Continuation?
    private var tapTimes: OSAllocatedUnfairLock<TapTimes>?
    private var drainTimeout: Task<Void, Never>?

    func start(device: AudioInput?, ready: @escaping @Sendable () -> Void) throws -> AudioStream {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        if let device {
            var id = device.deviceID
            guard let unit = input.audioUnit,
                  AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global,
                                       0, &id, UInt32(MemoryLayout<AudioDeviceID>.stride)) == noErr
            else { throw SpeechFailure.microphoneUnavailable }
        }
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else { throw SpeechFailure.microphoneUnavailable }

        // Keep the cold-load queue bounded. A dropped buffer invalidates the
        // draft so a truncated transcript never gets inserted automatically.
        let (stream, continuation) = AudioStream.makeStream(bufferingPolicy: .bufferingOldest(200))
        let times = OSAllocatedUnfairLock(initialState: TapTimes())
        let identifier = ObjectIdentifier(engine)
        input.installTap(onBus: 0, bufferSize: 4096, format: format,
                         block: Self.tap(continuation, times: times, ready: ready) { [weak self] in
            Task { @MainActor in
                guard let self, self.isCapturing(from: identifier) else { return }
                self.stop()
            }
        })
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            continuation.finish()
            throw SpeechFailure.microphoneUnavailable
        }
        self.engine = engine
        self.continuation = continuation
        tapTimes = times
        return stream
    }

    func isCapturing(from identifier: ObjectIdentifier) -> Bool {
        engine.map(ObjectIdentifier.init) == identifier
    }

    func finish() {
        guard let tapTimes else { return }
        let cutoff = mach_absolute_time()
        let alreadyCaptured = tapTimes.withLock { times in
            times.stopAt = cutoff
            return times.capturedThrough.map { $0 >= cutoff } ?? false
        }
        if alreadyCaptured {
            stop()
            return
        }
        // The tap can deliver the last pre-release frames in its next callback.
        // Bound the wait in case the driver stalls or timestamps are unavailable.
        drainTimeout = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(320)) } catch { return }
            self?.stop()
        }
    }

    func stop(throwing error: (any Error)? = nil) {
        drainTimeout?.cancel()
        drainTimeout = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        tapTimes = nil
        continuation?.finish(throwing: error)
        continuation = nil
    }

    private nonisolated static func tap(
        _ continuation: AudioStream.Continuation,
        times: OSAllocatedUnfairLock<TapTimes>,
        ready: @escaping @Sendable () -> Void,
        drained: @escaping @Sendable () -> Void
    ) -> AVAudioNodeTapBlock {
        return { buffer, when in
            guard buffer.frameLength > 0 else { return }
            let start = when.isHostTimeValid ? when.hostTime : nil
            let end = start.map { start in
                start + AVAudioTime.hostTime(forSeconds: Double(buffer.frameLength) / buffer.format.sampleRate)
            }
            let cutoff = times.withLock { $0.stopAt }
            let frames: AVAudioFrameCount
            if let cutoff {
                frames = start.map { AudioChunk.framesBeforeStop(in: buffer, start: $0, stop: cutoff) } ?? 0
            } else {
                frames = buffer.frameLength
            }

            if frames > 0 {
                guard let chunk = AudioChunk(copying: buffer, prefix: frames) else {
                    continuation.finish(throwing: SpeechFailure.audioBacklog)
                    return
                }
                switch continuation.yield(chunk) {
                case .enqueued:
                    if times.withLock({ times in
                        defer { times.didStart = true }
                        return !times.didStart
                    }) { ready() }
                case .dropped:
                    continuation.finish(throwing: SpeechFailure.audioBacklog)
                case .terminated:
                    break
                @unknown default:
                    continuation.finish(throwing: SpeechFailure.audioBacklog)
                }
            }

            let finished = times.withLock { times in
                times.capturedThrough = end
                guard let stop = times.stopAt, !times.didDrain, end.map({ $0 >= stop }) ?? true else { return false }
                times.didDrain = true
                return true
            }
            if finished { drained() }
        }
    }
}
