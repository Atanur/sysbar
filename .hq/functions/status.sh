#!/bin/bash
# status: write the version and the changes since the last release. It only reads local Git data.
set -euo pipefail
tag="$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null)" || {
  echo "This checkout has no release tag. Next step: git fetch origin --tags" >&2
  exit 1
}
mkdir -p build
{
  echo "commit: $(git rev-parse HEAD)"
  echo "branch: $(git rev-parse --abbrev-ref HEAD)"
  echo "changed files: $(git status --porcelain | wc -l | tr -d ' ')"
  echo "app version: $(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
  echo "last release tag: $tag"
  echo "commits since the tag: $(git rev-list --count "$tag..HEAD")"
  git log --no-merges --format='  %s' "$tag..HEAD"
} > build/status.txt
cat build/status.txt
