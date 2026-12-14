#!/bin/bash
set -euo pipefail

if [[ $# -ne 3 || ! "$3" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    printf '%s\n' 'Usage: bash Scripts/make-appcast.sh <Sparkle bin directory> <release directory> <version>' >&2
    exit 2
fi

sparkle_bin="$1"
release_dir="$2"
version="$3"
archive="OzDictate-macOS-arm64.zip"
release_url="https://github.com/Ozartech/OzDictate/releases"
download_url="$release_url/download/v$version/$archive"
staging="$(mktemp -d "${TMPDIR:-/tmp}/ozdictate-appcast.XXXXXX")"
trap 'rm -rf "$staging"' EXIT

cp "$release_dir/$archive" "$staging/"
if [[ -f "$release_dir/OzDictate-macOS-arm64.md" ]]; then
    cp "$release_dir/OzDictate-macOS-arm64.md" "$staging/"
fi

"$sparkle_bin/generate_appcast" --account OzDictate-Sparkle --maximum-deltas 0 --embed-release-notes \
    --download-url-prefix "$release_url/download/v$version/" --link "$release_url/tag/v$version" "$staging"

appcast="$staging/appcast.xml"
archive_signature="$(/usr/bin/python3 - "$appcast" "$staging/$archive" "$download_url" "$version" <<'PY'
from pathlib import Path
import sys
import xml.etree.ElementTree as ET

feed, archive, expected_url, expected_version = sys.argv[1:]
ns = {"sparkle": "http://www.andymatuschak.org/xml-namespaces/sparkle"}
channel = ET.parse(feed).getroot().find("channel")
if channel is None or channel.findtext("sparkle:bundleIdentifier", namespaces=ns) != "com.ozartech.openwhisper":
    sys.exit("The update feed must identify the Oz Dictate bundle.")
items = channel.findall("item")
if len(items) != 1 or items[0].findtext("sparkle:shortVersionString", namespaces=ns) != expected_version:
    sys.exit("The update feed must contain only the expected release version.")
enclosure = items[0].find("enclosure")
if (enclosure is None or enclosure.get("url") != expected_url
        or enclosure.get("length") != str(Path(archive).stat().st_size)):
    sys.exit("The update feed must point to the exact released archive.")
signature = enclosure.get(f"{{{ns['sparkle']}}}edSignature")
if not signature:
    sys.exit("The update archive is missing its Ed25519 signature.")
print(signature)
PY
)"

"$sparkle_bin/sign_update" --account OzDictate-Sparkle --verify "$appcast"
"$sparkle_bin/sign_update" --account OzDictate-Sparkle --verify "$staging/$archive" "$archive_signature"
cp "$appcast" "$release_dir/appcast.xml"
