#!/bin/bash
# Builds 声屿.app (Apple Silicon) and a drag-to-install DMG.
# Usage: scripts/build-mac.sh [version]     Output: dist/
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1:-1.0.0}"
VERSION="${VERSION#v}"
BUILD_NUMBER="${GITHUB_RUN_NUMBER:-1}"
APP_NAME="声屿"
DIST="dist"
APP="$DIST/$APP_NAME.app"
DMG="$DIST/SoundIsle-$VERSION-apple-silicon.dmg"

rm -rf "$DIST" && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/web"

# Info.plist with this version
cp macos/Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP/Contents/Info.plist"

# Page
cp web/index.html "$APP/Contents/Resources/web/index.html"

# Icon
ICONSET="$DIST/AppIcon.iconset"; mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s macos/AppIcon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2)); sips -z $d $d macos/AppIcon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

# Native binary, Apple Silicon only
xcrun swiftc -O -whole-module-optimization -target arm64-apple-macos12 macos/main.swift -o "$APP/Contents/MacOS/SoundIsle"
strip -x "$APP/Contents/MacOS/SoundIsle"

# Ad-hoc signature (no paid Apple developer account)
codesign --force --deep --sign - "$APP"
codesign --verify --verbose "$APP"

# DMG: the app + a shortcut to Applications, so you can drag to install
STAGE="$DIST/dmg"; mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -fs HFS+ -format UDZO -imagekey zlib-level=9 -ov "$DMG"
rm -rf "$STAGE"

echo "App: $(du -sh "$APP" | cut -f1)   DMG: $(du -h "$DMG" | cut -f1)"
echo "dmg=$DMG" >> "${GITHUB_OUTPUT:-/dev/null}"
