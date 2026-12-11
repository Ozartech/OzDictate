import Foundation

public struct DictationSession {
    public enum Phase { case idle, recording, finishing, cancelling }

    public private(set) var phase: Phase = .idle
    public private(set) var id: UUID?
    private var delivered = false

    public init() {}

    public mutating func begin() -> UUID? {
        guard phase == .idle else { return nil }
        let id = UUID()
        self.id = id
        phase = .recording
        delivered = false
        return id
    }

    @discardableResult
    public mutating func finish() -> Bool {
        guard phase == .recording else { return false }
        phase = .finishing
        return true
    }

    @discardableResult
    public mutating func cancel() -> Bool {
        guard (phase == .recording || phase == .finishing), !delivered else { return false }
        phase = .cancelling
        return true
    }

    /// Claim exactly one final UI result, after the microphone has stopped.
    public mutating func claimDelivery(for id: UUID) -> Bool {
        guard self.id == id, phase == .finishing, !delivered else { return false }
        delivered = true
        return true
    }

    @discardableResult
    public mutating func end(_ id: UUID) -> Bool {
        guard self.id == id else { return false }
        self = Self()
        return true
    }
}

public enum RecoveryTiming: String, CaseIterable {
    case threeSeconds, fiveSeconds, custom, manual

    public static let defaultCustomSeconds = 5
    public static let customSecondsRange = 1...60

    public static func clampedCustomSeconds(_ seconds: Int) -> Int {
        min(max(seconds, customSecondsRange.lowerBound), customSecondsRange.upperBound)
    }

    public func duration(customSeconds: Int = Self.defaultCustomSeconds) -> Duration? {
        switch self {
        case .fiveSeconds: .seconds(5)
        case .threeSeconds: .seconds(3)
        case .custom: .seconds(Self.clampedCustomSeconds(customSeconds))
        case .manual: nil
        }
    }

    public var title: String {
        switch self {
        case .fiveSeconds: "5 seconds"
        case .threeSeconds: "3 seconds"
        case .custom: "Custom"
        case .manual: "Until I close it"
        }
    }
}

public struct RecoveryCountdown {
    private let total: Duration
    private var remaining: Duration
    private var resumedAt: Duration?

    public init(duration: Duration) {
        total = duration
        remaining = duration
    }

    public mutating func setPaused(_ paused: Bool, at now: Duration) {
        if paused {
            remaining = remainingTime(at: now)
            resumedAt = nil
        } else if resumedAt == nil {
            resumedAt = now
        }
    }

    public func fractionRemaining(at now: Duration) -> Double {
        guard total > .zero else { return 0 }
        return remainingTime(at: now) / total
    }

    private func remainingTime(at now: Duration) -> Duration {
        guard let resumedAt else { return remaining }
        return max(.zero, remaining - (now - resumedAt))
    }
}
