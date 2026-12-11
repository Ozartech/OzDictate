import Carbon
import CoreGraphics
import Foundation

/// Listen passively so Fn combinations keep their native behavior.
@MainActor
final class FnKeyMonitor {
    enum Event: Sendable { case pressed, released, chord, cancel, interrupted }

    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var generation = 0
    private var functionDown = false
    private let receive: (Event) -> Void

    init(receive: @escaping (Event) -> Void) {
        self.receive = receive
    }

    func start() -> Bool {
        if let port, CGEvent.tapIsEnabled(tap: port) { return true }
        stop()

        let mask = (CGEventMask(1) << CGEventType.flagsChanged.rawValue)
            | (CGEventMask(1) << CGEventType.keyDown.rawValue)
            | (CGEventMask(1) << CGEventType.keyUp.rawValue)
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
            eventsOfInterest: mask, callback: fnKeyEventCallback, userInfo: context
        ) else { return false }
        guard let source = CFMachPortCreateRunLoopSource(nil, port, 0) else {
            CFMachPortInvalidate(port)
            return false
        }

        self.port = port
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    func stop() {
        generation += 1
        functionDown = false
        if let port { CFMachPortInvalidate(port) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        port = nil
        source = nil
    }

    fileprivate func handle(_ type: CGEventType, keyCode: Int64, flags: CGEventFlags) {
        guard let change = classify(type, keyCode: keyCode, flags: flags) else { return }
        let generation = self.generation
        // AX capture can take a while. Keep it out of the event-tap callback.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.generation == generation, let port else { return }
            if change == .interrupted { CGEvent.tapEnable(tap: port, enable: true) }
            receive(change)
        }
    }

    private func classify(_ type: CGEventType, keyCode: Int64, flags: CGEventFlags) -> Event? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            functionDown = false
            return .interrupted
        }
        let modifiers: CGEventFlags = [.maskShift, .maskControl, .maskAlternate, .maskCommand]
        let heldModifiers = flags.intersection(modifiers)
        if keyCode == kVK_Function {
            let down = type == .keyDown || (type == .flagsChanged && flags.contains(.maskSecondaryFn))
            guard functionDown != down else { return nil }
            functionDown = down
            if !down { return .released }
            return heldModifiers.isEmpty ? .pressed : .chord
        }
        if type == .keyDown {
            if heldModifiers == [.maskControl, .maskAlternate], keyCode == kVK_Escape { return .cancel }
            return functionDown ? .chord : nil
        }
        return type == .flagsChanged && functionDown && !heldModifiers.isEmpty ? .chord : nil
    }
}

private func fnKeyEventCallback(
    _ proxy: CGEventTapProxy, _ type: CGEventType, _ event: CGEvent, _ context: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if let context {
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let flags = event.flags
        let monitor = Unmanaged<FnKeyMonitor>.fromOpaque(context).takeUnretainedValue()
        MainActor.assumeIsolated { monitor.handle(type, keyCode: keyCode, flags: flags) }
    }
    return Unmanaged.passUnretained(event)
}
