#!/bin/bash
set -euo pipefail

distribution=0
if [[ "${1:-}" == --distribution ]]; then
    distribution=1
    shift
fi
if [[ $# -ne 1 ]]; then
    printf '%s\n' 'Usage: verify-app.sh [--distribution] <app bundle>' >&2
    exit 2
fi

app="$1"
plist="$app/Contents/Info.plist"
resources="$app/Contents/Resources"
manifest="$resources/PrivacyInfo.xcprivacy"
fail() { printf '%s\n' "$1" >&2; exit 1; }

/usr/bin/plutil -lint "$plist" "$manifest"
[[ "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$plist")" == com.ozartech.openwhisper ]] \
    || fail 'Unexpected bundle identifier.'
[[ "$(xcrun lipo -archs "$app/Contents/MacOS/OpenWhisper")" == arm64 ]] \
    || fail 'Unexpected app architecture.'
/usr/bin/codesign --verify --strict "$app"
for name in AppIcon.icns LICENSE NOTICE PRIVACY.md PrivacyInfo.xcprivacy THIRD_PARTY_NOTICES.md \
    FluidAudio-LICENSE FluidAudio-FastCluster-LICENSE.md; do
    [[ -s "$resources/$name" && ! -L "$resources/$name" ]] || fail "Missing or invalid bundle resource $name."
done

/usr/bin/python3 - "$manifest" "$app" <<'PY'
import plistlib
import subprocess
import sys

with open(sys.argv[1], "rb") as source:
    manifest = plistlib.load(source)
if (manifest.get("NSPrivacyTracking") is not False
        or manifest.get("NSPrivacyTrackingDomains") != []
        or manifest.get("NSPrivacyCollectedDataTypes") != []):
    sys.exit("Privacy manifest does not match the local-only release policy.")

entitlements = subprocess.check_output(
    ["/usr/bin/codesign", "--display", "--xml", "--entitlements", "-", sys.argv[2]],
    stderr=subprocess.DEVNULL,
)
if not entitlements or plistlib.loads(entitlements) != {"com.apple.security.device.audio-input": True}:
    sys.exit("The signature must declare only the audio input entitlement.")
PY

signature="$(/usr/bin/codesign --display --verbose=4 "$app" 2>&1)"
/usr/bin/grep -Eq 'flags=.*\([^)]*runtime[^)]*\)' <<< "$signature" || fail 'Hardened Runtime required.'

if [[ "$distribution" == 1 ]]; then
    team="${OPENWHISPER_TEAM_ID:-}"
    [[ "$team" =~ ^[A-Z0-9]{10}$ ]] || fail 'Set the expected Apple Developer Team ID in OPENWHISPER_TEAM_ID.'
    requirement='anchor apple generic and identifier "com.ozartech.openwhisper"'
    requirement+=' and certificate 1[field.1.2.840.113635.100.6.2.6] exists'
    requirement+=' and certificate leaf[field.1.2.840.113635.100.6.1.13] exists'
    requirement+=" and certificate leaf[subject.OU] = \"$team\""
    /usr/bin/codesign --verify --strict -R "=$requirement" "$app" \
        || fail 'An Apple Developer ID Application signature for the expected team is required.'
    /usr/bin/grep -q '^Timestamp=' <<< "$signature" || fail 'Secure timestamp required.'
fi
