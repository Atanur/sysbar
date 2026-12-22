<p align="center">
  <img src="docs/assets/icon.png" width="128" height="128" alt="Sysbar icon">
</p>

<h1 align="center">Sysbar</h1>

<p align="center">
  <a href="https://github.com/Atanur/sysbar/releases"><img src="https://img.shields.io/github/downloads/atanur/sysbar/total?label=downloads&color=4c8f66" alt="Downloads"></a>
  <a href="https://github.com/Atanur/sysbar/releases/latest"><img src="https://img.shields.io/github/v/release/atanur/sysbar?label=release&color=4c8f66" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B%20%C2%B7%20Apple%20silicon-555" alt="macOS 14+ on Apple silicon">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/atanur/sysbar?color=555" alt="MIT license"></a>
</p>

<p align="center">
  Everything you reach for, around the notch.<br>
  <a href="https://sysbar.atanur.dev"><b>sysbar.atanur.dev</b></a> · <a href="CHANGELOG.md">What's new</a>
</p>

Sysbar brings the tools you reach for every day into the space around the MacBook notch, or the menu bar: a window switcher, keyboard window arranging, a ⌘Space Command Bar, on-device dictation and meeting notes, clipboard history and Stash, timers, keep awake, fan control, text copied from anywhere on the screen, the keyboard backlight, the limits of your coding agents and a system monitor. Turn on only what you need, or write your own extension in JavaScript. Native, free and open source.

<p align="center">
  <img src="docs/assets/shots/panel.png" width="600" alt="Sysbar's panel opened from the MacBook notch: cards for CPU, GPU, memory, power, disk and network, each with a graph, and the busiest apps">
</p>

## Install

```bash
brew install --cask atanur/sysbar/sysbar
```

