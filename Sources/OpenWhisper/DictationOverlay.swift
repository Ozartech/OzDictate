import AppKit
import SwiftUI

@MainActor
final class DictationOverlay {
    private var panel: NSPanel?
    private var dismiss: Task<Void, Never>?
    private var idleAction: (() -> Void)?
    private var idleReady = false
    private var showingStatus = false

    func configureIdle(visible: Bool, ready: Bool, action: @escaping () -> Void) {
        idleAction = visible ? action : nil
        idleReady = ready
        if !showingStatus { showIdle() }
    }

    func show(_ status: String, preview: String? = nil, finish: (() -> Void)? = nil, cancel: (() -> Void)? = nil) {
        dismiss?.cancel()
        showingStatus = true
        display(OverlayContent(status: status, preview: preview, finish: finish, cancel: cancel),
                size: NSSize(width: preview == nil ? 340 : 540, height: preview == nil ? 64 : 122),
                interactive: finish != nil || cancel != nil)
    }

    func showBriefly(_ status: String) {
        show(status)
        dismiss = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            self?.hide()
        }
    }

    func hide() {
        dismiss?.cancel()
        dismiss = nil
        showingStatus = false
        showIdle()
    }

    func close() {
        idleAction = nil
        hide()
        panel = nil
    }

    func reposition() {
        guard let panel, panel.isVisible else { return }
        position(panel, size: panel.frame.size)
    }

    private func showIdle() {
        guard let idleAction else {
            panel?.orderOut(nil)
            panel?.contentView = nil
            return
        }
        display(IdleIndicator(ready: idleReady, action: idleAction),
                size: NSSize(width: 90, height: 28), interactive: true)
    }

    private func display<Content: View>(_ content: Content, size: NSSize, interactive: Bool) {
        let panel = panel ?? makePanel()
        self.panel = panel
        panel.ignoresMouseEvents = !interactive
        panel.contentView = FirstClickHostingView(rootView: content)
        position(panel, size: size)
        panel.orderFrontRegardless()
    }

    private func position(_ panel: NSPanel, size: NSSize) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
        else { return }
        let bounds = screen.visibleFrame
        let width = min(size.width, bounds.width)
        panel.setFrame(NSRect(x: bounds.midX - width / 2,
                              y: bounds.minY + (showingStatus ? 34 : 6),
                              width: width, height: size.height), display: true)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.setAccessibilityLabel("Dictation status")
        return panel
    }
}

private struct IdleIndicator: View {
    let ready: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Label(ready ? "Ready" : "Setup", systemImage: "waveform")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(hovered ? Color(red: 0.12, green: 0.30, blue: 0.33)
                            : Color(red: 0.08, green: 0.17, blue: 0.20), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.25)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .padding(2)
        .onHover { hovered = $0 }
        .help(ready ? "Click to start dictating" : "Open Settings to set up the microphone or model")
        .accessibilityLabel(ready ? "Oz Dictate ready. Start dictation" : "Oz Dictate setup. Open Settings")
    }
}

private struct OverlayContent: View {
    let status: String
    let preview: String?
    let finish: (() -> Void)?
    let cancel: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(status, systemImage: "waveform")
                    .font(.callout.weight(.semibold))
                Spacer()
                if let cancel { Button("Cancel", action: cancel) }
                if let finish { Button("Finish", action: finish).buttonStyle(.borderedProminent) }
            }
            if let preview {
                Text(String(preview.suffix(240)))
                    .lineLimit(3)
                    .font(.callout)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .padding(4)
    }
}
