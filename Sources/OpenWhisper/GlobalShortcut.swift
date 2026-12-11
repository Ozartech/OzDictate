import Carbon
import Foundation

enum ShortcutPreset: String, CaseIterable {
    case functionKey, standard, shifted

    var title: String { self == .functionKey ? "Fn / Globe" : "\(stem)Space" }
    var stem: String { self == .shifted ? "⌃⌥⇧" : "⌃⌥" }
    var modifiers: UInt32 { UInt32(controlKey | optionKey | (self == .shifted ? shiftKey : 0)) }
}

/// Register system shortcuts instead of observing the general keyboard stream.
@MainActor
final class GlobalShortcut {
    enum Event { case pressed, released, cancel }

    private var handler: EventHandlerRef?
    private var recordKey: EventHotKeyRef?
    private var cancelKey: EventHotKeyRef?
    private var keyDown = false
    private let receive: (Event) -> Void

    init(receive: @escaping (Event) -> Void) {
        self.receive = receive
    }

    func start(preset: ShortcutPreset) -> Bool {
        if cancelKey != nil { return true }
        var events = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        let context = Unmanaged.passUnretained(self).toOpaque()
        let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var hotKey = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKey) == noErr,
                  hotKey.signature == 0x4F575350 else { return OSStatus(eventNotHandledErr) }
            let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            let id = hotKey.id
            MainActor.assumeIsolated {
                Unmanaged<GlobalShortcut>.fromOpaque(context).takeUnretainedValue().handle(id: id, pressed: pressed)
            }
            return noErr
        }, events.count, &events, context, &handler)
        guard result == noErr else { return false }

        let target = GetApplicationEventTarget()
        let modifiers = preset.modifiers
        let options = UInt32(kEventHotKeyExclusive)
        if preset != .functionKey,
           RegisterEventHotKey(UInt32(kVK_Space), modifiers, EventHotKeyID(signature: 0x4F575350, id: 1),
                               target, options, &recordKey) != noErr {
            stop()
            return false
        }
        guard RegisterEventHotKey(UInt32(kVK_Escape), modifiers, EventHotKeyID(signature: 0x4F575350, id: 2),
                                  target, options, &cancelKey) == noErr else {
            stop()
            return false
        }
        return true
    }

    func stop() {
        if let recordKey { UnregisterEventHotKey(recordKey) }
        if let cancelKey { UnregisterEventHotKey(cancelKey) }
        if let handler { RemoveEventHandler(handler) }
        recordKey = nil
        cancelKey = nil
        handler = nil
        keyDown = false
    }

    private func handle(id: UInt32, pressed: Bool) {
        if id == 2 {
            if pressed { receive(.cancel) }
            return
        }
        guard id == 1, keyDown != pressed else { return }
        keyDown = pressed
        receive(pressed ? .pressed : .released)
    }
}
