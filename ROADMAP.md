# Roadmap

See the [dictation enhancement plan](Documentation/DICTATION-ENHANCEMENTS.md) for the live-audio audit, Wispr Flow comparison and release gates.

## Initial gate

- Build and package the local menu bar app. Benchmark both streaming engines on the target Mac.
- Check press/release and toggle flows, cancellation, the recording indicator, secure fields and draft recovery in a logged-in macOS session.
- Measure the packaged app across TextEdit, a browser textarea, Codex or another Electron editor, and a secure field. Exercise sleep, disconnecting the selected input and repeated dictation.
- Verify warm short dictation finalization below 1 second, active footprint below 5 GB, unloaded idle footprint below 250 MB, idle CPU below 1%, and zero runtime connections. The 99% safe insertion reliability and comparable Wispr Flow accuracy targets require a broader acceptance suite.

## Replacement gate

- Evaluate a compact on-device MLX cleanup model. Measure latency and fidelity for spoken corrections, names, numbers, identifiers, paths and prohibitions before enabling it by default. Keep raw recovery when processing fails.
- Add explicit personal vocabulary, a Whisper fallback and an in-app microphone selector. Benchmark vocabulary behavior and Bluetooth capture.
- Evaluate application profiles, snippets, voice formatting commands, selection editing, optional local history and multilingual modes.
- Sign and notarize a distribution build and test it in daily use before replacing the existing dictation app.
