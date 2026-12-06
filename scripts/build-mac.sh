#!/bin/bash
# Builds Sound Isle and its drag-to-install DMG on a Mac.
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
VERSION="${1:-2.0.0}"
VERSION="${VERSION#v}"
BUILD_NUMBER="${GITHUB_RUN_NUMBER:-1}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
[[ "$BUILD_NUMBER" =~ ^[0-9]+$ ]]
APP_NAME="声屿"
DIST="$root/dist"
APP="$DIST/$APP_NAME.app"
DMG="$DIST/SoundIsle-$VERSION-apple-silicon.dmg"
ZIP="$DIST/SoundIsle-$VERSION-apple-silicon.zip"
SPARKLE_VERSION=2.10.1
sparkle_sha=1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27
sparkle="$root/.deps/sparkle-$SPARKLE_VERSION"
sparkle_archive="$root/.deps/Sparkle-$SPARKLE_VERSION.tar.xz"

if [[ "$(uname -s)" != Darwin || "$(uname -m)" != arm64 ]]; then
  echo "This release target builds on an Apple Silicon Mac." >&2
  exit 1
fi

mkdir -p "$root/.deps" "$sparkle"
if [[ ! -f "$sparkle_archive" ]]; then
  curl --fail --silent --show-error --location --retry 3 \
    "https://github.com/sparkle-project/Sparkle/releases/download/$SPARKLE_VERSION/Sparkle-$SPARKLE_VERSION.tar.xz" -o "$sparkle_archive.pending"
  mv "$sparkle_archive.pending" "$sparkle_archive"
fi
printf '%s  %s\n' "$sparkle_sha" "$sparkle_archive" | shasum -a 256 -c -
tar -xJf "$sparkle_archive" -C "$sparkle"
"$root/scripts/build-codecs.sh"
helpers="$root/.deps/codecs-Darwin-arm64"

rm -rf "$DIST"
mkdir -p "$APP/Contents/"{MacOS,Resources,Frameworks,Helpers}
cp "$root/macos/Info.plist" "$APP/Contents/Info.plist"
plist="$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$plist"
if [[ -n "${SPARKLE_PUBLIC_KEY:-}" ]]; then
  [[ "$SPARKLE_PUBLIC_KEY" =~ ^[A-Za-z0-9+/]{43}=$ ]]
  feed="${SPARKLE_FEED_URL:-https://github.com/Guotaohu/sound-isle/releases/latest/download/appcast.xml}"
  [[ "$feed" == https://* ]]
  /usr/libexec/PlistBuddy -c "Add :SUFeedURL string $feed" "$plist"
  /usr/libexec/PlistBuddy -c "Add :SUPublicEDKey string $SPARKLE_PUBLIC_KEY" "$plist"
  /usr/libexec/PlistBuddy -c 'Add :SUEnableAutomaticChecks bool true' "$plist"
  /usr/libexec/PlistBuddy -c 'Add :SUAllowsAutomaticUpdates bool true' "$plist"
  /usr/libexec/PlistBuddy -c 'Add :SUVerifyUpdateBeforeExtraction bool true' "$plist"
  /usr/libexec/PlistBuddy -c 'Add :SURequireSignedFeed bool true' "$plist"
fi
plutil -lint "$plist"

ditto "$sparkle/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
install -m 755 "$helpers/ffmpeg" "$helpers/ffprobe" "$APP/Contents/Helpers"
cp "$root/.deps/ffmpeg-8.1.3/COPYING.LGPLv2.1" "$APP/Contents/Resources/FFmpeg-LICENSE.txt"
cat > "$APP/Contents/Resources/FFmpeg-NOTICE.txt" <<TXT
The independent FFmpeg and ffprobe command-line helpers are distributed under LGPL 2.1 or later.
They are invoked as separate processes. Version: FFmpeg 8.1.3.
Corresponding source: https://ffmpeg.org/releases/ffmpeg-8.1.3.tar.xz
Matching build instructions: https://github.com/Guotaohu/sound-isle/blob/v$VERSION/scripts/build-codecs.sh
This helper build uses FFmpeg's own demuxers and codecs and contains no GPL or nonfree components.
TXT
if [[ -f "$sparkle/LICENSE" ]]; then cp "$sparkle/LICENSE" "$APP/Contents/Resources/Sparkle-LICENSE.txt"; fi

ICONSET="$DIST/AppIcon.iconset"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" "$root/macos/AppIcon.png" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z "$double" "$double" "$root/macos/AppIcon.png" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

xcrun swiftc -parse-as-library -swift-version 5 -O -whole-module-optimization -target arm64-apple-macos12.0 \
  -D SPARKLE_UPDATES -F "$APP/Contents/Frameworks" -framework Sparkle \
  -Xlinker -rpath -Xlinker '@executable_path/../Frameworks' \
  "$root"/macos/*.swift -o "$APP/Contents/MacOS/SoundIsle"
strip -x "$APP/Contents/MacOS/SoundIsle"

# Keep the Sparkle helper hierarchy intact and sign all nested code before archiving.
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict --verbose "$APP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"

stage="$DIST/dmg"
mkdir -p "$stage"
ditto "$APP" "$stage/$APP_NAME.app"
ln -s /Applications "$stage/Applications"
hdiutil create -volname "$APP_NAME" -srcfolder "$stage" -fs HFS+ -format UDZO -imagekey zlib-level=9 -ov "$DMG"
rm -rf "$stage"
hdiutil verify "$DMG"

/usr/bin/stat -f '%N %z bytes' "$DMG" "$ZIP"
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  printf 'dmg=%s\nzip=%s\n' "$DMG" "$ZIP" >> "$GITHUB_OUTPUT"
fi
