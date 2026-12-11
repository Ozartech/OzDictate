// The tracking state receives timing, never hardware events or text.
public struct FnGesture {
    public enum Action: Equatable {
        case waitForHold, startHold, startLocked, finish, cancel
    }

    public static let holdDelay = Duration.milliseconds(200)
    private static let doubleTapGap = Duration.milliseconds(400)

    private enum Press {
        case pending(since: Duration, secondTap: Bool)
        case holding
        case locked
        case ignored
    }

    public private(set) var isLocked = false
    private var press: Press?
    private var priorTap: Duration?

    public init() {}

    public mutating func pressed(at now: Duration) -> Action? {
        guard press == nil else { return nil }
        if isLocked {
            press = .locked
            return nil
        }

        let secondTap = priorTap.map { now - $0 <= Self.doubleTapGap } ?? false
        priorTap = nil
        press = .pending(since: now, secondTap: secondTap)
        return .waitForHold
    }

    public mutating func held() -> Action? {
        guard case .pending = press else { return nil }
        press = .holding
        return .startHold
    }

    public mutating func released(at now: Duration) -> Action? {
        defer { press = nil }
        switch press {
        case .pending(let since, let secondTap):
            guard now - since < Self.holdDelay else { return nil }
            if secondTap {
                isLocked = true
                return .startLocked
            }
            priorTap = now
            return nil
        case .holding, .locked:
            isLocked = false
            return .finish
        case .ignored, nil:
            return nil
        }
    }

    public mutating func chordUsed() -> Action? {
        priorTap = nil
        let wasHolding: Bool
        if case .holding = press { wasHolding = true } else { wasHolding = false }
        press = .ignored
        return wasHolding ? .cancel : nil
    }

    public mutating func reset() { self = Self() }
}
