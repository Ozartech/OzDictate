import Foundation
import Testing
@testable import WhisperCore

@Test func cancellationDuringFinalizationRejectsEveryLateResult() throws {
    var session = DictationSession()
    let initial = session.begin()
    let cancelled = try #require(initial)
    let finishing = session.finish()
    let cancelling = session.cancel()
    let lateDelivery = session.claimDelivery(for: cancelled)
    let overlapping = session.begin()
    let ended = session.end(cancelled)
    #expect(finishing && cancelling && ended)
    #expect(!lateDelivery)
    #expect(overlapping == nil)

    let followUp = session.begin()
    let next = try #require(followUp)
    let staleEnd = session.end(cancelled)
    let finishNext = session.finish()
    let staleDelivery = session.claimDelivery(for: cancelled)
    let firstDelivery = session.claimDelivery(for: next)
    let duplicateDelivery = session.claimDelivery(for: next)
    let lateCancellation = session.cancel()
    #expect(finishNext && firstDelivery)
    #expect(!staleEnd && !staleDelivery)
    #expect(!duplicateDelivery && !lateCancellation)
}

@Test func releaseAndRecoveryTimeoutPreserveTheChosenDuration() {
    #expect(RecoveryTiming.fiveSeconds.duration() == .seconds(5))
    #expect(RecoveryTiming.threeSeconds.duration() == .seconds(3))
    #expect(RecoveryTiming.manual.duration() == nil)
    var countdown = RecoveryCountdown(duration: .seconds(5))
    #expect(countdown.fractionRemaining(at: .seconds(10)) == 1)
    countdown.setPaused(false, at: .seconds(10))
    #expect(countdown.fractionRemaining(at: .seconds(11)) == 0.8)
    countdown.setPaused(true, at: .seconds(11))
    #expect(countdown.fractionRemaining(at: .seconds(20)) == 0.8)
    countdown.setPaused(false, at: .seconds(20))
    #expect(countdown.fractionRemaining(at: .seconds(22)) == 0.4)
    #expect(countdown.fractionRemaining(at: .seconds(24)) == 0)
}

@Test func customRecoveryTimeoutUsesSelectedSecondsAndBounds() throws {
    let duration = try #require(RecoveryTiming.custom.duration(customSeconds: 12))
    var countdown = RecoveryCountdown(duration: duration)
    countdown.setPaused(false, at: .seconds(5))
    #expect(countdown.fractionRemaining(at: .seconds(14)) == 0.25)
    #expect(countdown.fractionRemaining(at: .seconds(17)) == 0)
    #expect(RecoveryTiming.custom.duration(customSeconds: -1) == .seconds(1))
    #expect(RecoveryTiming.custom.duration(customSeconds: 100) == .seconds(60))
}
