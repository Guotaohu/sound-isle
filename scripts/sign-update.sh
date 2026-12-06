#!/bin/bash
# Read the Sparkle signing key from standard input and sign the archive and feed.
set -euo pipefail
cd "$(dirname "$0")/.."
archive="$1"
info="$2"
repository="$3"
tag="$4"
feed="$5"
IFS= read -r private_key
unset SPARKLE_PRIVATE_KEY
public_key="$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' "$info")"
sign_tool=".deps/sparkle-2.10.1/bin/sign_update"
attributes="$(printf '%s\n' "$private_key" | "$sign_tool" --ed-key-file - "$archive")"
python3 scripts/make-appcast.py "$archive" "$info" "$repository" "$tag" "$feed" <<< "$attributes"
signature="$(python3 -c 'import sys, xml.etree.ElementTree as xml; print(xml.parse(sys.argv[1]).find(".//enclosure").attrib["{http://www.andymatuschak.org/xml-namespaces/sparkle}edSignature"])' "$feed")"
xcrun swift scripts/verify-update.swift "$archive" "$public_key" "$signature"
printf '%s\n' "$private_key" | "$sign_tool" --ed-key-file - "$feed"
printf '%s\n' "$private_key" | "$sign_tool" --ed-key-file - --verify "$feed"
