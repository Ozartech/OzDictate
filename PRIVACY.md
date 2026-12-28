# Privacy

Oz Dictate processes speech on your Mac. The app has no account, advertising, analytics, or speech upload. The app’s privacy manifest describes its data collection. Software downloads, update checks, text insertion, clipboard actions, and support reports have the separate effects described below.

## Microphone and keyboard permissions

- **Microphone** records audio when you start a dictation. The speech model processes that audio on this Mac.
- **Accessibility** lets the app identify the field you were editing and insert the finished text there. It checks the original editor and window, and checks the selection when the editor exposes it. It checks for secure input and does not fetch the surrounding document text.
- **Input Monitoring** is used for the optional Fn / Globe shortcut. The app reads key event codes and modifiers to recognize the shortcut and distinguish it from other Fn combinations. It does not store a typing history. Choose a different shortcut to use dictation without the Fn listener.

Manage these permissions in macOS **System Settings → Privacy & Security**.

## History, storage, and deletion

**Save locally** is off by default. If enabled, History stores finished transcripts and, if selected, up to the first 30 minutes of audio per recording. Cancelled sessions are discarded. History keeps up to 14 days and 512 MB, with limits applied when the history is opened or updated. Use **Delete** on an entry to remove its transcript and saved audio. Switching saving off stops future entries.

History and downloaded models are in separate folders under `~/Library/Application Support/Open Whisper`. That folder name preserves compatibility with earlier versions. The app stores preferences separately using macOS preferences. Local history uses regular files inside a private directory. Mac backups, disk encryption, and other software with access to your account are managed outside the app. Deleting a history entry removes the app’s copy.

## Clipboard and other apps

Direct insertion uses Accessibility. With **Paste into VS Code and Codex** enabled, Oz Dictate asks Codex to expose its focused editor to macOS Accessibility. A paste temporarily writes the finished text to the clipboard on this Mac and restores the previous contents if the app still owns the temporary item. Clipboard managers may see the text. A deliberate **Copy** action puts the text on the system clipboard. Once text is inserted or copied, the receiving app, your clipboard settings, and any services you use there determine how it is handled.

## Downloads and support

**Check for Updates…** contacts GitHub to check the signed update feed and, if you approve an installation, download the signed app update. Automatic checks are off until you enable them in Settings. GitHub and its delivery providers receive ordinary request information such as your IP address. The updater has system profiling disabled and sends no audio, transcripts, or model data. You can dictate with update checks turned off. [GitHub privacy statement](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement).

The separate model installer downloads pinned model files from Hugging Face and verifies their integrity. The provider and its delivery infrastructure receive ordinary request information, such as an IP address and requested file. The app can dictate offline after the model is installed. [Hugging Face privacy policy](https://huggingface.co/privacy).

Public issues and private vulnerability reports go through GitHub. Share synthetic examples and keep personal speech, transcripts, and documents out of reports. For privacy questions, use the repository’s [support and reporting guidance](SECURITY.md#report-a-vulnerability). [GitHub privacy statement](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement).
