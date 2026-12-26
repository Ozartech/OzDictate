# Privacy and security

See the [privacy policy](PRIVACY.md) for a user-facing description of data, permissions, and deletion.

The app processes microphone audio and transcripts in memory. History is off by default. If enabled, finished transcripts and optional audio are saved in the app’s local data folder. Cancelled sessions are discarded. History is pruned to 14 days and 512 MB when opened or updated. UserDefaults stores the app’s settings. Recognition is local, and the app uses no telemetry. Build tools and the standalone model installer access the internet for pinned dependencies and model files.

The notarized app uses Sparkle to check GitHub for signed application updates on request, with optional background checks. Sparkle verifies the signed feed and its bundle identifier, and verifies update archives before extraction. The updater has system profiling and automatic installation disabled. Local builds omit the updater configuration.

Automatic text insertion uses macOS Accessibility. Oz Dictate checks the active window and field for protected content at the start and end of dictation. System-wide Secure Input blocks dictation when the app cannot verify a regular editable field in the foreground. The app writes directly to the original field's verified selection and does not read the document or surrounding text. Some web or custom editors expose insufficient Accessibility attributes, in which case insertion is offered as a draft.

The default insertion path does not use the clipboard. With **Paste into VS Code and Codex** enabled, the app snapshots the previous clipboard in memory, stages the transcript as a transient item limited to this Mac, and posts one Paste keystroke to the original app. It verifies the same editable element and window before posting. If the editor exposed a selection at the start, the same selection must still be visible. When there is no confirmation of insertion, the app offers the transcript and asks the user to check the editor before copying. The app restores the old clipboard locally only while it still owns the temporary entry and skips automatic paste if it cannot snapshot the clipboard. Clipboard managers can still see the temporary text. A deliberate **Copy** action in the pop-up or History replaces the system clipboard. Copy-only results and interrupted drafts live in the pop-up until copied, cancelled, replaced, expired, or cleared by sleep or session resignation.

Installer downloads use HTTPS and pinned revisions. Every file is verified with SHA-256 before installation. The same-user model directory is trusted after installation. There are no user-supplied code hooks or model-loading scripts. FluidAudio debug logs are suppressed to keep speech out of diagnostics. The local test build uses ad hoc signing. Dictation requires macOS Microphone permission. Verified automatic insertion also uses Accessibility permission. macOS can also require Input Monitoring for the standalone Fn key. The optional Fn listener observes modifier changes and whether another key is pressed with Fn. It reads no typed characters and retains only timing and gesture state. The listener is removed when a different shortcut is selected.

## Report a vulnerability

Submit a private report through [GitHub Security Advisories](https://github.com/Ozartech/OzDictate/security/advisories/new) when private vulnerability reporting is available. If the form is unavailable, contact a repository maintainer through an existing private channel.

Include the affected version or commit, macOS version, impact, and the smallest synthetic reproduction. Keep security details, credentials, personal recordings, transcripts, and private documents out of public issues. Maintainers will use the private report to coordinate triage, a fix, and disclosure.

This project prioritizes its latest release and current `main` branch for security fixes.
