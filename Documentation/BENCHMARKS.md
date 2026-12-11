# Benchmarks and verification

## Apple M4 Pro, 24 GB

Measured on December 3, 2026 with macOS 26.6.2, Xcode 26.6 (17F113) and FluidAudio v0.18.5. The release benchmark used 40 files, one per speaker, from LibriSpeech test-clean (361.955 seconds, 943 reference words). The benchmark delivered 100 ms PCM chunks to the app’s speech engine. Three of those files (29.62 seconds total) were also replayed at real-time speed. Each model produced text before the final audio buffer on every file.

| Measurement | Parakeet Unified 320 ms | Nemotron Streaming 560 ms |
| --- | ---: | ---: |
| Aggregate word error rate, 40 files | 2.23% (21 / 943) | 2.23% (21 / 943) |
| Audio seconds per processing second, excluding model load | 11.9× | 45.1× |
| Median first partial, paced subset | 1.32 s | 1.22 s |
| Median / maximum ASR finalization, paced subset | 14 / 14 ms | 18 / 30 ms |
| Sampled peak benchmark process footprint, 40 files | 47 MB | 101 MB |
| Process footprint 2 s after releasing model, 40 files | 34 MB | 63 MB |
| Process CPU time, 40 files including model load | 8.22 s | 5.72 s |
| Observed model load, 40-file run / subsequent warm-cache run | 9.88 / 0.11 s | 10.96 / 0.15 s |
| Verified assets | 608.3 MB | 625.9 MB |

Nemotron is the default because it produced partial text slightly earlier in the paced subset and processed the full sample about 3.8× faster at the same aggregate error rate. The comparison is a small clean-read sample. It does not establish accuracy for spontaneous dictation, technical terms, accents or noisy environments.

Both benchmark runs completed while a macOS process policy blocked outgoing IP connections. A test connection from the same policy failed. This verifies the local inference path with no reachable external service. The quoted process footprint and CPU figures exclude system Core ML services, other processes, and the UI and microphone paths. The warm-cache figures describe a fresh process reusing system Core ML caches.

## Packaged app

The locally signed arm64 bundle is approximately 6.5 MB, and the two installed models use 1.234 GB combined. Five one-second samples from the launched menu bar process showed 0.0% reported CPU and 57.6 MiB resident memory after startup, before a model was loaded.

Six automated tests cover cleanup and preservation of technical text, raw/live modes, verified model setup prerequisites, the storage manifest, and owned PCM buffers. The app compiled and launched, and the release build completed the file-fed streaming benchmark. Both global shortcuts registered successfully. An exclusive registration probe could claim both shortcuts when Open Whisper was stopped and was rejected for both while the packaged app was running. Interactive microphone capture, permission prompts, cross-app insertion, secure fields, Bluetooth and the five-minute timeout in a live app session require hands-on verification. The corpus benchmark measures recognizer finalization only.

## Reproduce

