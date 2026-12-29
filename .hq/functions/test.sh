#!/bin/bash
# test: run all local pull request checks and keep the output in build/check-pr.log.
set -euo pipefail
mkdir -p build
log=build/check-pr.log
rm -f "$log"
if ! xcodebuild -version >/dev/null 2>&1; then
  echo "The checks need Xcode, and it is not selected. Next step: use a Mac with Xcode 26 or later" >&2
  exit 1
fi
if ! ./scripts/check-pr.sh > "$log" 2>&1; then
  # Show the errors and the end, not the long compiler command lines.
  sed $'s/\033\\[[0-9;]*m//g' "$log" | grep -E '^/.*: error: |✘' | cut -c1-300 | sort -u | head -15 >&2 || true
  tail -8 "$log" | cut -c1-300 >&2
  echo "A check failed. Next step: correct the first error above; $log has all the output" >&2
  exit 1
fi
tail -4 "$log"
