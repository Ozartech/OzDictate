import ApplicationServices
import Foundation

/// Watches focus changes in the foreground app without reading its document.
@MainActor
final class FocusObserver {
    private var observer: AXObserver?
    private let changed: () -> Void

    init(changed: @escaping () -> Void) { self.changed = changed }

    func watch(pid: pid_t?) {
        stop()
        guard AXIsProcessTrusted(), let pid, pid != getpid() else { return }
        var observer: AXObserver?
        guard AXObserverCreate(pid, focusChanged, &observer) == .success, let observer else { return }
        let app = AXUIElementCreateApplication(pid)
        let context = Unmanaged.passUnretained(self).toOpaque()
        let observesField = AXObserverAddNotification(observer, app, kAXFocusedUIElementChangedNotification as CFString,
                                                     context) == .success
        let observesWindow = AXObserverAddNotification(observer, app, kAXFocusedWindowChangedNotification as CFString,
                                                      context) == .success
        guard observesField || observesWindow else { return }
        self.observer = observer
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }

    func stop() {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observer = nil
    }

    fileprivate func receivedFocusChange() { changed() }
}

private func focusChanged(_ observer: AXObserver, _ element: AXUIElement, _ name: CFString, _ context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    let focus = Unmanaged<FocusObserver>.fromOpaque(context).takeUnretainedValue()
    MainActor.assumeIsolated { focus.receivedFocusChange() }
}
