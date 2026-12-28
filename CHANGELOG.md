# Changelog

## 0.4.2

- Verify the foreground editor before blocking dictation for a system-wide Secure Input flag.
- Improve text insertion into VS Code and Codex when an editable field reports limited caret information. Offer **Review Last Paste** when an editor cannot confirm insertion.
- Remove standalone and repeated hesitation sounds in Smart cleanup even when the recognizer omits commas.

## 0.4.1

- Check for signed app updates from Settings or the menu bar. Background checks are opt-in, and installation requires approval.
- Explain how to restore stale macOS permissions when moving from an older local build.
- Verify signing identity continuity against the previous public release during packaging.

## 0.4.0

- Prepare the public release under the Oz Dictate name and keep compatibility with the existing local history and model folders.
- Include a privacy policy and manifest. Use private file permissions for new history entries and skip redirected files.
- Verify each downloaded model file with SHA-256 and require release bundles to pass a signature and privacy check.

## 0.3.5

- Add an opt-in paste mode for verified editable fields in Visual Studio Code and Codex.

## 0.3.4

- Preserve audio frames recorded before Finish when the microphone driver delivers its final buffer late.
- Verify more editor selection formats and explain when dictation is offered for copying.

## 0.3.3

- Set a custom 1–60 second auto-cancel delay for the Copy pop-up in Settings.

## 0.3.2

- Keep the app in the Dock while it runs and reopen the dashboard when its icon is clicked.
- Show an optional floating indicator that can start dictation without taking focus from the current editor.
- Report Input Monitoring separately from Accessibility and initialize Fn independently of the Escape shortcut.

## 0.3.1

- Add an icon to the macOS app bundle.

## 0.3.0

- Open a History dashboard with optional local transcripts and recordings, playback, copy, and delete.
- Add a Quit command to the waveform menu and dashboard.

## 0.2.0

- Record when no editable field can be verified and recover the full transcript in a timed Copy and Cancel pop-up.
- Cancel from the recording indicator or shortcut and reject late results from cancelled sessions.
- Select a microphone per app, show Listening after audio arrives, and keep an uninterrupted sample-rate converter across buffers.

## 0.1.1

- Open and reopen the setup window directly from Finder.
- Hold Fn to dictate, double-tap to lock recording, and tap once to finish.

## 0.1.0

- Initial Apple Silicon menu bar app with Parakeet and Nemotron local streaming recognition.
- Global hold and toggle shortcuts, cancellation, live preview and original-field insertion.
- Conservative text cleanup, transient recovery, pinned model installation and benchmark tooling.
