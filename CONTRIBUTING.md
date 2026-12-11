# Contributing to Oz Dictate

New contributors can start with the [source build instructions](README.md#build-and-run) and [roadmap](ROADMAP.md). Open an issue before a substantial change so the design and scope can be discussed. Keep pull requests focused and describe the user-visible change and how you verified it.

## Verify changes

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcrun swift package resolve
xcrun swift test --disable-automatic-resolution
./Scripts/build-app.sh
```

Include the macOS version, system architecture, and Oz Dictate version when reporting a bug. Use synthetic or publicly licensed audio and disposable editor content. Report the settings and steps that reproduce the problem. Keep personal transcripts, recordings, local paths, credentials, and model weights out of issues, logs, and patches.

Verify changes to Accessibility, microphone capture, and keyboard shortcuts in the relevant macOS apps and permission states. Document hardware, model, settings, and test method for any benchmark. [Architecture](ARCHITECTURE.md) · [Benchmarks](Documentation/BENCHMARKS.md)

## Project conduct and contributions

Treat other contributors with respect and keep discussion focused on the project. Maintainers may remove abusive content or content containing private data. Contributions intentionally submitted for inclusion are covered by [Apache License 2.0](LICENSE), subject to its terms. Submit material you have the right to share and identify third-party material and its license in the pull request.

Use the [security policy](SECURITY.md#report-a-vulnerability) for suspected vulnerabilities.
