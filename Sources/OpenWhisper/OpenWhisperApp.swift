import AppKit
import SwiftUI
import WhisperCore

@main
struct OpenWhisperApp: App {
    @NSApplicationDelegateAdaptor(WhisperDelegate.self) private var app

    var body: some Scene {
        MenuBarExtra {
            MenuBarActions(app: app, controller: app.controller)
        } label: {
            MenuBarIcon(controller: app.controller)
        }
        .menuBarExtraStyle(.menu)
    }
}

@MainActor
final class WhisperDelegate: NSObject, NSApplicationDelegate, ObservableObject {
    enum Section: Hashable { case history, settings }

    let controller = DictationController()
    let updates = AppUpdates.configured()
    @Published var section = Section.history
    private var dashboardWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller.activate { [weak self] in self?.showDashboard(.settings) }
        showDashboard(.history)
        updates?.start()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showDashboard(section)
        return false
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(withTitle: "Open History", action: #selector(openHistory), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Settings", action: #selector(openSettings), keyEquivalent: "").target = self
        return menu
    }

    @objc private func openHistory() { showDashboard(.history) }
    @objc private func openSettings() { showDashboard(.settings) }

    func applicationDidBecomeActive(_ notification: Notification) {
        controller.refreshPermissions()
        if let dashboardWindow, !dashboardWindow.isVisible {
            showDashboard(section)
        }
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        controller.repositionIndicator()
    }

    func showDashboard(_ section: Section) {
        self.section = section

        if dashboardWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 780, height: 580),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered, defer: false
            )
            window.contentViewController = NSHostingController(rootView: Dashboard(app: self, controller: controller))
            window.title = "Oz Dictate"
            window.setContentSize(NSSize(width: 780, height: 580))
            window.contentMinSize = NSSize(width: 620, height: 500)
            window.isReleasedWhenClosed = false
            window.center()
            dashboardWindow = window
        }
        NSApp.activate()
        if dashboardWindow?.isMiniaturized == true { dashboardWindow?.deminiaturize(nil) }
        dashboardWindow?.makeKeyAndOrderFront(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.deactivate()
    }
}

private struct MenuBarActions: View {
    let app: WhisperDelegate
    @ObservedObject var controller: DictationController

    var body: some View {
        Button("Open History") { app.showDashboard(.history) }
        Button("Settings") { app.showDashboard(.settings) }
        if controller.microphoneAllowed {
            Button(controller.phase == .recording ? "Finish Dictation" : "Dictate to Copy",
                   action: controller.dictateToCopy)
                .disabled(controller.phase != .idle && controller.phase != .recording)
        }
        if controller.unconfirmedPaste != nil {
            Button("Review Last Paste", action: controller.reviewUnconfirmedPaste)
        }
        Divider()
        if let updates = app.updates {
            UpdateButton(updates: updates, canCheckWhileIdle: controller.phase == .idle)
        }
        Button("Quit Oz Dictate") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}

private struct Dashboard: View {
    @ObservedObject var app: WhisperDelegate
    @ObservedObject var controller: DictationController

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Dashboard", selection: $app.section) {
                    Text("History").tag(WhisperDelegate.Section.history)
                    Text("Settings").tag(WhisperDelegate.Section.settings)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 200)

                Spacer()

