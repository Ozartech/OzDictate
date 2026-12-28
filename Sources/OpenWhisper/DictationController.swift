import AppKit
import ApplicationServices
import CoreGraphics
import Carbon
@preconcurrency import AVFoundation
import SwiftUI
import WhisperCore

@MainActor
final class DictationController: NSObject, ObservableObject {
    @Published private var session = DictationSession()
    var phase: DictationSession.Phase { session.phase }
    let history = HistoryModel()

    @Published private(set) var message = "Ready to dictate."
    @Published private(set) var shortcutReady = false
    @Published private(set) var needsInputMonitoring = false
    @Published private(set) var microphoneAllowed = false
    @Published private(set) var accessibilityAllowed = false
    @Published private(set) var unconfirmedPaste: String?
    @Published var model: SpeechModel {
        didSet {
            UserDefaults.standard.set(model.rawValue, forKey: "speechModel")
            if oldValue != model {
                unload()
                updateIdleIndicator()
            }
        }
    }
    @Published var mode: DictationMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "dictationMode") }
    }
    @Published var shortcutPreset: ShortcutPreset {
        didSet {
            guard oldValue != shortcutPreset else { return }
            UserDefaults.standard.set(shortcutPreset.rawValue, forKey: "shortcutPreset")
            shortcut.stop()
            fnKey.stop()
            resetFnGesture()
            registerShortcut()
        }
    }
    @Published var toggleShortcut: Bool {
        didSet { UserDefaults.standard.set(toggleShortcut, forKey: "toggleShortcut") }
    }

    @Published private(set) var audioInputs: [AudioInput] = []
    @Published var inputUID: String {
        didSet { UserDefaults.standard.set(inputUID, forKey: "inputUID") }
    }
    @Published var recoveryTiming: RecoveryTiming {
        didSet { UserDefaults.standard.set(recoveryTiming.rawValue, forKey: "recoveryTiming") }
    }
    @Published var recoveryCustomSeconds: Int {
        didSet { UserDefaults.standard.set(recoveryCustomSeconds, forKey: "recoveryCustomSeconds") }
    }
    @Published var showIdleIndicator: Bool {
        didSet {
            UserDefaults.standard.set(showIdleIndicator, forKey: "showIdleIndicator")
            updateIdleIndicator()
        }
    }
    @Published var allowEditorPaste: Bool {
        didSet { UserDefaults.standard.set(allowEditorPaste, forKey: "allowEditorPaste") }
    }

    private static let inactivity = Duration.seconds(300)
    private let microphone = Microphone()
    private let overlay = DictationOverlay()
    private let editorPaste = EditorPaste()
    private var engine: SpeechEngine?
    private var insertionRoute = InsertionTarget.Route.copyOnly(.noEditableFocus)
    private var recording: Task<Void, Never>?
    private var idleTimer: Task<Void, Never>?
    private var securityWatch: Task<Void, Never>?
    private var pasteReviewExpiry: Task<Void, Never>?
    private var listening = false
    private var inputInterrupted = false
    private lazy var focusObserver = FocusObserver { [weak self] in self?.focusedFieldChanged() }
    private lazy var recovery = RecoveryPanel { [weak self] detail in
        self?.message = detail.map { "Dictation copied. \($0)" } ?? "Dictation copied."
    }
    private var pressure: DispatchSourceMemoryPressure?
    private var discardEngineWhenDone = false
    private lazy var shortcut = GlobalShortcut { [weak self] in self?.handle($0) }
    private lazy var fnKey = FnKeyMonitor { [weak self] in self?.handleFn($0) }
    private let fnClockStart = ContinuousClock.now
    private var fnGesture = FnGesture()
    private var fnHold: Task<Void, Never>?
    private var openSettings: (() -> Void)?

    override init() {
        let prefs = UserDefaults.standard
        model = prefs.string(forKey: "speechModel").flatMap(SpeechModel.init(rawValue:)) ?? .nemotron
        mode = prefs.string(forKey: "dictationMode").flatMap(DictationMode.init(rawValue:)) ?? .smart
        shortcutPreset = prefs.string(forKey: "shortcutPreset").flatMap(ShortcutPreset.init(rawValue:)) ?? .functionKey
        toggleShortcut = prefs.bool(forKey: "toggleShortcut")
        inputUID = prefs.string(forKey: "inputUID") ?? ""
        recoveryTiming = prefs.string(forKey: "recoveryTiming").flatMap(RecoveryTiming.init(rawValue:)) ?? .fiveSeconds
        let savedSeconds = prefs.object(forKey: "recoveryCustomSeconds") as? Int ?? RecoveryTiming.defaultCustomSeconds
        recoveryCustomSeconds = RecoveryTiming.clampedCustomSeconds(savedSeconds)
        showIdleIndicator = prefs.object(forKey: "showIdleIndicator") as? Bool ?? true
        allowEditorPaste = prefs.bool(forKey: "allowEditorPaste")
        super.init()
    }

    func activate(openSettings: @escaping () -> Void) {
        self.openSettings = openSettings
        refreshPermissions()
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(interrupt), name: NSWorkspace.willSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(interrupt), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        workspace.addObserver(self, selector: #selector(resume), name: NSWorkspace.didWakeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(resume), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        workspace.addObserver(self, selector: #selector(applicationChanged(_:)), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(audioChanged(_:)),
                                               name: .AVAudioEngineConfigurationChange, object: nil)
        let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        pressure.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.phase == .idle { self.unload() } else { self.discardEngineWhenDone = true }
            }
        }
        pressure.resume()
        self.pressure = pressure
    }

    func deactivate() {
        shortcut.stop()
        interrupt()
        overlay.close()
    }

    func registerShortcut() {
        let registered = shortcut.start(preset: shortcutPreset)
        guard shortcutPreset == .functionKey else {
            needsInputMonitoring = false
            shortcutReady = registered
            return
        }

        let inputAllowed = CGPreflightListenEventAccess()
        needsInputMonitoring = !inputAllowed
        if !inputAllowed { fnKey.stop() }
        // The optional Carbon Escape binding must never block Fn.
        shortcutReady = inputAllowed && fnKey.start()
    }

    func requestInputMonitoring() {
        if !CGPreflightListenEventAccess() { _ = CGRequestListenEventAccess() }
        registerShortcut()
        if needsInputMonitoring,
           let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(settings)
        }
    }

    func refreshAudioInputs() { audioInputs = AudioInput.available() }

    func dictateToCopy() {
        if phase == .recording { stop() }
        else if phase == .idle { start(copyOnly: true) }
    }

    func reviewUnconfirmedPaste() {
        guard let text = unconfirmedPaste, !InsertionTarget.secureInputIsActive() else { return }
        clearPasteReview()
        recovery.show(text, heading: "Dictation", detail: InsertionTarget.CopyReason.writeUnconfirmed.detail,
                      autoCancelAfter: recoveryTiming.duration(customSeconds: recoveryCustomSeconds))
    }

    private func clearPasteReview() {
        pasteReviewExpiry?.cancel()
        pasteReviewExpiry = nil
        unconfirmedPaste = nil
    }

    func refreshPermissions() {
        microphoneAllowed = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        accessibilityAllowed = AXIsProcessTrusted()
        registerShortcut()
        updateIdleIndicator()
    }

    func repositionIndicator() { overlay.reposition() }

    private func updateIdleIndicator() {
        let ready = microphoneAllowed && model.isInstalled()
        overlay.configureIdle(visible: showIdleIndicator, ready: ready) { [weak self] in
            guard let self, phase == .idle else { return }
            if ready { start() } else { openSettings?() }
        }
    }

    func requestMicrophone() {
        AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
            Task { @MainActor in
                self?.refreshPermissions()
                if !granted {
                    self?.message = "Enable Oz Dictate in System Settings → Privacy & Security → Microphone."
                }
            }
        }
    }

    func requestAccessibility() {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        refreshPermissions()
    }

    @objc private func interrupt() {
        fnKey.stop()
        if shortcutPreset == .functionKey { shortcutReady = false }
        cancel()
        editorPaste.restoreClipboard()
        recovery.hide()
        if phase == .idle { unload() } else { discardEngineWhenDone = true }
    }

    @objc private func resume() { refreshPermissions() }

    @objc private func applicationChanged(_: Notification) {
        if phase == .idle { repositionIndicator() }
        guard let app = NSWorkspace.shared.frontmostApplication else { return }
        if allowEditorPaste { InsertionTarget.prepareEditor(app) }
        guard phase == .recording || phase == .finishing else { return }
        if case .insert(let target) = insertionRoute, target.pid != app.processIdentifier {
            insertionRoute = .copyOnly(.destinationChanged)
        }
        focusObserver.watch(pid: app.processIdentifier)
        focusedFieldChanged()
    }

    private func focusedFieldChanged() {
        guard phase == .recording || phase == .finishing else { return }
        if InsertionTarget.secureInputIsActive() {
            blockSecureInput()
        } else if case .insert(let target) = insertionRoute, target.focusHasChanged() {
            insertionRoute = .copyOnly(.destinationChanged)
        }
    }

    @objc private nonisolated func audioChanged(_ notification: Notification) {
        guard let source = notification.object as? AVAudioEngine else { return }
        let identifier = ObjectIdentifier(source)
        Task { @MainActor [weak self] in
            guard let self, phase == .recording || phase == .finishing,
                  microphone.isCapturing(from: identifier) else { return }
            inputInterrupted = true
            if phase == .recording { stop(drainAudio: false) }
            else { microphone.stop() }
        }
    }

    private func handle(_ event: GlobalShortcut.Event) {
        switch event {
        case .pressed:
            if phase == .idle { start() }
            else if toggleShortcut && phase == .recording { stop() }
        case .released:
            if !toggleShortcut && phase == .recording { stop() }
        case .cancel:
            cancel()
        }
    }

    private func handleFn(_ event: FnKeyMonitor.Event) {
        guard shortcutPreset == .functionKey else { return }
        if event == .pressed {
            applyFn(fnGesture.pressed(at: fnClockStart.duration(to: .now)))
            return
        }

        fnHold?.cancel()
        fnHold = nil
        switch event {
        case .pressed:
            break
        case .released:
            applyFn(fnGesture.released(at: fnClockStart.duration(to: .now)))
        case .chord:
            applyFn(fnGesture.chordUsed())
        case .cancel, .interrupted:
            cancel()
        }
    }

    private func applyFn(_ action: FnGesture.Action?) {
        switch action {
        case .waitForHold:
            fnHold = Task { [weak self] in
                do { try await Task.sleep(for: FnGesture.holdDelay) } catch { return }
                guard let self else { return }
                fnHold = nil
                applyFn(fnGesture.held())
            }
        case .startHold, .startLocked:
            if phase == .idle { start() }
            if phase != .recording { resetFnGesture() }
        case .finish:
            if phase == .recording { stop() }
        case .cancel:
            cancel()
        case nil:
            break
        }
    }

    private func resetFnGesture() {
        fnHold?.cancel()
        fnHold = nil
        fnGesture.reset()
    }

    private static let secureMessage = "Dictation is paused while secure keyboard entry is active."

    private var recordingLabel: String {
        if !listening { return "Starting microphone…" }
        if fnGesture.isLocked { return "Listening · tap Fn to finish" }
        return engine == nil ? "Listening · loading model…" : "Listening"
    }

    private func showRecording(preview: String? = nil) {
        overlay.show(recordingLabel, preview: preview, finish: { [weak self] in self?.stop() },
                     cancel: { [weak self] in self?.cancel() })
    }

    private func start(copyOnly: Bool = false) {
        clearPasteReview()
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            message = "Allow microphone access in Dictation Settings."
            overlay.showBriefly(message)
            return
        }
        let route = InsertionTarget.probe(allowEditorPaste: allowEditorPaste)
        if case .secure = route {
            blockSecureInput()
            return
        }
        insertionRoute = copyOnly ? .copyOnly(.requested) : route

        guard model.isInstalled(), let id = session.begin() else {
            insertionRoute = .copyOnly(.noEditableFocus)
            message = SpeechFailure.missingModel.localizedDescription
            overlay.showBriefly(message)
            return
        }

        do {
            listening = false
            inputInterrupted = false
            let device: AudioInput?
            if inputUID.isEmpty {
                device = nil
            } else {
                refreshAudioInputs()
                guard let selected = audioInputs.first(where: { $0.id == inputUID }) else {
                    session.end(id)
                    insertionRoute = .copyOnly(.noEditableFocus)
                    message = "The selected microphone is unavailable. Choose another input."
                    overlay.showBriefly(message)
                    return
                }
                device = selected
            }
            let stream = try microphone.start(device: device, ready: { [weak self] in
                Task { @MainActor in
                    guard let self, self.session.id == id, self.phase == .recording else { return }
                    self.listening = true
                    self.showRecording()
                }
            })
            recovery.hide()
            idleTimer?.cancel()
            discardEngineWhenDone = false
            showRecording()
            // Start the microphone before registering optional focus notifications.
            focusObserver.watch(pid: NSWorkspace.shared.frontmostApplication?.processIdentifier)
            securityWatch = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
                    guard let self, session.id == id else { return }
                    if IsSecureEventInputEnabled(), InsertionTarget.secureInputIsActive() {
                        blockSecureInput()
                        return
                    }
                }
            }
            let selected = model
            let mode = mode
            let date = Date.now
            let saving = history.saving
            recording = Task { await recognize(stream, id: id, using: selected, mode: mode, date: date, saving: saving) }
        } catch {
            session.end(id)
            insertionRoute = .copyOnly(.noEditableFocus)
            message = error.localizedDescription
            overlay.showBriefly(message)
        }
    }

    private func stop(drainAudio: Bool = true) {
        guard session.finish() else { return }
        if drainAudio { microphone.finish() }
        else { microphone.stop() }
        overlay.show("Finishing dictation…", cancel: { [weak self] in self?.cancel() })
    }

    private func cancel() {
        clearPasteReview()
        resetFnGesture()
        guard session.cancel() else {
            if phase == .idle { recovery.hide() }
            return
        }
        microphone.stop()
        insertionRoute = .copyOnly(.noEditableFocus)
        recording?.cancel()
        overlay.hide()
        message = "Dictation cancelled."
    }

    private func blockSecureInput() {
        cancel()
        editorPaste.restoreClipboard()
        message = Self.secureMessage
        overlay.showBriefly(message)
    }

    private func recognize(_ stream: Microphone.AudioStream, id: UUID, using model: SpeechModel,
                           mode: DictationMode, date: Date, saving: HistorySaving) async {
        var partial = ""
        var lastMemoryCheck = ContinuousClock.now
        defer {
            if session.end(id) {
                microphone.stop()
                securityWatch?.cancel()
                securityWatch = nil
                focusObserver.stop()
                insertionRoute = .copyOnly(.noEditableFocus)
                recording = nil
                resetFnGesture()
                if discardEngineWhenDone { unload() } else { scheduleUnload() }
            }
        }

        do {
            if engine == nil { engine = try await SpeechEngine.load(model) }
            try Task.checkCancellation()
            guard let engine else { return }
            try await engine.reset(saveAudio: saving == .recordings)
            try checkMemory()
            if phase == .recording, listening { showRecording() }
            for try await chunk in stream {
                if let update = try await engine.ingest(chunk) {
                    partial = update
                    if mode == .live, phase == .recording, listening, !partial.isEmpty {
                        showRecording(preview: partial)
                    }
                }
                if lastMemoryCheck.duration(to: .now) >= .seconds(1) {
                    try checkMemory()
                    lastMemoryCheck = .now
                }
            }
            try Task.checkCancellation()
            let raw = try await engine.finish()
            let audio = await engine.takeHistoryAudio()
            await reset(engine)
            try Task.checkCancellation()
            let interrupted = inputInterrupted
            if let text = await deliver(raw, mode: mode, id: id, interrupted: interrupted), saving != .off {
                await history.save(id: id, date: date, transcript: text, isPartial: interrupted, audio: audio)
            }
        } catch {
            microphone.stop()
            session.finish()
            var audio: DictationAudio?
            if let engine {
                if let failure = error as? SpeechFailure, [.audioBacklog, .audioConversion].contains(failure),
                   !Task.isCancelled, let finished = try? await engine.finish(), !finished.isEmpty {
                    partial = finished
                }
                audio = await engine.takeHistoryAudio()
                await reset(engine)
            }
            if !Task.isCancelled {
                let reason = (error as? SpeechFailure)?.errorDescription ?? "Local recognition failed. Check the installed model."
                if let text = await deliver(partial, mode: mode, id: id, interrupted: true, failure: reason), saving != .off {
                    await history.save(id: id, date: date, transcript: text, isPartial: true, audio: audio)
                }
            }
        }
    }

    private func reset(_ engine: SpeechEngine) async {
        do { try await engine.reset() } catch { discardEngineWhenDone = true }
    }

    private func checkMemory() throws {
        if let bytes = ProcessMemory.footprint(), bytes >= ProcessMemory.targetBytes {
            discardEngineWhenDone = true
            throw SpeechFailure.memoryBudget
        }
    }

    private func deliver(_ raw: String, mode: DictationMode, id: UUID,
                         interrupted: Bool, failure: String? = nil) async -> String? {
        guard !Task.isCancelled else { return nil }
        guard !InsertionTarget.secureInputIsActive() else { blockSecureInput(); return nil }
        guard session.claimDelivery(for: id) else { return nil }
        let raw = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            message = failure ?? (interrupted ? "Microphone changed before speech was captured." : "No speech recognized.")
            overlay.showBriefly(message)
            return nil
        }
        let text = interrupted ? raw : TranscriptCleanup.apply(raw, mode: mode)
        guard !text.isEmpty else {
            message = "No words after Smart cleanup."
            overlay.showBriefly(message)
            return nil
        }
        var reason: InsertionTarget.CopyReason?
        if !interrupted {
            switch insertionRoute {
            case .insert(let target):
                let delivery = await target.insert(text, using: editorPaste)
                guard !Task.isCancelled, !InsertionTarget.secureInputIsActive() else {
                    if !Task.isCancelled { blockSecureInput() }
                    return nil
                }
                switch delivery {
                case .inserted:
                    overlay.hide()
                    message = "Dictation inserted."
                    return text
                case .pasteSent:
                    unconfirmedPaste = text
                    message = "Paste sent. If the text is missing, choose Review Last Paste in the menu."
                    overlay.showBriefly("Paste sent to editor")
                    pasteReviewExpiry = Task { [weak self] in
                        do { try await Task.sleep(for: .seconds(30)) } catch { return }
                        self?.clearPasteReview()
                    }
                    return text
                case .copyOnly(let copyReason): reason = copyReason
                }
            case .copyOnly(let copyReason): reason = copyReason
            case .secure: return nil
            }
        }
        overlay.hide()
        guard !InsertionTarget.secureInputIsActive() else {
            message = Self.secureMessage
            return nil
        }
        let detail = reason?.detail
        message = interrupted ? "Recording interrupted. Review the text captured so far." : detail ?? "Dictation ready to copy."
        recovery.show(text, heading: interrupted ? "Partial dictation" : "Dictation",
                      detail: detail, autoCancelAfter: recoveryTiming.duration(customSeconds: recoveryCustomSeconds))
        return text
    }

    private func scheduleUnload() {
        idleTimer?.cancel()
        guard engine != nil else { return }
        idleTimer = Task { [weak self] in
            do { try await Task.sleep(for: Self.inactivity) } catch { return }
            self?.unload()
        }
    }

    private func unload() {
        idleTimer?.cancel()
        idleTimer = nil
        engine = nil
    }
}
