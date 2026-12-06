#!/usr/bin/env bash
# The checks a pull request goes through before it is merged. CI runs them on every pull request
# (.github/workflows/pull-request.yml); run them yourself before you push:
#
#   scripts/check-pr.sh [--base REF]          every check below
#   scripts/check-pr.sh STEP [--base REF]     one of them
#
# Steps:
#   tests     a change to Sources/SysbarCore comes with a change under Tests/. When every check runs this is
#             only a warning; on its own (as CI runs it) it fails. SYSBAR_NO_TESTS_NEEDED=1 skips it, which CI
#             sets for pull requests labelled no-tests-needed.
#   strings   every translation is complete (scripts/strings.py check)
#   site      docs/ is what scripts/changelog.py site and scripts/pages.py build from CHANGELOG.md and site/
#             (checked in a copy, so your files are never rewritten; docs/sitemap.xml is left out, as its dates
#             come from git)
#   build     swift build
#   test      swift test
#   code      prints true when the change touches more than the website and the Markdown docs, else false
#             (CI uses it to skip the macOS build for pull requests that change only those)
#
# REF is what the change is compared against: origin/main by default. Changes that are not committed yet
# count too.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

BASE="origin/main"
STEP="all"
while [ $# -gt 0 ]; do
  case "$1" in
    --base) BASE="${2:?--base needs a ref}"; shift 2 ;;
    tests|strings|site|build|test|code|all) STEP="$1"; shift ;;
    -h|--help) sed -n '2,23p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown argument: $1 (see scripts/check-pr.sh --help)" >&2; exit 2 ;;
  esac
done

# Source whose logic the unit tests can reach, and where the tests live.
TESTABLE='^Sources/SysbarCore/.*\.swift$'
TESTS='^Tests/'
# Files that never need the Swift build: the website, its sources and generators, and Markdown docs.
# CHANGELOG.md is the exception, as a unit test reads it (ChangelogTests).
SITE_ONLY='^(docs/|site/|scripts/(pages|changelog|indexnow)\.py$|\.github/ISSUE_TEMPLATE/|\.github/[^/]*\.md$|[^/]*\.md$)'
NEEDS_TESTS_TOO='^CHANGELOG\.md$'

changed_files() {
  if ! git rev-parse --verify --quiet "$BASE^{commit}" >/dev/null; then
    echo "cannot find $BASE; fetch it first (git fetch origin main) or pass --base" >&2
    return 1
  fi
  {
    git diff --name-only "$BASE...HEAD"
    git diff --name-only HEAD
    git ls-files --others --exclude-standard
  } | sort -u
}

step_code() {
  local files
  files="$(changed_files)"
  [ -n "$files" ] || { echo false; return 0; }
  if printf '%s\n' "$files" | grep -Eq "$NEEDS_TESTS_TOO" || printf '%s\n' "$files" | grep -Evq "$SITE_ONLY"; then
    echo true
  else
    echo false
  fi
}

step_tests() {
  echo "▶ code changes come with tests (against $BASE)"
  if [ "${SYSBAR_NO_TESTS_NEEDED:-}" = "1" ]; then
    echo "skipped: the pull request is labelled no-tests-needed"
    return 0
  fi
  local files untested
  files="$(changed_files)"
  if printf '%s\n' "$files" | grep -Eq "$TESTS"; then
    echo "ok: tests changed"
    return 0
  fi
  untested="$(printf '%s\n' "$files" | grep -E "$TESTABLE" || true)"
  if [ -z "$untested" ]; then
    echo "ok: nothing in Sources/SysbarCore changed"
    return 0
  fi
  echo "These files change logic in Sources/SysbarCore, but no test changed:"
  printf '%s\n' "$untested" | sed 's/^/  /'
  echo "Add or update a test in Tests/SysbarCoreTests (see CONTRIBUTING.md). If no test can apply,"
  echo "say why in the pull request; a maintainer can label it no-tests-needed."
  return 1
}

step_strings() {
  echo "▶ translations"
  python3 -I scripts/strings.py check
}

step_site() {
  echo "▶ website is built from its sources"
  local copy status=0
  copy="$(mktemp -d)"
  mkdir -p "$copy/scripts"
  cp scripts/pages.py scripts/changelog.py "$copy/scripts/"
  cp -R site docs CHANGELOG.md "$copy/"
  if ! (cd "$copy" && python3 -I scripts/changelog.py site >/dev/null && python3 -I scripts/pages.py >/dev/null 2>&1); then
    rm -rf "$copy"
    echo "the site generators failed; run scripts/changelog.py site and scripts/pages.py to see why"
    return 1
  fi
  diff -rq -x sitemap.xml docs "$copy/docs" || status=$?
  rm -rf "$copy"
  if [ "$status" -ne 0 ]; then
    echo "docs/ differs from what its sources build. Run scripts/changelog.py site and scripts/pages.py,"
    echo "and commit the result (edit site/ and CHANGELOG.md, not the generated pages)."
    return 1
  fi
  echo "ok"
}

step_build() {
  echo "▶ swift build"
  swift build
}

step_test() {
  echo "▶ swift test"
  swift test
}

case "$STEP" in
  code) step_code; exit 0 ;;
  all) ;;
  *) "step_$STEP"; exit $? ;;
esac

failed=""
step_tests || echo "⚠ only a warning here; CI fails on it unless the pull request is labelled no-tests-needed"
echo
step_strings || failed="$failed strings"
echo
step_site || failed="$failed site"
echo
if step_build; then
  echo
  step_test || failed="$failed test"
else
  failed="$failed build"
fi

echo
if [ -n "$failed" ]; then
  echo "✖ pull request checks failed:$failed"
  exit 1
fi
echo "✔ pull request checks passed"
