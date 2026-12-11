import Testing
import WhisperCore

@Test func fnHoldStartsAndReleaseFinishes() {
    var gesture = FnGesture()
    #expect(gesture.pressed(at: .zero) == .waitForHold)
    #expect(gesture.held() == .startHold)
    #expect(gesture.released(at: .seconds(3)) == .finish)
    #expect(!gesture.isLocked)
}

@Test func fnDoubleTapLocksAndNextTapFinishes() {
    var gesture = FnGesture()
    #expect(gesture.pressed(at: .zero) == .waitForHold)
    #expect(gesture.released(at: .milliseconds(80)) == nil)
    #expect(gesture.pressed(at: .milliseconds(220)) == .waitForHold)
    #expect(gesture.released(at: .milliseconds(300)) == .startLocked)
    #expect(gesture.isLocked)
    #expect(gesture.pressed(at: .seconds(4)) == nil)
    #expect(gesture.held() == nil)
    #expect(gesture.released(at: .seconds(4.1)) == .finish)
    #expect(!gesture.isLocked)
}

@Test func fnSecondPressCanBeHeldForMomentaryRecording() {
    var gesture = FnGesture()
    _ = gesture.pressed(at: .zero)
    _ = gesture.released(at: .milliseconds(90))
    _ = gesture.pressed(at: .milliseconds(220))
    #expect(gesture.held() == .startHold)
    #expect(!gesture.isLocked)
    #expect(gesture.released(at: .seconds(1)) == .finish)
}

@Test func fnLateOrInterruptedTapsDoNotLock() {
    var gesture = FnGesture()
    _ = gesture.pressed(at: .zero)
    _ = gesture.released(at: .milliseconds(90))
    _ = gesture.pressed(at: .seconds(1))
    #expect(gesture.released(at: .seconds(1.1)) == nil)
    _ = gesture.pressed(at: .seconds(1.2))
    gesture.reset()
    #expect(gesture.held() == nil)
    #expect(gesture.released(at: .seconds(1.3)) == nil)
    #expect(!gesture.isLocked)
}

@Test func fnChordsCancelMomentaryCaptureAndDoNotUnlockARecording() {
    var gesture = FnGesture()
    _ = gesture.pressed(at: .zero)
    #expect(gesture.chordUsed() == nil)
    #expect(gesture.held() == nil)
    #expect(gesture.released(at: .milliseconds(120)) == nil)
    _ = gesture.pressed(at: .seconds(1))
    _ = gesture.held()
    #expect(gesture.chordUsed() == .cancel)
    #expect(gesture.released(at: .seconds(1.5)) == nil)

    _ = gesture.pressed(at: .seconds(2))
    _ = gesture.released(at: .seconds(2.1))
    _ = gesture.pressed(at: .seconds(2.2))
    #expect(gesture.released(at: .seconds(2.3)) == .startLocked)
    _ = gesture.pressed(at: .seconds(3))
    #expect(gesture.chordUsed() == nil)
    #expect(gesture.released(at: .seconds(3.1)) == nil)
    #expect(gesture.isLocked)
}