                Button("Quit Oz Dictate") { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            Divider()

            switch app.section {
            case .history:
                HistoryView(history: controller.history, canChangeSaving: controller.phase == .idle)
            case .settings:
                ScrollView {
                    DictationControls(controller: controller, updates: app.updates)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

private struct MenuBarIcon: View {
    @ObservedObject var controller: DictationController

    var body: some View {
        Image(systemName: controller.phase == .recording ? "waveform.circle.fill" : "waveform.circle")
            .accessibilityLabel("Oz Dictate")
    }
}

private struct DictationControls: View {
    @ObservedObject var controller: DictationController
    let updates: AppUpdates?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(controller.microphoneAllowed ? controller.message : "Allow Microphone to start dictating.")
                .font(.callout)
                .foregroundStyle(.secondary)
            if controller.microphoneAllowed && !controller.accessibilityAllowed {
                Text("Allow Accessibility to insert into other apps. With Accessibility off, your dictation appears in a Copy pop-up.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if controller.needsInputMonitoring {
                Button("Open Input Monitoring Settings", action: controller.requestInputMonitoring)
                Text("Enable Oz Dictate in Input Monitoring, then quit and reopen it if macOS asks.")
                    .font(.caption)
            } else if !controller.shortcutReady {
                Button("Retry Shortcut", action: controller.registerShortcut)
                Text("The selected shortcut may be in use.")
                    .font(.caption)
            }

            if controller.microphoneAllowed {
                Button(controller.phase == .recording ? "Finish Dictation" : "Dictate to Copy",
                       action: controller.dictateToCopy)
                    .disabled(controller.phase != .idle && controller.phase != .recording)
            }
            if controller.unconfirmedPaste != nil {
                Button("Review Last Paste", action: controller.reviewUnconfirmedPaste)
            }
            Divider()
            Group {
                Picker("Microphone", selection: $controller.inputUID) {
                    Text("System Default").tag("")
                    ForEach(controller.audioInputs) { input in Text(input.name).tag(input.id) }
                    if !controller.inputUID.isEmpty && !controller.audioInputs.contains(where: { $0.id == controller.inputUID }) {
                        Text("Selected microphone unavailable").tag(controller.inputUID)
                    }
                }
                .onAppear(perform: controller.refreshAudioInputs)
                Picker("Speech model", selection: $controller.model) {
                    ForEach(SpeechModel.allCases, id: \.self) { model in
                        Text(model.isInstalled() ? model.title : "\(model.title) (setup required)").tag(model)
                    }
                }
                Picker("Dictation mode", selection: $controller.mode) {
                    ForEach(DictationMode.allCases, id: \.self) { mode in Text(mode.title).tag(mode) }
                }
                Picker("Copy pop-up auto-cancel", selection: $controller.recoveryTiming) {
                    ForEach(RecoveryTiming.allCases, id: \.self) { timing in Text(timing.title).tag(timing) }
                }
                if controller.recoveryTiming == .custom {
                    let range = RecoveryTiming.customSecondsRange
                    let delay = Binding(
                        get: { Double(controller.recoveryCustomSeconds) },
                        set: { controller.recoveryCustomSeconds = Int($0.rounded()) }
                    )
                    HStack(spacing: 8) {
                        Slider(value: delay, in: Double(range.lowerBound)...Double(range.upperBound), step: 1) {
                            Text("Auto-cancel delay")
                        }
                        .accessibilityValue(Text("\(controller.recoveryCustomSeconds) seconds"))
                        Text("\(controller.recoveryCustomSeconds) s")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                }
                Picker("Shortcut", selection: $controller.shortcutPreset) {
                    ForEach(ShortcutPreset.allCases, id: \.self) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                Toggle("Show floating indicator when idle", isOn: $controller.showIdleIndicator)
                Toggle("Paste into VS Code and Codex", isOn: $controller.allowEditorPaste)
                Text("Uses the clipboard briefly to insert into the focused editor and then restores it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if controller.shortcutPreset != .functionKey {
                    Toggle("Press to start and stop", isOn: $controller.toggleShortcut)
                }
            }
            .disabled(controller.phase != .idle)

            let stem = controller.shortcutPreset.stem
            Group {
                if controller.shortcutPreset == .functionKey {
                    Text("Hold Fn to dictate. Double-tap Fn for hands-free recording, then tap once to finish.")
                    Text("If the Globe key opens another macOS feature, set its action to Do Nothing in System Settings → Keyboard.")
                    Text("\(stem)Esc cancels any recording.")
                } else {
                    Text(controller.toggleShortcut ? "\(stem)Space to start or stop · \(stem)Esc to cancel"
                         : "Hold \(stem)Space to dictate · \(stem)Esc to cancel")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            Divider()
            HStack {
                Button(controller.microphoneAllowed ? "Microphone Allowed" : "Allow Microphone",
                       action: controller.requestMicrophone)
                    .disabled(controller.microphoneAllowed)
                Button(controller.accessibilityAllowed ? "Accessibility Allowed" : "Allow Accessibility",
                       action: controller.requestAccessibility)
                    .disabled(controller.accessibilityAllowed)
            }
            if let updates {
                Divider()
                UpdateSettings(updates: updates, canCheckWhileIdle: controller.phase == .idle)
            }
        }
        .padding(16)
        .frame(width: 380)
    }
}

private struct UpdateButton: View {
    @ObservedObject var updates: AppUpdates
    let canCheckWhileIdle: Bool

    var body: some View {
        Button("Check for Updates…", action: updates.check)
            .disabled(!updates.canCheck || !canCheckWhileIdle)
    }
}

private struct UpdateSettings: View {
    @ObservedObject var updates: AppUpdates
    let canCheckWhileIdle: Bool

    var body: some View {
        Toggle("Automatically check for updates", isOn: $updates.checksAutomatically)
        UpdateButton(updates: updates, canCheckWhileIdle: canCheckWhileIdle)
    }
}