Or download the latest zip from [Releases](https://github.com/Atanur/sysbar/releases/latest). Needs macOS 14 or later on Apple silicon.

## Why Sysbar

- **Glanceable.** Thin level bars and fixed-width numbers, so the menu bar never jumps.
- **Light.** Under 1% of one core and about 20 MB of memory at rest, with only Monitoring on; each extension you turn on adds its own. It stops sampling while the Mac sleeps.
- **Honest.** It shows what can be measured, and labels estimates as estimates.
- **Private.** No accounts, no analytics. The only requests it makes are an update check every 30 minutes, which you can turn off, the speech models you choose to download and the SSH sessions you set up. With Agent usage on, your own coding tools contact their own services, and only the optional OpenCode Go switch makes Sysbar send a key, to opencode.ai. Dictation runs on your Mac.

## What it does

| | |
|---|---|
| **[Around the notch](https://sysbar.atanur.dev/notch/)** | Move Sysbar out of the menu bar into an island around the notch, or a small capsule on displays without one. Every feature gets a place in its ears: choose the side, the order and when it shows. |
| **[Switcher](https://sysbar.atanur.dev/window-switcher/)** | Hold ⌘ and press Tab for every window of every app, on every desktop, under the notch, with optional window previews. |
| **[Arrange](https://sysbar.atanur.dev/arrange-windows/)** | Halves, thirds, quarters and displays from the keyboard, with gaps, tiling of every window and saved layouts. |
| **[Command Bar](https://sysbar.atanur.dev/command-bar/)** | Press ⌘Space to open apps and files, run Sysbar's actions and the Mac's commands, do sums, convert units and currencies, translate text and search the web. What you use most comes first. |
| **[Dictation](https://sysbar.atanur.dev/dictation/)** | Hold fn⇧ and speak: Whisper models turn it into text on your Mac and type it where you are. Nothing you say leaves it. |
| **[Text from screen](https://sysbar.atanur.dev/text-from-screen/)** | Press a shortcut you record (or run it from the Command Bar, with no shortcut), draw a rectangle, and the text in it is copied to the clipboard and shown by the notch for a moment. Read on your Mac with the system's text recognition, in the languages you choose or detected for you; the picture is deleted at once. |
| **[Keyboard light](https://sysbar.atanur.dev/keyboard-light/)** | Set the MacBook keyboard backlight's brightness by hand, or let it go out when you are idle, glow as you type, follow how fast you type or breathe slowly. It can also flash when a timer ends and pulse when the Mac gets hot. Needs a MacBook with a backlit keyboard. |
| **[Profiles](https://sysbar.atanur.dev/profiles/)** | Not an extension but part of Sysbar: name a set of changes (keep awake, keyboard light, brightness, Wi-Fi, Low Power Mode, sound devices, which extensions are on, how the notch looks) and let the charger, an app, the clock or a display switch it on. Everything is put back afterwards. Duplicate, export and import profiles. |
| **[Meetings](https://sysbar.atanur.dev/meetings/)** | Record a call in Zoom, Teams or Meet and get it written down on your Mac, with what you said and what the others said. |
| **[Clipboard history](https://sysbar.atanur.dev/clipboard-history/)** | Search what you copied: text, links, images and files. Stays on your Mac. |
| **[Stash](https://sysbar.atanur.dev/stash/)** | Drop files and text on the notch to keep them in named stashes until you need them. |
| **[Timers](https://sysbar.atanur.dev/timers/)** | Focus rounds with short and long breaks, and countdowns, as rings beside the notch. |
| **[Agent usage](https://sysbar.atanur.dev/agent-usage/)** | See how much of the limits of Claude Code, Gemini (Antigravity), Copilot and Codex you have used, and what OpenCode used, as a tab and as icons beside the notch. Sysbar reads no sign-in. |
| **[Keep awake](https://sysbar.atanur.dev/keep-awake/)** | A Keep awake tab keeps a laptop running with the lid closed, for a set time, while charging, or while an app is open. |
| **[System monitor](https://sysbar.atanur.dev/system-monitor/)** | CPU, GPU, memory, power, disk and network in the menu bar, with a graph per metric and the busiest apps. |
| **[Temperature and fans](https://sysbar.atanur.dev/fan-control/)** | A Fans tab shows what is warming the Mac, each part's temperature, a graph and every fan's pace. Get a warning only when the heat is unusual, and set fan speeds by hand. |
| **[Servers over SSH](https://sysbar.atanur.dev/server-monitoring/)** | Watch a Linux server or another Mac with your own ssh keys. Nothing to install on it. |
| **[Extensions](https://sysbar.atanur.dev/extensions/)** | Turn on only the features you use: Settings › Extensions shows each one with what it may access, and turns it on, off or removes it. Write your own in JavaScript, with no Apple account: commands in the Command Bar, an item beside the notch and a tab of its own. |

Sysbar comes with Monitoring only. Every other feature above is an extension that starts off: the first-run welcome lets you choose them, and Settings › Extensions turns each on or off later.

Sysbar is in 13 languages and follows your system language. Every feature is explained on the [website](https://sysbar.atanur.dev).

## Write an extension

An extension is a folder with a `manifest.json` and a `main.js`. Copy [Extensions/Template](Extensions/Template),
load it in **Settings › Extensions › Add › Load Folder…**, and it reloads every time you save. It can only do what its
manifest asks for and you allow: requests to the hosts it lists, notifications, the clipboard. The
[guide](Extensions/README.md) has the API, and [sysbar.d.ts](Extensions/sysbar.d.ts) its types.

## Build from source

```bash
git clone https://github.com/atanur/sysbar.git
cd sysbar
./scripts/bundle.sh
open build/Sysbar.app
```

Sysbar is not on the App Store: it reads power data through a system interface the App Store does not allow.

## Contributing

Run `./scripts/check-pr.sh` locally before pushing. It is the only pull request check.

Bug reports, translations, extensions and pull requests are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) covers building, testing, translating and releasing. Please report security problems privately as described in the [security policy](.github/SECURITY.md), and accessibility barriers as described in [ACCESSIBILITY.md](ACCESSIBILITY.md).

## License

[MIT](LICENSE)
