#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
configuration="${OPENWHISPER_CONFIGURATION:-release}"
scratch="${OPENWHISPER_BUILD_PATH:-.build}"
output="${OPENWHISPER_OUTPUT_PATH:-dist}"
identity="${OPENWHISPER_CODESIGN_IDENTITY:--}"
sign_args=(--force --sign "$identity" --options runtime --entitlements Resources/App.entitlements)
if [[ "${OPENWHISPER_DISTRIBUTION:-0}" == 1 ]]; then
    if [[ "$configuration" != release || "$identity" != "Developer ID Application: "* ]]; then
        printf '%s\n' "Distribution requires a release build and a Developer ID Application identity." >&2
        exit 2
    fi
    if [[ ! "${OPENWHISPER_TEAM_ID:-}" =~ ^[A-Z0-9]{10}$ ]]; then
        printf '%s\n' "Set OPENWHISPER_TEAM_ID to the release Apple Developer Team ID." >&2
        exit 2
    fi
    sign_args+=(--timestamp)
fi
mkdir -p "$output"
output="$(cd "$output" && pwd)"
app_name="$(/usr/bin/plutil -extract CFBundleName raw Scripts/Info.plist)"
swift_args=(--scratch-path "$scratch" --configuration "$configuration" --disable-automatic-resolution)
xcrun swift build "${swift_args[@]}" --product OpenWhisper --jobs "${OPENWHISPER_BUILD_JOBS:-4}"
bin="$(xcrun swift build "${swift_args[@]}" --show-bin-path)"
app="$output/$app_name.app"
stage="$(mktemp -d "$output/.openwhisper.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
bundle="$stage/$app_name.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
cp "$bin/OpenWhisper" "$bundle/Contents/MacOS/"
if [[ "$configuration" == release ]]; then
    xcrun strip -S "$bundle/Contents/MacOS/OpenWhisper"
fi
cp Scripts/Info.plist "$bundle/Contents/"
cp Resources/AppIcon.icns "$bundle/Contents/Resources/"
cp Resources/PrivacyInfo.xcprivacy LICENSE NOTICE PRIVACY.md THIRD_PARTY_NOTICES.md "$bundle/Contents/Resources/"
cp "$scratch/checkouts/FluidAudio/LICENSE" "$bundle/Contents/Resources/FluidAudio-LICENSE"
cp "$scratch/checkouts/FluidAudio/ThirdPartyLicenses/fastcluster-LICENSE.md" \
   "$bundle/Contents/Resources/FluidAudio-FastCluster-LICENSE.md"
codesign "${sign_args[@]}" "$bundle"
if [[ "${OPENWHISPER_DISTRIBUTION:-0}" == 1 ]]; then
    ./Scripts/verify-app.sh --distribution "$bundle"
elif [[ "$configuration" == release ]]; then
    ./Scripts/verify-app.sh --release "$bundle"
else
    ./Scripts/verify-app.sh "$bundle"
fi
if [[ -e "$app" ]]; then
    # Update the build output at its stable path for local permission testing.
    [[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" == com.ozartech.openwhisper ]]
    ditto "$bundle" "$app"
    codesign --verify --strict "$app"
else
    mv "$bundle" "$app"
fi
printf '%s\n' "$app"
