# Contributing to Sysbar

Thanks for helping. Bug reports, translations and pull requests are all welcome.

## Before you start

- **Bugs and ideas:** open an issue with the templates under [Issues](https://github.com/Atanur/sysbar/issues/new/choose).
  For a bug, include the Sysbar version (Settings › About), your Mac model and macOS version.
- **Security problems:** do not open an issue; see [SECURITY.md](.github/SECURITY.md).
- **Larger changes:** open an issue first, so we can agree on the approach before you write it.
  Small fixes can go straight to a pull request.

## Setting up

You need a Mac with Apple silicon, macOS 14 or later, and Swift 6 (Xcode 16 or its command line
tools). Sysbar has no outside dependencies.

```bash
swift build                  # debug build
swift test                   # unit tests
./scripts/check-pr.sh        # everything CI checks on a pull request
./scripts/bundle.sh          # release app in build/Sysbar.app
./scripts/make-icon.sh       # redraw the icon from scripts/make-icon.swift
./scripts/strings.py extract # refresh the English source strings
./scripts/strings.py check   # verify every translation is complete
```

### Development signing and relaunching Sysbar Beta

Quit the running edition first. Use the same Apple Development identity on each rebuild,
then relaunch the purple Sysbar Beta icon from this worktree.

```bash
DEV_SIGN_IDENTITY="Apple Development: Your Name (TEAMID)" ./scripts/bundle.sh
open "build/Sysbar Beta.app"
```

Beta uses `com.atanur.sysbar.beta`. Grant Accessibility, Screen Recording and Microphone
separately as needed. It starts with clean settings. To copy release preferences once,
quit both apps and run this before first launch (it replaces Beta preferences).

```bash
defaults export com.atanur.sysbar - | defaults import com.atanur.sysbar.beta -
```

Beta skips release updates and cannot use fan control or closed-lid keep awake.
Without a development identity, the ad hoc build remains `build/Sysbar.app`.
Release scripts ignore the development identity.

To verify Accessibility after a rebuild or release, quit both apps and run
`open "build/Sysbar Beta.app" --args --switcher-list "$TMPDIR/sysbar-beta-windows.txt"`.
The first line of the report should read `trusted: true` from the app's
`AXIsProcessTrusted()` check. The report also contains window information.

### Diagnostic flags

Pass these to the app's binary when checking sensors, fans or a remote server:

| Flag | What it does |
|---|---|
| `--probe` | prints every raw sensor reading once |
| `--remote-test HOST [USER [PORT [KEY]]]` | samples a server twice over ssh, exactly as the app does |
| `--remote-script` | prints the script sent to servers |
| `--smc-keys=PREFIX` | lists readable SMC keys, e.g. `Tp` for CPU temperatures |
| `--smc-raw=KEY,KEY` | prints SMC keys' types and raw bytes, read only |
| `--fan-test` | sets the fans to manual 60 %, prints the SMC readings, then returns them to automatic |
| `--thermal-panel-test` | opens the popover, shows and hides the thermal panel, and prints its frame |
| `--no-lid` | makes a laptop act like a Mac without a lid, to try its keep-awake menu |
| `--l10n-sample` | prints a few strings and numbers in the current language |
| `--render-menubar PATH` | writes the menu bar readout as a PNG in light and dark |
| `--open-popover` | opens the popover right after launch, for measuring its cost |
| `--popover-cycles N` | opens and closes the popover N times and prints the memory footprint after each close |
| `--settings-cycles N` | does the same with the settings window, showing every page |
| `--update-now` | checks for a release at once and installs it, as the Update button does |

### Where the numbers come from

| Metric | Source |
|---|---|
| CPU, memory, disk, network | macOS kernel counters |
| GPU usage | the graphics driver's statistics |
| Total power | the System Management Controller |
| GPU and Neural Engine power | energy counters |
| Battery | the battery's registry entry |
| Per-app values | the kernel, and `nettop` for network, for your own user's processes |

CPU and memory power cannot be read without root on current macOS, so Sysbar leaves them out
rather than guess. Per-app energy is the system's own estimate and is lower than total power.
Per-app network covers TCP and UDP sockets without loopback traffic.

## How the code is laid out

- `Sources/SysbarCore` holds the samplers, parsers and formatting, with no UI. Logic goes here,
  where it can be tested.
- `Sources/Sysbar` is the AppKit and SwiftUI app.
- `Sources/SysbarFanHelper` is the root helper for fan speeds and keeping the lid closed awake.
  Changes to it need extra care; keep what it can do as narrow as it is today.
- `Sources/Sysbar/Modules` holds Sysbar's own features, one module each (`SysbarModule`): its
  shortcuts, its item on the island, its Command Bar commands, and what removing it undoes. A new
  feature is a new module added to the list in `StatusController`, plus its entry in `FeatureID`
  (`Sources/SysbarCore/FeatureManifest.swift`), which says what it may access and why.
- `Sources/Sysbar/Extension*.swift` runs extensions written in JavaScript; `Extensions/` has their
  guide, types, template and examples. An extension needs no change here: see
  [Extensions/README.md](Extensions/README.md). Anything that widens what an extension can reach
  needs the same care as the helper.
- `Tests/SysbarCoreTests` covers the core library with Swift Testing.

## Making a change

1. **Test it.** Add or update tests in `Tests/SysbarCoreTests` for any logic you change, and run
   `swift test`.
2. **Translate it.** Every string people see goes through `L("English text")`. After adding or
   changing one, run `./scripts/strings.py extract`, add the translation to every language in
   `Resources/Localization`, and check with `./scripts/strings.py check`. If you cannot translate a
   language, say so in the pull request and it will be filled in.
3. **Commit it.** Messages follow `type: what changed`, with `feat`, `fix`, `perf`, `refactor`,
   `docs`, `test` or `chore`, for example `fix: keep the website from scrolling sideways on phones`.
4. **Check it in the app.** Build with `./scripts/bundle.sh`, open `build/Sysbar.app`, and try the
   change, with VoiceOver too if it touches the UI (see [ACCESSIBILITY.md](ACCESSIBILITY.md)).
5. **Describe it.** In the pull request, say what people will notice. The maintainer writes the
   [CHANGELOG.md](CHANGELOG.md) entry when the release is cut.

Keep Sysbar light: it runs all day, so new work should not sample more often, keep more in memory,
or wake the CPU when nothing is shown.

## Pull request flow

1. **Branch** from `main` in your fork, and keep one change per pull request.
2. **Check it locally** with `./scripts/check-pr.sh` before you push. It runs what CI runs, against
   `origin/main` (pass `--base REF` for another base), and counts changes you have not committed yet:
   - a change to `Sources/SysbarCore` comes with a change under `Tests/` (only a warning locally)
   - `./scripts/strings.py check`: every translation is complete
   - `docs/` is what `scripts/changelog.py site` and `scripts/pages.py` build from `CHANGELOG.md` and
     `site/` (checked in a copy, so your files are not rewritten)
   - `swift build` and `swift test`

   Run one step on its own with `./scripts/check-pr.sh tests|strings|site|build|test`.
3. **Open the pull request** and fill in the template. CI
   ([.github/workflows/pull-request.yml](.github/workflows/pull-request.yml)) runs the same checks:
   translations and the website on every pull request, and the Swift build and tests on an Apple
   silicon runner (macOS 26, Xcode 26 or later) when the change touches more than the website and the
   Markdown docs. A new push cancels the run still going for the same pull request.
4. **No tests?** If a change to `Sources/SysbarCore` really cannot be tested, say why in the pull
   request. A maintainer can label it `no-tests-needed`, which turns that check off.
5. **Review and merge.** A maintainer reviews once the checks pass, and tries larger changes in the
   app. CI never signs, notarizes or releases anything, and uses no secrets, so pull requests from
   forks run the same way as any other.

## Website

[sysbar.atanur.dev](https://sysbar.atanur.dev) is the `docs/` folder, deployed to Cloudflare with
`npx wrangler deploy`.

- `docs/index.html` is the landing page. Its "What's new" section is written by
  `scripts/changelog.py site`, so edit CHANGELOG.md rather than the page.
- The guide pages and the other languages' pages are fragments in `site/pages/`, which
  `scripts/pages.py` builds into `docs/` with `site/template.html`, along with `docs/changelog/`
  and `docs/sitemap.xml`.

## Releasing

1. Write the notes in [CHANGELOG.md](CHANGELOG.md): a `## <version> — <date>` heading and a few
   `- ` items for people who use the app. `scripts/changelog.py draft` lists the commits to write
   them from. Commit them as `docs: changelog for <version>` and push.
2. Run `scripts/ship.sh` to see the plan, then `scripts/ship.sh --publish`. It sets the version,
   builds, signs and notarizes the app, tags and publishes the GitHub release, updates the Homebrew
   tap, and deploys the website.

Signing needs `SIGN_IDENTITY` (a Developer ID Application certificate) and `NOTARY_PROFILE` (from
`xcrun notarytool store-credentials`), set in the environment or in `~/.config/sysbar/release.env`.
Without them the build is ad-hoc signed and the in-app updater will not accept it.

## Code of conduct

Everyone taking part is expected to follow the [code of conduct](CODE_OF_CONDUCT.md).

## License

By contributing, you agree that your work is released under the [MIT license](LICENSE).
