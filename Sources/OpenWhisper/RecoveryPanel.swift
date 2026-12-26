import AppKit
import SwiftUI
import WhisperCore

@MainActor
final class RecoveryPanel: NSObject, NSWindowDelegate, ObservableObject {
    @Published private(set) var fractionRemaining: Double?
    @Published private(set) var copyFailed = false

    private var panel: NSPanel?
    private var id: UUID?
    private var text = ""
    private var countdown: RecoveryCountdown?
    private var timer: Task<Void, Never>?
    private let clockStart = ContinuousClock.now
    private var hovering = false
    private var keyboardFocused = false
    private let copied: (String?) -> Void

    init(copied: @escaping (String?) -> Void) { self.copied = copied }

    func show(_ text: String, heading: String, detail: String?, autoCancelAfter delay: Duration?) {
        hide()
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
        else { return }

        let id = UUID()
        self.id = id
        self.text = text
        countdown = delay.map { RecoveryCountdown(duration: $0) }
        fractionRemaining = countdown == nil ? nil : 1
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let view = RecoveryContent(presenter: self, heading: heading, text: text, detail: detail,
                                   copy: { [weak self] in self?.copy(id, detail: detail) },
                                   cancel: { [weak self] in self?.dismiss(id) },
                                   hovered: { [weak self] value in self?.hoverChanged(value, id: id) })
        panel.contentView = FirstClickHostingView(rootView: view)
        let width = min(520.0, screen.visibleFrame.width - 24)
        let height = min(252.0, screen.visibleFrame.height - 48)
        panel.setFrame(NSRect(x: screen.visibleFrame.midX - width / 2, y: screen.visibleFrame.minY + 34,
                              width: width, height: height), display: true)
        panel.orderFrontRegardless()
        if countdown != nil {
            updatePause()
            timer = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
                    guard self?.tick(id) == true else { return }
                }
            }
        }
    }

    func hide() {
        id = nil
        timer?.cancel()
        timer = nil
        countdown = nil
        panel?.orderOut(nil)
        panel?.contentView = nil
        text = ""
        hovering = false
        keyboardFocused = false
        fractionRemaining = nil
        copyFailed = false
    }

    private func tick(_ id: UUID) -> Bool {
        guard self.id == id, let countdown else { return false }
        let fraction = countdown.fractionRemaining(at: clockStart.duration(to: .now))
        if fraction == 0 {
            hide()
            return false
        }
        if fractionRemaining != fraction { fractionRemaining = fraction }
        return true
    }

    private func dismiss(_ id: UUID) {
        if self.id == id { hide() }
    }

    private func copy(_ id: UUID, detail: String?) {
        guard self.id == id else { return }
        // Prepare the item before replacing the pasteboard contents.
        let item = NSPasteboardItem()
        if item.setString(text, forType: .string) {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            if pasteboard.writeObjects([item]) {
                hide()
                copied(detail)
                return
            }
        }
        copyFailed = true
    }

    private func hoverChanged(_ value: Bool, id: UUID) {
        guard self.id == id else { return }
        hovering = value
        updatePause()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        keyboardFocused = true
        updatePause()
    }

    func windowDidResignKey(_ notification: Notification) {
        keyboardFocused = false
        updatePause()
    }

    private func updatePause() {
        countdown?.setPaused(hovering || keyboardFocused, at: clockStart.duration(to: .now))
    }

    private func makePanel() -> NSPanel {
        let panel = RecoveryWindow(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                   backing: .buffered, defer: false)
        panel.delegate = self
        panel.becomesKeyOnlyIfNeeded = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.setAccessibilityLabel("Dictation result")
        return panel
    }
}

private final class RecoveryWindow: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct RecoveryContent: View {
    @ObservedObject var presenter: RecoveryPanel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let heading: String
    let text: String
    let detail: String?
    let copy: () -> Void
    let cancel: () -> Void
    let hovered: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(heading).font(.headline).accessibilityAddTraits(.isHeader)
            if let detail {
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }

            ScrollView {
                Text(text).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .defaultScrollAnchor(.top)

            HStack {
                if presenter.copyFailed {
                    Text("Copy failed. Try again.").font(.caption)
                }
                Spacer()
                Button(action: cancel) {
                    Text("Cancel")
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background {
                            GeometryReader { geometry in
                                let fraction = presenter.fractionRemaining ?? 0
                                UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 6)
                                    .fill(.primary.opacity(reduceMotion ? 0 : 0.12))
                                    .frame(width: geometry.size.width * fraction)
                            }
                            .background(.primary.opacity(0.06))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .accessibilityHidden(true)
                        }
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                Button("Copy", action: copy)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .padding(4)
        .onHover(perform: hovered)
    }
}
