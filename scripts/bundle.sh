#!/usr/bin/env bash
# Ad hoc by default. DEV_SIGN_IDENTITY selects a separate Apple Development build.
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/strings.py check

swift build -c release --arch arm64
BIN_DIR="$(swift build -c release --arch arm64 --show-bin-path)"
APP="build/Sysbar.app"
if [[ -n "${DEV_SIGN_IDENTITY:-}" ]]; then
  # Preserve the previous Beta if signing fails or the wrong certificate was selected.
  mkdir -p build
  work="$(mktemp -d build/.beta.XXXXXX)"
  trap 'rm -rf "$work"' EXIT
  APP="$work/Sysbar Beta.app"
fi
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
if [[ -n "${DEV_SIGN_IDENTITY:-}" ]]; then
  plutil -replace CFBundleIdentifier -string com.atanur.sysbar.beta "$APP/Contents/Info.plist"
  plutil -replace CFBundleName -string "Sysbar Beta" "$APP/Contents/Info.plist"
  ./scripts/make-icon.sh "$APP/Contents/Resources/AppIcon.icns"
else
  cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi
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

if [[ -n "${DEV_SIGN_IDENTITY:-}" ]]; then
  if ! codesign -dvv "$APP" 2>&1 | grep '^Authority=Apple Development:' >/dev/null; then
    echo "DEV_SIGN_IDENTITY must select an Apple Development certificate" >&2
    exit 1
  fi
  rm -rf "build/Sysbar Beta.app"
  mv "$APP" build/
  APP="build/Sysbar Beta.app"
fi
echo "$APP"
