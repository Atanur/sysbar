#!/usr/bin/env bash
# Builds a release Sysbar.app into ./build, ad-hoc signed.
# For a local test build, DEV_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" signs it with
# that identity instead, so a permission macOS gave it (Screen Recording, Accessibility) survives a
# rebuild. release.sh signs for release itself and does not use this.
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/strings.py check

swift build -c release --arch arm64
BIN_DIR="$(swift build -c release --arch arm64 --show-bin-path)"
APP="build/Sysbar.app"
HELPER_ID="com.atanur.sysbar.fanhelper"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Library/LaunchDaemons" "$APP/Contents/Frameworks"
cp "$BIN_DIR/Sysbar" "$APP/Contents/MacOS/Sysbar"
# The fan helper and the launchd job that SMAppService registers for it.
cp "$BIN_DIR/SysbarFanHelper" "$APP/Contents/MacOS/SysbarFanHelper"
# whisper.cpp, for Dictation; the app finds it through its @executable_path/../Frameworks rpath.
ditto "$BIN_DIR/whisper.framework" "$APP/Contents/Frameworks/whisper.framework"
cp "Resources/LaunchDaemons/$HELPER_ID.plist" "$APP/Contents/Library/LaunchDaemons/"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# The voice detector Dictation runs before the speech model.
cp Resources/Speech/ggml-silero-v5.1.2.bin "$APP/Contents/Resources/"
cp -R Resources/Localization/*.lproj "$APP/Contents/Resources/"
# The changelog, for the About page's "What's new".
cp CHANGELOG.md "$APP/Contents/Resources/CHANGELOG.md"
# Inner code first, under the identifier the app requires of the helper.
IDENTITY="${DEV_SIGN_IDENTITY:--}"
codesign --force --sign "$IDENTITY" --identifier "$HELPER_ID" "$APP/Contents/MacOS/SysbarFanHelper"
codesign --force --sign "$IDENTITY" "$APP/Contents/Frameworks/whisper.framework"
codesign --force --sign "$IDENTITY" --entitlements Resources/Sysbar.entitlements "$APP"

echo "$APP"
