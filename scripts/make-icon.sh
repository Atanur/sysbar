#!/usr/bin/env bash
# Regenerates Resources/AppIcon.icns and docs/assets/icon.png from scripts/make-icon.swift.
set -euo pipefail
cd "$(dirname "$0")/.."

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

BETA_ICON="${1:-}" swift scripts/make-icon.swift "$WORK/icon-1024.png"

ICONSET="$WORK/AppIcon.iconset"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" "$WORK/icon-1024.png" --out "$ICONSET/icon_${size}x${size}.png" > /dev/null
  double=$((size * 2))
  sips -z "$double" "$double" "$WORK/icon-1024.png" --out "$ICONSET/icon_${size}x${size}@2x.png" > /dev/null
done
iconutil -c icns "$ICONSET" -o "${1:-Resources/AppIcon.icns}"
if [[ $# -gt 0 ]]; then exit 0; fi

mkdir -p docs/assets
cp "$WORK/icon-1024.png" docs/assets/icon.png

echo "Resources/AppIcon.icns"
echo "docs/assets/icon.png"
