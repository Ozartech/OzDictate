# Oz Dictate

Oz Dictate is an open-source, offline English dictation app for Apple Silicon Macs from Ozartech. It transcribes while you speak and inserts the finished text into the original field when macOS confirms the destination is still safe.

## Download and update

Download the signed Mac ZIP from [GitHub Releases](https://github.com/Ozartech/OzDictate/releases/latest). Unzip it and move **Oz Dictate.app** to **Applications** before opening it. For an update, quit the running app, replace the copy in **Applications**, and open the replacement there. Models, settings, and any saved history live separately. An app update with the same model revisions can use the models you already downloaded.

Starting with version 0.4.1, use **Check for Updates…** in Settings or the menu bar. You can opt in to background checks in Settings. The app asks before installing an update. If you are on 0.4.0 or earlier, install 0.4.1 from GitHub once to get the updater.

### If macOS shows a permission is enabled but it still fails

Moving from a locally built copy or an older **Open Whisper** test app can require approving the official **Oz Dictate** copy once. Quit both copies and open **Oz Dictate** from **Applications**. In the app’s Settings, check which permission needs attention. In **System Settings → Privacy & Security**, turn the affected permission off and on for Oz Dictate. If an older entry still appears under **Accessibility** or **Input Monitoring**, remove just that entry and add **Applications → Oz Dictate.app**. For **Microphone**, use **Allow Microphone** in the app to trigger a prompt when macOS offers one. Quit and reopen after changing permissions. [Apple’s guide to how macOS recognizes signed apps](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements/).

## Build and run

The first build needs Xcode with Swift 6.2 or later, Git, Python 3.9 or later, and internet access for the pinned build dependency and model download. The current build is verified on macOS 26.6.2. The package sets macOS 15 as its deployment target.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcrun swift package resolve
./Scripts/install-models.py nemotron
./Scripts/build-app.sh
open "dist/Oz Dictate.app"
```

The installer puts models in `~/Library/Application Support/Open Whisper/Models`. Install `parakeet` with the same command to use the alternate engine. Both models remain available offline after installation. The default build is ad hoc signed for local testing. A maintainer building a distributable copy should follow the [release checklist](Documentation/OPEN-SOURCE-RELEASE.md).

Open the app to see **History** and **Settings**. Click the Dock icon to reopen the dashboard or the menu bar waveform to jump to either view. Choose **Quit Oz Dictate** from the menu or dashboard to exit. Closing the window leaves dictation available. Use **Allow Microphone** to record and **Allow Accessibility** to insert into other apps. **Fn / Globe** also needs macOS **Input Monitoring**. Open that permission pane from the app’s Settings, enable the app, and quit and reopen it if macOS asks.

- Hold **Fn** to dictate. Begin speaking when the indicator reads **Listening**, then release to finish.
- Double-tap **Fn** to lock recording. Tap it once to finish. **Control–Option–Esc** or the visible **Cancel** button cancels a session.
- Click the floating **Ready** indicator to start dictating into the current editor or recover the text with **Copy**. Use **Cancel** to discard a recording or **Finish** to transcribe it. Hide the idle indicator in Settings to show status only during dictation and errors.
- Use **Dictate to Copy** in setup or the menu for an explicit copy-only session.
- **Control–Option–Space** and its Shift variant are available in setup. For either combination, **Press to start and stop** switches from hold to toggle.

Enable **Settings → Paste into VS Code and Codex** if direct insertion fails in those apps. The app briefly uses the system clipboard only after confirming the original editable field and window still have focus. It checks the selection when the editor exposes it and restores the clipboard if it still owns the temporary item. The setting is off by default. If you see **Paste sent to editor** and the text is missing, use **Review Last Paste** in the menu within 30 seconds.

Choose **System Default** or a specific input in the **Microphone** picker. The choice applies to this app. If tapping Fn also opens Apple Dictation, the Character Viewer, or an input-source switcher, change **System Settings → Keyboard → Press fn key to** (or **Press Globe key to**) to **Do Nothing**.

- **Smart cleanup** trims standalone hesitation sounds such as “um” and “um um um.” It keeps the speech model’s punctuation and capitalization.
- **Live preview** shows interim words in the recording indicator while you speak and inserts the final transcript on completion.
- **Raw** inserts the speech model’s final output directly.

When there is no editable field, safe insertion fails, or you dictate to copy, a pop-up shows the full transcript. Select **Copy** to put it on the clipboard or **Cancel** to discard it. A translucent progress bar behind Cancel shows the time remaining. The pop-up closes after five seconds by default. Under **Settings → Copy pop-up auto-cancel**, choose three seconds, a custom delay from 1 to 60 seconds, or **Until I close it**. Hovering or focusing the pop-up pauses the countdown. An audio interruption can show a partial transcript for review.

## Dictation history

In **History**, choose **Transcripts only** or **Transcripts and audio** under **Save locally**. Saving is off by default. Once enabled, completed dictations appear with their dates, transcript, Copy and Delete controls, and audio playback when a recording was saved. Turning saving off stops new entries. Previously saved entries can still be viewed or deleted.

History is stored locally, with up to 14 days and 512 MB kept. Audio playback covers up to the first 30 minutes of each saved recording. Cancelled sessions are discarded.

## Contributing and licenses

See [Contributing](CONTRIBUTING.md) for development and issue reporting, the [privacy policy](PRIVACY.md) for local data handling, and the [security policy](SECURITY.md#report-a-vulnerability) to report vulnerabilities. The app source is covered by [Apache License 2.0](LICENSE). The separately downloaded models and bundled dependencies have [their own terms](THIRD_PARTY_NOTICES.md).

For development commands and current measurements, see [Benchmark results](Documentation/BENCHMARKS.md). [Architecture](ARCHITECTURE.md), [decisions](DECISIONS.md) and [roadmap](ROADMAP.md) describe current behavior and acceptance gates.
