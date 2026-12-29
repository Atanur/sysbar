#!/bin/bash
# build: make build/Sysbar.app with an ad hoc signature and check that it is complete. It does not start the app.
set -euo pipefail
unset DEV_SIGN_IDENTITY  # with it, bundle.sh makes Sysbar Beta instead
mkdir -p build
log=build/bundle.log
if ! ./scripts/bundle.sh > "$log" 2>&1; then
  # The compiler prints very long command lines, so show only the errors.
  sed $'s/\033\\[[0-9;]*m//g' "$log" | grep -E '^/.*: error: ' | cut -c1-300 | sort -u | head -15 >&2 || true
  tail -3 "$log" | cut -c1-300 >&2
  if xcodebuild -version >/dev/null 2>&1; then
    echo "The build failed. Next step: correct the first error above; $log has all the output" >&2
  else
    echo "The build failed and Xcode is not selected. Next step: use a Mac with Xcode 26 or later" >&2
  fi
  exit 1
fi
for file in MacOS/Sysbar MacOS/SysbarFanHelper Frameworks/whisper.framework Resources/CHANGELOG.md; do
  [ -e "build/Sysbar.app/Contents/$file" ] || {
    echo "build/Sysbar.app has no $file. Next step: correct scripts/bundle.sh" >&2
    exit 1
  }
done
echo "ok: build/Sysbar.app $(plutil -extract CFBundleShortVersionString raw build/Sysbar.app/Contents/Info.plist)"
