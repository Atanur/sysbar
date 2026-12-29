---
name: sysbar
description: Native macOS app that puts a window switcher, launcher, dictation, timers and a system monitor around the notch.
---

# sysbar

Sysbar is a Swift app for macOS 14 or later on Apple silicon. [CONTRIBUTING.md](../CONTRIBUTING.md) tells where the code is and how to make a change. You need Xcode 26 or later.

Run an operation only with its command in the table. If it fails, do the next step that it prints.

Select the operation:

- After each change, run `test`. It does all local pull request checks.
- To try the change in the app, run `build`. It makes `build/Sysbar.app` and does not start or install it.
- To see the version and the changes since the last release, run `status`.
- Only the maintainer decides about a `release`. Write the notes in `CHANGELOG.md` first.

For a change of the settings window, also do the job skill `settings-check` in `.hq/job-skills/`.

| Operation | Use | Command | Check | Undo | Approval |
| --- | --- | --- | --- | --- | --- |
| build | To make the release app for a try on this Mac | `hq product run build` | `codesign --verify --deep --strict build/Sysbar.app` | `rm -rf build/Sysbar.app` | none |
| test | After each change and before a pull request | `hq product run test` | `grep -q "pull request checks passed" build/check-pr.log` | `rm -f build/check-pr.log` | none |
| status | To see the version, the last tag and the commits since that tag | `hq product run status` | `grep -qx "commit: $(git rev-parse HEAD)" build/status.txt` | `rm -f build/status.txt` | none |
| release | To publish a version: GitHub release, Homebrew tap and website | `hq product run release --var version=1.2.3` | `gh release view v{version} --json assets --jq ".assets[].name" \| grep -qx Sysbar-{version}.zip` | none | public-post |
