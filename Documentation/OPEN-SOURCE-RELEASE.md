# Open-source release checklist

Launch the Apache-2.0 source release first. Publish a downloadable macOS app once it is signed with the project’s Developer ID, notarized, and tested on a clean Mac. The app’s data practices are described in the [privacy policy](../PRIVACY.md). The public source lives in Ozartech/OzDictate, initialized from a reviewed source snapshot. The macOS bundle identifier and local data paths preserve compatibility with earlier builds.

## Before publishing source

- [x] Choose Apache License 2.0 for the project’s own source. Keep the app license and third-party notices with every distribution. Model files are downloaded independently under their upstream terms. [Apache License 2.0](https://www.apache.org/licenses/LICENSE-2.0.html) · [Third-party notices](../THIRD_PARTY_NOTICES.md).
- [ ] Before publishing, scan the exact public refs and tracked files for secrets, local paths, recordings, transcripts, model weights, and signing material. Review the initial commit's author and committer metadata.
- [x] Prepare a source build, macOS CI with read-only repository access, contribution guidance, and a private vulnerability reporting route. Keep pull-request CI isolated from release credentials. [GitHub Actions security guidance](https://docs.github.com/en/actions/reference/security/secure-use).
- [ ] Complete name clearance for **Oz Dictate** in the intended markets, including similar registered marks and common-law use. An initial web search for the spaced and unspaced forms surfaced no competing dictation app with that exact name. [USPTO clearance guidance](https://www.uspto.gov/trademarks/search/comprehensive-clearance-search-similar-trademarks).
- [ ] Confirm the organization owns or has permission to publish the committed source and assets. Keep outside code, models, icons, and documentation under their applicable terms.
- [ ] Review the branch and visible GitHub surfaces immediately before publishing. Include repository metadata, branches, tags, issues, pull requests, wikis, releases, Actions logs and artifacts, and private integration references. Obtain explicit owner approval for the visibility change and initial push. GitHub notes that making a repository public also makes existing Actions history and logs visible. [Setting repository visibility](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/managing-repository-settings/setting-repository-visibility).
- [ ] After the initial push, make `main` the default branch, require the macOS CI check before merges, block force pushes and deletion, and keep repository administration limited to maintainers. Set review requirements that reflect the number of available maintainers.
- [ ] Enable secret scanning, push protection, and private vulnerability reporting on GitHub. Verify the private advisory form is available and a maintainer receives private reports. Check that GitHub-hosted CI can build from the public source checkout. [GitHub repository security recommendations](https://docs.github.com/en/repositories/creating-and-managing-repositories/best-practices-for-repositories) · [Private vulnerability reporting](https://docs.github.com/en/code-security/how-tos/report-and-fix-vulnerabilities/configure-vulnerability-reporting/configure-for-a-repository).
- [ ] Enable GitHub code scanning for Swift after source publication and review the first results. Treat dependency advisory queries and static analysis as inputs to release review. [GitHub CodeQL](https://docs.github.com/en/code-security/concepts/code-scanning/codeql/codeql-code-scanning).
- [ ] Verify MFA for maintainers with access to repository administration or signing. Review pinned dependencies and recent advisories before tagging, and record the exact dependency and model revisions. These controls draw on the current OpenSSF baseline. [OpenSSF project security baseline](https://baseline.openssf.org/versions/2026-08-28).

## Before uploading a Mac binary

- [ ] Build the exact reviewed Git tag with a Developer ID Application certificate. The packaging script strips debug symbols before signing, and the release verifier scans the executable for local build paths. Keep signing and notarization credentials out of the repository and out of workflows triggered by pull requests. Use a trusted macOS signing environment. [Apple Developer ID distribution](https://developer.apple.com/developer-id/).
- [ ] Confirm the signed app uses Hardened Runtime, the Audio Input entitlement, and a secure timestamp. Submit a ZIP to Apple notarization, review the result, staple the ticket to the app, and create the final ZIP from that stapled app. Calculate SHA-256 **after** creating the final ZIP. [Apple audio input entitlement](https://developer.apple.com/documentation/BundleResources/Entitlements/com.apple.security.device.audio-input) · [Apple notarization guidance](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).
- [ ] Run Gatekeeper verification and open the downloaded copy on a clean Apple Silicon Mac. Check the documented macOS support range. Verify Microphone, Accessibility and Input Monitoring prompts, secure-field rejection, clipboard restore, no unexpected network connections during dictation, and model installation integrity.
- [ ] Attach the notarized ZIP, its SHA-256, and release notes to the reviewed tag. State the architecture, minimum macOS version, model setup, and any known limitations. Keep model weights, signing files, and local build artifacts out of the release.

### Maintainer packaging commands

Use a clean checkout with the locked dependency resolved and a **Developer ID Application** identity on the signing Mac. The team’s Account Holder can create that identity in **Xcode → Settings → Accounts → Manage Certificates**. Check the publisher name shown on the certificate before distributing the app. An iOS App Store signing certificate is a different identity. [Apple Developer ID certificates](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/).

Set `OPENWHISPER_CODESIGN_IDENTITY` to the certificate’s full display name, `OPENWHISPER_TEAM_ID` to the expected Apple Developer Team ID, and `NOTARY_KEYCHAIN_PROFILE` to the name of a profile already configured in Keychain. The distribution verifier checks the Apple Developer ID chain and Team ID. To set up a local notarization profile, enter `xcrun notarytool store-credentials "OzDictate-Notary" --apple-id "<Apple ID>" --team-id "<Team ID>"` in Terminal and enter the app-specific password at the interactive prompt. Keep the signing key and notarization credential in Keychain. [Apple code-signing requirements](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements/) · [Apple notarization credentials](https://developer.apple.com/documentation/technotes/tn3147-migrating-to-the-latest-notarization-tool).

Run these commands from the repository root with the macOS toolchain selected.

```sh
xcrun swift package resolve
OPENWHISPER_DISTRIBUTION=1 ./Scripts/build-app.sh
app="dist/Oz Dictate.app"
./Scripts/verify-app.sh --distribution "$app"
ditto -c -k --keepParent "$app" dist/OzDictate-notarization.zip
xcrun notarytool submit dist/OzDictate-notarization.zip --keychain-profile "$NOTARY_KEYCHAIN_PROFILE" --wait
xcrun stapler staple "$app"
xcrun stapler validate "$app"
spctl --assess --type execute --verbose "$app"
ditto -c -k --keepParent "$app" dist/OzDictate-macOS-arm64.zip
shasum -a 256 dist/OzDictate-macOS-arm64.zip
```

## Before publishing an update

- [ ] Keep the app at `Oz Dictate.app`, keep `com.ozartech.openwhisper` and the Developer ID team stable, and increment `CFBundleVersion` and the release version. Extract the previously published ZIP to a temporary directory and pass its `.app` as the second bundle argument to `./Scripts/verify-app.sh --distribution`. This checks that both copies satisfy each other’s designated signing requirement. [Apple code-signing requirements](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements/).
- [ ] Enable immutable releases before publishing the next version. Assemble and verify the release assets in a draft, then publish them together. Publish a new version if a published asset needs replacing. [GitHub immutable releases](https://docs.github.com/en/code-security/concepts/supply-chain-security/immutable-releases).
- [ ] Install the previous public version in **Applications** on a test Mac and grant Microphone, Accessibility, and Input Monitoring there. Quit, replace the app in place, and verify live microphone capture, Fn hold and double-tap lock, insertion into a supported editor, and Copy fallback with those existing grants. Repeat on the oldest supported and current macOS versions. Test migration from an ad hoc build separately and link to the [permission recovery instructions](../README.md#if-macos-shows-a-permission-is-enabled-but-it-still-fails) in the release notes.
- [ ] Check that an update can use existing models, app settings, and opt-in history. If model revisions change, test staging and verifying the new files before replacing any working model. Keep the model download a separate user action.

Version 0.4.1 introduces Sparkle. **Check for Updates…** is available in Settings and the menu bar. Background checks are opt-in. Before each update, review the pinned Sparkle release and upstream advisories. The app requests `appcast.xml` from the latest stable GitHub release. Attach the appcast to every stable release and keep the ZIP URL in that appcast bound to the specific version. Sparkle checks the signed feed, the bundle ID, and each full archive before extraction. [Sparkle setup](https://sparkle-project.org/documentation/) · [Signing and feed settings](https://sparkle-project.org/documentation/customization/) · [Sparkle advisories](https://github.com/sparkle-project/Sparkle/security/advisories).

Use the `generate_appcast` and `sign_update` binaries from the pinned Sparkle release. The production update key is in Keychain under the `OzDictate-Sparkle` account. Keep its backup under maintainer control, separate from GitHub credentials. After notarizing, stapling and packaging the app, run `bash Scripts/make-appcast.sh /path/to/sparkle/bin /path/to/release 0.4.1` with the new version. The release directory must contain `OzDictate-macOS-arm64.zip` and can contain an optional `OzDictate-macOS-arm64.md` for notes to display in the updater. The script generates and verifies the signed feed. Add `appcast.xml` to the release draft alongside the other assets, then verify the public feed and the versioned archive after publication.

## Examples this process follows

- **OBS Studio** keeps its license, contribution guidance, and conduct expectations close to its source and points users to official downloads. [OBS Studio](https://github.com/obsproject/obs-studio).
- **Homebrew** documents its security scope, uses review and pinned workflow dependencies, and limits access to stable releases. [Homebrew security policy](https://github.com/Homebrew/brew/security) · [Supply-chain practices](https://github.com/Homebrew/brew/blob/main/docs/Homebrew-Security-and-Supply-Chain.md).
- **VS Code** clearly identifies what the source license covers and where the distributed product and third-party notices have separate terms. Oz Dictate distinguishes the terms for app code, dependencies, and downloaded models. [VS Code licensing FAQ](https://code.visualstudio.com/docs/supporting/faq#_licensing).

## Preparation audit

The initial source snapshot preserves the project's copyright and third-party notices. The Mac download requires Developer ID signing, notarization, and clean-Mac testing.

The candidate app icon was regenerated byte for byte from [the original Core Graphics source](../Scripts/render-app-icon.swift). The pinned FluidAudio commit was checked against OSV, which returned no advisory matches. All 31 installed model files passed the updated SHA-256 manifest. The candidate build passed 25 tests, including private history file modes and redirected history paths, and the distribution verifier rejected a locally ad hoc-signed app. [OSV advisory API](https://google.github.io/osv.dev/post-v1-query/).

## Public v0.4.0 audit on December 14, 2026

| Area | Verified result and follow-up |
| --- | --- |
| Public source and metadata | Scanned all five commits reachable from public refs, repository metadata and CI logs, and the model setup bundle. No credential matches or personal home directory paths were found in the reviewed public surfaces. GitHub reported zero secret alerts and zero dependency alerts. Main requires passing CI and blocks force pushes and deletion. Secret scanning, push protection and private vulnerability reporting are enabled. |
| Signed Mac download | Downloaded anonymously and matched both published ZIP checksums. Gatekeeper accepted the app as Notarized Developer ID and stapler validated its ticket. The arm64 app had Hardened Runtime, a secure timestamp and only the audio input entitlement. The released executable contained no embedded home or temporary build paths. Release immutability and Dependabot security updates were disabled. |
| Permissions across builds | The earlier installed 0.3.5 was ad hoc signed and used a per-build hash. The released 0.4.0 fails that identity check. Both Developer ID–signed 0.4.0 copies satisfied each other’s designated requirements. The two-way check is now available in the local packaging verifier. A live in-place upgrade from one public version to the next is still required. |
| Privacy | Both engines transcribed a synthetic 5.14-second sample with outbound IP blocked, and all 31 installed model files matched their pinned SHA-256 hashes. History and the VS Code/Codex clipboard option default to off. Opt-in history uses owner-only files and is pruned when history is opened or updated. Clipboard managers and receiving apps may retain text. This audit added the app’s preferences and audio timing reasons to the source privacy manifest for the next build. |
| Dependencies and tests | All 25 Swift tests passed. CodeQL reported zero findings for Actions and Python. Swift CodeQL remains pending. OSV found no matches for the pinned FluidAudio and checkout revisions. An advisory affects `rustix` in the optional NemoTextProcessing development dependency tree. That optional package is excluded from the app link list and released executable. [RustSec advisory](https://rustsec.org/advisories/RUSTSEC-2026-0486.html). |
| Licensing | Checked the Apache-2.0 license and third-party notices in the exact Mac ZIP. Model weights are separate downloads under the terms in the notices. Formal name clearance remains open. |
