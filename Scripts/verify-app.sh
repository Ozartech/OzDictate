#!/bin/bash
set -euo pipefail

distribution=0
check_build_paths=0
case "${1:-}" in
    --distribution) distribution=1; check_build_paths=1; shift ;;
    --release) check_build_paths=1; shift ;;
esac
if [[ $# -ne 1 && ( "$distribution" != 1 || $# -ne 2 ) ]]; then
    printf '%s\n' 'Usage: verify-app.sh [--release] <app bundle>' \
        '       verify-app.sh --distribution <app bundle> [previous public app bundle]' >&2
    exit 2
fi

app="$1"
plist="$app/Contents/Info.plist"
executable="$app/Contents/MacOS/OpenWhisper"
resources="$app/Contents/Resources"
manifest="$resources/PrivacyInfo.xcprivacy"
fail() { printf '%s\n' "$1" >&2; exit 1; }

/usr/bin/plutil -lint "$plist" "$manifest"
[[ "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$plist")" == com.ozartech.openwhisper ]] \
    || fail 'Unexpected bundle identifier.'
[[ "$(xcrun lipo -archs "$executable")" == arm64 ]] \
    || fail 'Unexpected app architecture.'
/usr/bin/codesign --verify --deep --strict "$app"
for name in AppIcon.icns LICENSE NOTICE PRIVACY.md PrivacyInfo.xcprivacy THIRD_PARTY_NOTICES.md \
    FluidAudio-LICENSE FluidAudio-FastCluster-LICENSE.md Sparkle-LICENSE; do
    [[ -s "$resources/$name" && ! -L "$resources/$name" ]] || fail "Missing or invalid bundle resource $name."
done

/usr/bin/python3 - "$manifest" "$app" "$executable" "$check_build_paths" "$distribution" <<'PY'
import base64
from pathlib import Path
import plistlib
import re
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

with (Path(sys.argv[2]) / "Contents/Info.plist").open("rb") as source:
    info = plistlib.load(source)
if sys.argv[5] == "1":
    expected = {
        "SUFeedURL": "https://github.com/Ozartech/OzDictate/releases/latest/download/appcast.xml",
        "SUVerifyUpdateBeforeExtraction": True,
        "SURequireSignedFeed": True,
        "SURequireFeedBundleIdentifier": True,
        "SUEnableAutomaticChecks": False,
        "SUAllowsAutomaticUpdates": False,
        "SUEnableSystemProfiling": False,
    }
    if any(info.get(key) != value for key, value in expected.items()):
        sys.exit("The release must verify the official update feed and opt in to background checks.")
    if len(base64.b64decode(info.get("SUPublicEDKey", ""), validate=True)) != 32:
        sys.exit("The release must declare a Sparkle Ed25519 public key.")
elif any(key.startswith("SU") for key in info):
    sys.exit("Local builds must keep the updater disabled.")

if sys.argv[4] == "1":
    build_paths = rb"/(?:Users|home)/[A-Za-z0-9._-]+/|/(?:private/)?(?:tmp|var/folders)/"
    if re.search(build_paths, Path(sys.argv[3]).read_bytes()):
        sys.exit("The release executable contains local build paths. Strip debug symbols before signing.")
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

    if [[ $# -eq 2 ]]; then
        previous_app="$2"
        /usr/bin/codesign --verify --strict -R "=$requirement" "$previous_app" \
            || fail 'The previous public app must have a valid Developer ID signature from the expected team.'
        current_requirement="$(/usr/bin/codesign -d -r- "$app" 2>&1 | /usr/bin/sed -n 's/^designated => //p')"
        previous_requirement="$(/usr/bin/codesign -d -r- "$previous_app" 2>&1 | /usr/bin/sed -n 's/^designated => //p')"
        [[ -n "$current_requirement" && -n "$previous_requirement" ]] \
            || fail 'Both apps must declare a designated code-signing requirement.'
        /usr/bin/codesign --verify --strict -R "=$previous_requirement" "$app" \
            || fail 'This build does not satisfy the previous public app’s signing identity.'
        /usr/bin/codesign --verify --strict -R "=$current_requirement" "$previous_app" \
            || fail 'The previous public app does not satisfy this build’s signing identity.'
    fi
fi