Run from the project root after dependency resolution. Use the official [LibriSpeech test-clean archive](https://www.openslr.org/12), whose SHA-256 here was `39fde525e59672dc6d1551919b1478f724438a95aa55f874b576be21967e6c23`. Fixtures and transcripts are kept outside Git.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcrun swift test --jobs 4
python3 Scripts/prepare-benchmark.py /path/to/test-clean.tar.gz /tmp/openwhisper-benchmark
./Scripts/install-models.py parakeet nemotron
xcrun swift build -c release --product whisper-benchmark --jobs 4
bin="$(xcrun swift build -c release --show-bin-path)/whisper-benchmark"
models="$HOME/Library/Application Support/Open Whisper/Models"
policy='(version 1) (allow default) (deny network-outbound (remote ip "*:*"))'
for model in parakeet nemotron; do
    /usr/bin/sandbox-exec -p "$policy" "$bin" "$model" "$models" /tmp/openwhisper-benchmark/references.tsv
    /usr/bin/sandbox-exec -p "$policy" "$bin" "$model" "$models" /tmp/openwhisper-benchmark/paced.tsv --paced
done
```

## 0.1.1 launch and shortcut verification

The previous bundle was running after Finder launch without a normal window. The signed 0.1.1 build launched with a visible setup window on macOS 26.6.2. All 11 tests passed, including five tests for Fn hold, double-tap, unlock, chord handling and interruption. Physical Fn delivery, permission prompts and microphone-to-editor behavior remain part of the permission-dependent acceptance run.

## Live app acceptance on December 4, 2026

Tested the signed 0.1.1 bundle on the 24 GB M4 Pro with macOS 26.6.2. macOS showed Microphone, Accessibility and Input Monitoring enabled. The default input was a Bluetooth AirPods microphone. The test used a blank TextEdit document and a disposable AppKit window containing two regular fields and one secure field.

| Check | Result |
| --- | --- |
| Fn hold and release | A full test sentence appeared in TextEdit. An earlier run produced only the end of the sentence. |
| Fn double-tap lock and single-tap finish | Full test sentences appeared in the regular AppKit field after the hands-free trials with Live preview selected. Some attempts produced partial or empty text. |
| Secure field | The field remained empty, and Open Whisper reported that dictation was paused during secure keyboard entry. |
| Microphone shutdown | Core Audio reported Open Whisper's input active during a live trial and stopped after finalization. It remained stopped through the observed secure-field check. |
| Cancellation | The phrase intended for cancellation reached the regular field during the test. Cancellation did not pass live acceptance. The order of the physical release and cancellation keys was not independently captured. |
| Changed destination and draft recovery | Attempts produced text in the original regular field. A recovery draft was not observed. The exact timing of the focus change relative to finishing the recording remains unverified. |
| Active memory | Peak process physical footprint was observed around 84 MB. Peak resident memory was 675 MiB. These counters describe the Open Whisper process. |
| Five-minute model unload | Eight Core ML model mappings dropped to zero in the first sample after the five-minute idle mark. Physical footprint dropped from 75.7 MB to 31.4 MB. |
| Idle CPU and network | CPU was 0.0% in sampled quiet intervals. No IP sockets were observed in 387 process samples, including active dictation, or in the separate unload measurements. |
| Automated tests | All 11 tests passed again. |

The in-flight preview display, release-to-insertion latency, browser and Electron insertion, sleep and audio-device disconnection remain open. Browser automation rejected opening the local fixture URL, so the compatibility trial used the disposable AppKit fixture. Repeated insertion in two apps establishes basic interoperability. The broader 99% reliability target remains open.

The test restored the original Smart cleanup mode and left Fn / Globe selected.

## 0.2.0 recovery and audio verification on December 10, 2026

All 15 automated tests passed. The added tests cover cancellation during finalization, rejection of duplicate and stale results, pause and expiry of the recovery countdown, continuous audio with irregular callback sizes at 24, 44.1 and 48 kHz, a stereo input converted to 16 kHz mono, format changes, and a single end-of-stream drain.

An offline replay used the same eight synthetic 48 kHz phrases and 4,096-frame buffers from the enhancement audit. The reference contains 70 words. Nemotron went from 10 to 5 word errors. Parakeet went from 2 to 3. Both models and their assets stayed pinned. This comparison supports the capture change for the default model on this small set. A hardware-matched live comparison remains open. [Audit and implementation plan](DICTATION-ENHANCEMENTS.md)

The signed 0.2.0 app opened with the new microphone and pop-up controls. macOS requested fresh permissions for the new ad hoc signature. Native Fn, cross-app delivery, and Bluetooth behavior in the updated signed bundle still need live acceptance.

## 0.3.0 history and exit verification

All 18 automated tests passed. New tests reopen transcript history, validate a saved WAV recording through AVFoundation, delete transcript and audio together, and enforce time and storage limits. The installed app opened to History, offered the three local saving options with Off selected, and quit from the dashboard. It reopened to History. The newly signed build requested fresh microphone and shortcut permissions, so live recording into History remains to be checked after permission is granted.

## 0.3.4 end-of-capture verification

All 20 automated tests passed. A new regression test uses a synthetic stereo callback spanning Finish and verifies that the copied buffer contains the 2,400 frames before Finish and no later frames. The microphone tap waits up to 320 ms for a delayed callback on Finish. Cancellation and input interruptions still stop it immediately.

An offline replay on the same Mac used three synthetic Samantha utterances at 175 words per minute, converted to 48 kHz mono. As a control, 256 ms was removed from the audible end of each clip. The pinned Nemotron model went from 1 word error with complete audio to 4 with clipped audio, and Parakeet went from 1 to 3, out of 30 reference words. This isolates the effect of missing input audio. The replay did not exercise the live microphone driver or establish how much audio was lost in the reported recordings.

## 0.3.5 editor paste verification

An untitled VS Code file accepted plain text through Paste and replaced only an Accessibility-selected word in the test text. The test text was undone and the file was closed without saving. This verifies the editor’s Paste behavior independently of microphone capture. The computer-use test tool does not permit control of the Codex desktop app.

All 23 automated tests passed. On separate named macOS pasteboards, new tests verified multiple saved items and formats are restored, a newer clipboard copy wins over restoration, and a focus change before posting prevents Paste and restores the snapshot. These tests exercise the clipboard transaction without changing the general clipboard or posting keystrokes to a live editor.
