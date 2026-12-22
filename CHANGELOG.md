# Changelog

What changed in each release of Sysbar, newest first. The app shows the notes of its own version in
Settings › About, and the website and GitHub releases show the same text.

## 0.26.0 — 2026-12-22

- **Memory in use, beside what is taken.** The Memory card now shows app and system memory, with a second line in its graph for Memory Used, which adds compressed pages; both figures are in its tooltip. The menu bar and the notch show the first. Remote Macs do the same.
- **The Load card is gone.** It mostly repeated the CPU card, so it has been removed from this Mac and from remote devices.

## 0.25.0 — 2026-12-22

- **A download button beside Settings.** When a new version is out, the panel shows a download button next to the gear, on every tab; one click installs it. It replaces the update banner, so "Skip this version" is gone.
- **Updates found sooner.** Sysbar now looks for a new version when it starts and every 30 minutes, instead of once a day. You can still turn the automatic check off in Settings › General.

## 0.24.0 — 2026-12-22

- **Watch several remote devices at once.** Choosing another device no longer disconnects the one you were looking at. Each stops after its own keep-monitoring time once the panel closes.
- **The process list groups by app.** The Command Bar's process list now shows one row per app with its total CPU and memory; press ⌘G to see every process. Quitting an app with several processes asks first.
- **Load as a percentage.** The Load card shows the 1 minute load as a share of the cores, with the raw averages in its tooltip, and you can now switch it on for this Mac too.
- **More from remote machines.** The Disk card shows free space. The process table gains Net and GPU columns for Macs, and Net for Linux servers you reach as root.

## 0.23.1 — 2026-12-21

- **Timers and the stash can show only while they are in use.** In the notch's ear settings, Timer and Stash now offer "While on, and when open": the icon is on the closed island while a timer runs or the stash holds something, and always on the open island. Before, a running timer could only be shown always or not until the island opened.
- **Leave a tab off the island.** Timer, Stash, Clipboard, the fans, Keep awake and Keyboard light can now be set to "Never", as Agent usage already could; their shortcuts, the Command Bar and the menu bar still open them. System and Extensions stay.

## 0.23.0 — 2026-12-20

- **An arrow for what does not fit beside the notch.** The right ear shows its first three icons and puts the rest behind an arrow; rest the pointer on it and they slide out beside it. The readouts do the same on the left, so "Bars and values" and "Values only" no longer cut some off. The "Readouts shown" setting is gone: every readout you turn on is shown, and the battery comes on top.
- **The island opens on a click by default.** Resting the pointer on it no longer opens it unless you choose that in Settings. The "Show a preview" option is removed.
- **Switching to an app with no window works.** The Switcher now brings a window back for a running app that has none, such as WhatsApp with its window closed.
- **Pick the color format right where you copy.** After the eyedropper, the copied-color popup has HEX, RGB, HSL, OKLCH, Display P3, Swift and CSS to copy it again in another format.
- **Fixes.** Recording a shortcut works again after clearing it, including ⌘Space; Open at login opens Login Items when macOS needs your approval; the fan warning clears once you have allowed the helper; turning off a coding tool's icon stops reading it as well.

## 0.22.2 — 2026-12-19

- **Profiles can darken the screen and set any level in 10% steps.** The Display brightness action now goes down to 0%, so a profile can turn the built-in screen fully dark and a later one can bring it back. The Keyboard light action offers Off and 10% to 100% in 10% steps; volume already did.

## 0.22.1 — 2026-12-19

- **Profiles in the Command Bar.** Your profiles are listed first when you open it, the ones you choose most at the top. Choose one to turn it on by hand, even when its triggers do not hold. It stays on until the triggers pick a different profile, and choosing it again hands control back to them.
- **Listening Ports shows where each one runs from.** Ports are grouped by folder like a tree, so `project/mobile` and `project/backend` sit side by side under `project`, and a folder's ports are listed under it. Each port is one line, without the leading colon.
- **Shortcuts drawn as keys.** The hints at the bottom of the process and port lists show each shortcut as a key cap beside its label.
- **Simpler ports.** Force Parent, Show Info and Copy Info are gone; Quit, Force Kill, Kill Parent and Name Port stay.

## 0.22.0 — 2026-12-19

- **Color picker.** A new built-in extension. Pick any color on screen with the eyedropper from the Command Bar, a shortcut you record, or an optional menu bar button, and it is copied in the format you choose: HEX, RGB, HSL, OKLCH, Display P3, or a Swift or CSS snippet. Type or paste a color in the Command Bar (hex, rgb, hsl, oklch, display-p3 or a color name) to convert it. A short history keeps your colors across restarts, with favorites and named groups; click one to copy it again.
- **Folder search in the Command Bar.** Type `/` or `folder:` (or use the folder toggle) to find folders, newest used first and pinned ones on top. Press ⌘K for Open in Finder, Search Inside, Show in Finder, Copy Path, Reveal Parent, Pin, and Move Finder Selection Here. Search Inside scopes the search to that folder, and Escape steps back out. The Command Bar settings can hide Library folders and package contents and cap the results.
- **Processes and ports reach Kill Process and Port Manager.** Sort processes by CPU or memory, Kill All with the same name, Restart an app, Copy Path and Show in Finder. For ports: Kill Parent, Show Info, Copy Info and `kill port 3000`. A process that will not quit stays listed as "still running", ⌘↩ force kills it, and system processes always ask first. Give a port a name with ⌘N.
- **Translate is easier to start.** The text box takes the keyboard as soon as the mode opens, the language menus list your recent languages first, and one click brings back your last pair. Choosing the same language on both sides swaps them instead of translating into itself.
- **A tidier Fans tab.** The cards are the same height, and the unselected Timer button in the rail is gray.

## 0.21.1 — 2026-12-18

- **Opening a profile no longer crashes Sysbar.** The action list read Bluetooth's state, which makes macOS ask for a permission it cannot show. The Bluetooth action is gone; Wi-Fi and Low Power Mode stay.
- **A simpler profile list.** The drag handle is gone; a row's menu moves it up or down.
- **Three starter profiles that need no app:** Desk (an external display is connected), Night (23:00 to 07:00) and Battery (on battery).

## 0.21.0 — 2026-12-18

- **Profiles.** A new page in Settings, part of Sysbar and not an extension. A profile turns on by itself when the charger is plugged in, the battery crosses a level, an app is open, a schedule holds, an external display is connected or you are away, and the first matching profile in your list wins. It can use what every extension offers (Keep awake in all its ways, the keyboard light and its modes, fans, timers), set the display brightness and volume, Wi-Fi and Low Power Mode, pick the sound output and input, mirror displays or choose the main one, decide which extensions are on and how the notch and menu bar look, and run a shortcut or scripts. When a profile ends, what it changed is put back. Three starter profiles are in the list, switched off.
- **Duplicate, export and import profiles.** Copy a profile, or save one or all to a `.sysbarprofiles` file. Imported profiles arrive switched off, are checked on the way in, and never bring in shortcuts or scripts.
- Low Power Mode goes through Sysbar's helper, so set the helper up once from the Keep awake or Fans tab.

## 0.20.2 — 2026-12-17

- **Breathing now feels like breathing.** The keyboard light used to fade out evenly and then snap back on. It now follows a smooth curve, easing at the dim and bright ends, and takes the same time to fall as to rise.

## 0.20.1 — 2026-12-17

- **The notch's two lists are easier to use.** Each side scrolls, showing about four rows, and a blue line shows where a dragged row will land. Items set to Never (the Switcher, Command Bar and Arrange buttons, for example) are no longer listed; a + menu above each side brings one back.
- **Less text on the Notch page.** The two long notes under the lists are one short line, and the island's "Only when the pointer is on it" choice is now "On hover", so its row no longer wraps.

## 0.20.0 — 2026-12-17

- **The Notch page shows both sides at once.** What sits left and right of the notch are two lists side by side. Drag a row to reorder it or across to the other side, or use its menu, which also sets when it shows. Moving an item to the other side works again.
- **The readout look now lives with Monitoring.** Style, colored bars, the battery threshold and how many readouts show beside the notch are on Extensions › Monitoring, under the Menu bar or Notch group, instead of being repeated on the Notch page.
- **Settings follow where Sysbar lives.** Monitoring, Timers, Temperature and fans, Agent usage and your own extensions now talk about the menu bar or the island, whichever you use, and leave out settings that only apply to the other.
- **Less clutter, clearer icons.** The closed/open notch preview and the strip of menu bar bars are gone from the Notch and Menu bar pages, and the two pages have new sidebar icons.
- **Settings › General checks for updates every time it opens**, so the answer under Check for updates is current.

## 0.19.0 — 2026-12-17

- **System is now called Monitoring**, in the app and on the website, in every language. Its page, its tab and its row in Settings › Extensions say Monitoring from now on. What you chose stays chosen: the readouts, their order and the layout keep working as they were.
- **Monitoring can be turned off**, like every other extension. Its switch in Settings › Extensions now works: while it is off, the panel's tab and the readouts hide, and Sysbar stops sampling and gives its history back, so it measures and keeps nothing. Turn it back on any time.
- **Remote machines show everything they can read.** A Mac now reports its disk and GPU load, and a Linux server reads AMD and Intel GPUs too, so those cards no longer stay missing. A card you switched on that the machine cannot report shows **No data** with an icon, instead of disappearing. While a card waits for its first reading it shows a skeleton, not a dash.
- **Cards of other machines follow the wide panel under the notch** (rows of three), and each machine has its own **Card layout** on its page under Devices.

## 0.18.2 — 2026-12-17

- **The panel's cards are now set on System's page**, under In the panel, beside Card layout and the table, instead of on This Mac's page under Devices. Switching a metric off in Readouts or Table columns never changed the panel's cards, which made it look as if nothing happened. Other machines still choose their cards on their own page.
- **Readouts** now sits under a heading with the name of where Sysbar lives (Menu bar, Notch or Top of screen), and comes after the panel.
- **System** shows its switch turned on and locked, in its page and in the Extensions list, instead of the words "Always on".

## 0.18.1 — 2026-12-17

- **Agent usage** no longer misses the end of what a tool reports. Sysbar could stop reading a tool's answer a moment before it was complete, so a limit near the end could go missing.
- **Text from screen** reads the text on a thread of its own, so the rest of Sysbar keeps running smoothly while it works.

## 0.18.0 — 2026-12-17

- **A new Settings window.** The sidebar has five rows that stay the same however many extensions and machines you add: General, the place Sysbar lives (named Menu bar, Notch or Top of screen after where it is), Extensions, Devices and About.
- **Extensions** is one list with a search field: System first, then every extension A to Z, Sysbar's own and the ones you added alike. Each has its switch in the list, and an orange mark when it lacks a permission it needs; the same mark shows on the Extensions row of the sidebar. A row opens the extension's page, and a back button (or ⌘[) takes you back to the list.
- **Every extension's page is laid out the same way**: its switch at the top, an orange note only while it needs a permission, its settings, and **About this extension** with who made it, its version and Remove. While an extension is off, its settings are hidden and the page says what it would use. Long lists, such as ignored apps, shortcuts or the dictation vocabulary, open as a page of their own.
- **One place for each control.** What you change while using a feature now lives only in its tab: the Keyboard light modes and sliders, the backlight switch, Keep awake's mouse mover, and clearing the clipboard history. Settings keeps what you set once, and says where the rest went, with a button that opens the tab.
- **The place page** has the Menu bar / Notch choice, moved here from General, and only the settings of the place in use: in the menu bar, how the readouts look and the background of Sysbar's popups; around the notch, what sits on either side of it, the readouts, behaviour, look and displays. When a limit of **Agent usage** counts as high is now set on the Agent usage page.
- **Devices** is a list of this Mac and your machines, with Find on this network and Add manually.
- **Timers**: a round started from the tab with a length of its own no longer changes the plan saved in Settings, and keeps its lengths if Sysbar restarts.

## 0.17.1 — 2026-12-16

- **Keyboard light**: Typing glow and Typing speed now also follow Command, Option, Control, Shift, fn and Caps Lock, and the volume, mute, brightness and media keys. Before, only the keys that are not modifiers counted, so the light stayed dark while you changed the volume or held a shortcut.

## 0.17.0 — 2026-12-16

- **Keyboard light**: a new extension, off until you turn it on, for MacBooks with a backlit keyboard. Turn the keyboard backlight on or off, and set its brightness in percent, from its own tab on the island and in the menu bar's panel, from Settings › Extensions › Keyboard light, or from the Command Bar. It remembers the brightness the light had and comes back to it. macOS ignores the light while the lid is closed, so the controls are unavailable until you open it. It is not offered on a Mac without a keyboard backlight.
- Four modes for it. **Off when idle** puts the light out when you have not used the keyboard or mouse for a while (10 seconds to 5 minutes) and brings it back when you do. **Typing glow** keeps the light dim, brightens it the moment you press a key and dims it again about half a second after you stop. Typing glow and Typing speed need the Accessibility permission to follow what you type in other apps, because macOS hides those keys otherwise; Sysbar only notes that a key was pressed, never which one. **Typing speed** makes the light brighter the faster you type. **Breathing** lets it rise and fall slowly, between two levels and at a pace you choose. Your own brightness is put back when you leave the mode or quit Sysbar.
- The keyboard light can also speak for the rest of Sysbar, in any mode: it flashes when a timer ends, pulses a few times when the Mac gets hot, and dims while Dictation or a call is being recorded. A keyboard you have turned off only flashes for a timer. Each can be turned off in Settings › Extensions › Keyboard light.

## 0.16.3 — 2026-12-14

- After switching apps with Option-Tab, the keyboard focus now lands in the app you switched to. Before, it could stay in Sysbar for a moment, so pasting into the app did nothing until you clicked it.
- **Agent usage** shows Codex's limits again. Codex moves its finished sessions to a different folder after a while, and with nothing left in the old one the Codex card said "No limits to show".
- Dictation still pastes when the app does not say what is focused, and when the text could only be copied it now shows it in a popup instead of leaving you guessing.

## 0.16.2 — 2026-12-08

- The app you pick most often after typing the same letters now stays first for them. Before, nine picks counted the same as eleven, so on a Mac whose Spotlight index does not know your apps, Weather could sit above WhatsApp for "w".

## 0.16.1 — 2026-12-07

- The Command Bar learns faster: an app you pick after typing the same letters again and again now comes first for those letters, ahead of apps that are merely used more on the Mac.
- Press ⌘K on a row and choose **Remove from Recent** to take an app or command out of Recent and reset what the Command Bar learned about it.

## 0.16.0 — 2026-12-07

- **Text from screen**: a new extension, off until you turn it on. Draw a rectangle anywhere on the screen and the text in it is copied to the clipboard, with a short preview that drops from the notch. The picture is read on your Mac with the system's text recognition and deleted at once; nothing is saved or sent. Run it from a shortcut you record or, with no shortcut, from the Command Bar. macOS asks you to allow Screen & System Audio Recording the first time.
- Choose the languages to read in Settings › Extensions › Text from screen, or let macOS detect them. Lines that only wrapped within a paragraph come out as one line; lists, columns and gaps between paragraphs keep their breaks. The system's text recognition does not read Mac key symbols such as ⌘ and ⌥, so they come out as other characters.
- Every shortcut in Sysbar can now be removed with a ✕ beside it, where before only Delete while recording did it. A feature without a shortcut stays in the Command Bar.

## 0.15.0 — 2026-12-06

- **Agent usage**: a new extension, off until you turn it on, shows how much of your coding tools' limits you have used, by kind of limit: 5 hours, weekly, per-model weekly, monthly. Claude Code, Gemini (Google's Antigravity CLI) and GitHub Copilot are asked through their own commands, so Sysbar never reads their sign-ins; Codex is read from its session files (not yet checked on a real install); for OpenCode it shows what you used, from its own statistics.
- Its tab is a compact grid with a card per tool, each limit on one line with a bar and the time until it resets, and each tool gets its own icon on the island with a ring that fills as its limit does. You choose how often the limits are read (every 5 minutes to every hour, or only when the panel opens), which tools show, used or left, and, in Settings › Notch, when the icons show: always, only when a limit runs high, only when the island is open, or never.
- Optional and off by default: OpenCode Go's 5-hour, weekly and monthly limits, read with the Go key from OpenCode's own file and sent only to opencode.ai. Settings › Extensions lists what Agent usage may do as Commands (it runs your tools' own commands) and Saved keys.

## 0.14.1 — 2026-12-06

- System has a page of its own at the top of Extensions, with everything about the readouts in one place: which ones and in what order, their look, the panel's cards and apps table, and how often they refresh. The Readouts, Menu Bar and Panel pages are gone; your choices are kept.
- Notch moves under About in the Settings sidebar.

## 0.14.0 — 2026-12-06

- Sysbar now comes with System only; every other feature is an extension you choose. After this update, settings are set back once and the welcome opens to pick them again: your stashes, clipboard history, recorded calls, speech models and devices stay.
- The welcome shows every extension, with what each may access, and a last step that sets the shortcuts of the ones you chose and asks for the permissions they need: Accessibility, Screen Recording, the microphone and system audio.
- Settings › Extensions is in three groups: System, Official and Community. Turning Clipboard off no longer deletes its history; removing it does, to the Trash.
- The Command Bar opens with ⌘Space. It takes the shortcut from Spotlight while it is on and gives it back when it is turned off, another shortcut is chosen, or Sysbar quits.
- In the Command Bar's actions, a quick key that already opens another app says which.
- The island's panel no longer stays too short for the page after switching from a shorter tab, which cut off the bottom of Stash.
- Fixed a crash when settings were reset.

## 0.13.1 — 2026-12-05

- Each added extension chooses on its own page in Settings when it shows beside the notch: always, while it shows something and when the island is open, only when open, or never. The Extensions item in Settings › Notch now only says where they sit.
- The tabs of the menu bar's panel are icons only, with their names as tooltips, so every tab fits.

## 0.13.0 — 2026-12-05

- **Extensions**: Settings › Extensions lists every feature with icons for what it may access (Accessibility, the microphone, the screen, the clipboard, the internet and more), whether macOS allows it yet, and a switch. A feature that is off leaves the Settings sidebar and every menu, and **Remove** turns it off, undoes what it left (fans back to automatic, ⌘⇥ back to macOS) and moves what it kept to the Trash.
- Write your own extensions in JavaScript, with no Apple account and nothing to build: a folder with a `manifest.json` and a `main.js`, loaded with **Load Folder…** and reloaded each time you save. An extension can add commands to the Command Bar, an item beside the notch and a tab of its own, and can only do what its manifest asks for and you allow. The guide is at sysbar.atanur.dev/extensions.
- Each added extension gets its own page in Settings, with what it asks for, what it adds and its log. One that shows nothing beside the notch sleeps after a minute without use.
- With many tabs, the panel's tab bar shows only their icons, so none is cut off.

## 0.12.2 — 2026-12-05

- The Command Bar's quick keys (its modifiers with 1 to 5) now open their apps only while the bar is open. Before, they were global and opened those apps from anywhere, taking ⌘1 and friends from every other app.

## 0.12.1 — 2026-12-05

- The open island marks its tab by fading the other items beside the notch, instead of a grey backdrop behind the selected one. The Switcher, Command Bar and Arrange buttons fade with them; a recording's glyph keeps its colours.

## 0.12.0 — 2026-12-05

- **Fans** and **Keep awake** are tabs of their own now, in the menu bar's panel and under the notch. Fans shows the warmest part on a gauge with what is warming the Mac and why, each part's temperature, a graph of the last minutes, and every fan turning at its own pace, with Quiet, Balanced and Full steps when you set them by hand. Keep awake shows how long is left on a ring, with a tile for each way to keep the Mac awake.
- Every feature now has a place on the island you can choose in Settings › Notch: which side of the notch, in what order, and when it shows. The fans and keep awake can show always, while they are on, or only when the island is open; Dictation and Meetings while they record, or never.
- The Switcher, the Command Bar and Arrange can have a button on the island too: it opens the switcher, the Command Bar, or a menu that places the front window.

## 0.11.1 — 2026-12-04

- With the island shown only while the pointer is on it, or hidden in full screen, the Command Bar, the Switcher and the question about a call no longer leave a gap beside the notch: they fill the strip themselves, and join the island again when it shows.
- While the Command Bar or the Switcher is open, the island no longer opens under it when the pointer reaches the notch, and an open island closes when either one opens. The question about a call leaves an open island alone.

## 0.11.0 — 2026-12-04

- **Command Bar**: a shortcut (⌥Space until you choose another) opens a search under the notch that opens apps and files, runs Sysbar's actions and the Mac's own commands (lock, sleep, dark mode, mute, empty the trash, restart), and opens Settings pages. Results are grouped under headings, and a line beside the search shows while files are being looked for. Turn it on in Settings › Command Bar.
- It does sums ("12*7+3"), converts units ("10 km to mi") and currencies ("100 usd to try", at the European Central Bank's rates), tells the time in a city ("time in tokyo"), starts a countdown ("10m"), and searches the web ("g swift", "yt jazz", or Google for anything else).
- Translate, Currency, and the lists of processes and listening ports open in the bar itself: pick one, or type "translate hello", "kill node" or "port 3000". Translate shows the text and its translation side by side and uses Google Translate; Return copies the translation and ⌘Return types it where you were. Currency shows both currencies with their flags and the rate.
- What you open most, and lately, comes first, and so does what you chose after typing the same letters, so "c" finds Chrome if that is what you open with it. Apps also rise with how often macOS has seen them opened.
- Keep snippets that are typed where the cursor is, ":heart" for emoji, aliases for any command, and up to five apps on the bar's modifier with 1 to 5 (⌥1 to ⌥5), whose icons sit beside the search field. ⌘K opens a panel of actions for a row: show in Finder, copy the path, set an alias or assign a quick key.
- Each part of the Command Bar can be turned off on its own in Settings.

## 0.10.2 — 2026-12-04

- Meetings notices more ways a call ends: when its app quits, and when nothing has been heard for a few minutes, it asks from the notch whether the call is over, and stops by itself if no answer comes. Apps that keep the microphone after a call, such as a browser tab, no longer leave the recording running.
- You can follow a call being written down: a ring beside the notch fills as it goes, a tick shows when it is done (click it to open the transcript), and Settings › Meetings lists how far it has come. With Sysbar in the menu bar, its own item shows the same.
- Calls are written down one at a time, in the order they ended. If Sysbar quits on the way, the call is written down when it opens again instead of being lost.
- Each call's folder keeps a short log of what Sysbar saw, such as which app held the microphone and why the recording stopped.

## 0.10.1 — 2026-12-03

- Dictation's words no longer bring stray commas: the names and terms you add are given to the model in a sentence instead of a list, which it had started to copy into what it heard, as in "set, the meeting".

## 0.10.0 — 2026-12-03

- **Meetings**: when a call starts in Zoom, Microsoft Teams, Google Meet, FaceTime, Slack, Webex and others, a question drops from the notch asking whether to record it. When the call ends, it is written down on this Mac with your Dictation model, as a Markdown transcript with times and speakers. No bot joins the call, and nothing leaves the Mac.
- Your microphone and the Mac's sound are recorded apart, so the transcript tells what you said from what the others said, and leaves out what the microphone heard from the speakers. A red light beside the notch shows while it records; click it to stop.
- Calls are listed in Settings › Meetings, where they can be opened, shown in Finder or deleted. The audio is deleted once a call is written down, unless you choose to keep it. Recording the others needs the System Audio Recording permission and macOS 14.2 or later.
- The Switcher and the question about a call are drawn by the same popup, so they look alike, joined to the notch.

## 0.9.1 — 2026-12-03

- Dictation has a style for everything you say: Writing for email and documents, Messages for work chats without the full stop, Chat with no capitals, and Cheerful with an exclamation mark. The words stay as you said them; only the capitals and punctuation change.
- Add the names and terms you use, and Dictation tells the model to expect them. For a word it still gets wrong, add a fix, such as "sis bar" to "Sysbar"; fixes match whole words, whatever their case.
- While you speak, the Mac's sound is turned down so music does not talk over you and the microphone does not hear the speakers. It comes back when you let go or press Escape; it can also be muted or left alone.
- Three more models to choose from: Whisper Base, Medium, and a smaller download of Large v3 Turbo.

## 0.9.0 — 2026-12-03

- Dictation: hold fn⇧ and speak, and when you let go the words are typed into the text field you are in. A red microphone shows beside the notch while it listens. Everything is heard and written on this Mac with Whisper speech models; nothing you say leaves it.
- Choose the model in Settings › Dictation: Whisper Small, Large v3 Turbo or Large v3, each rated for accuracy and speed in the language you speak, with the error rates of 29 languages to compare. Models are downloaded once and checked before they are kept.
- The shortcut can be recorded, held or pressed once to start and again to stop. Escape throws a recording away, and fn⇧ used to select text never starts one.
- Silence is not turned into words: a recording with no speech in it types nothing.

## 0.8.3 — 2026-12-03

- Arrange can leave a gap around windows: set it in Settings › Arrange, and maximize, halves, quarters and thirds keep that much room from the screen's edges and between windows side by side.
- Arrange lays out every window on the screen at once: tiled in a grid, in columns, in rows, or cascaded, with ⌃⌥A, ⌃⌥V, ⌃⌥H and ⌃⌥Y.
- Arrange saves where every window is with ⌃⌥S and puts them back with ⌃⌥L, one layout for each set of displays. It can also put them back by itself when the same displays are connected again.
- The Switcher can show a picture of each window instead of only its app's icon. Turn on Window previews in Settings › Switcher; it needs the Screen Recording permission, and the pictures never leave this Mac.
- Apps can be left out of the Switcher, Finder for example, in Settings › Switcher › Hidden apps. Adding an app to this list, or to the Stash's and the clipboard's, now offers the apps that are open.
- Escape closes the Switcher while ⌘ is still held; before, it only worked once ⌘ was let go, which also switched.

## 0.8.2 — 2026-12-03

- Arrange slides the window into place instead of jumping: moving and resizing together in a quarter of a second, and picking up from where it is going when a shortcut is pressed again. With Reduce Motion on, the window still lands at once. Thanks to Barış İnan.

## 0.8.1 — 2026-12-01

- The Switcher offers Finder only for its open windows: with none open, it no longer shows as an app to switch to, since it is always running to draw the desktop. Q no longer quits Finder.

## 0.8.0 — 2026-12-01

- **Switcher**, a window switcher under the notch. Hold ⌘ and press Tab to see every open window of every app, on every desktop, as a row of icons; press Tab again (or hold it) to move along, ⇧ to go back, and let go to switch. Windows on another desktop, minimized windows and hidden apps are marked, and apps without windows come last. While it is open, 1 to 9 switch straight to a window, Q, W, M and H quit, close, minimize and hide, and other letters search. Its shortcut can be changed in Settings; with ⌘Tab, macOS's own app switcher comes back when the Switcher is turned off or Sysbar quits.
- **Arrange** moves and sizes the front window from the keyboard: halves, quarters, thirds and two thirds, maximize, center, restore, and the previous or next display. Pressing a half again makes it two thirds, then one third. Every shortcut is held with ⌃⌥ unless you record other keys, each one can be changed, and each group can be turned off.
- Both need Accessibility access, which the welcome and their Settings pages ask for. The welcome has a new step for them.
- Settings starts with General and About, followed by Readouts, Menu Bar, Notch and Panel.
- While a Sysbar window is open, the app menu can hide Sysbar and other apps, and the Window menu can zoom, bring all windows to the front and list them.

## 0.7.0 — 2026-11-30

- **Timers**, a feature of its own: focus rounds with short and long breaks, and countdowns. Click a length to start; Custom offers more. A running focus shows a dial with pause, skip and stop, and running timers show as rings on the island and, in the menu bar, as an item of their own. Settings choose the break lengths, whether the next part starts by itself, pausing when you step away, a Focus mode during focus rounds, the sound, and keeping the Mac awake while a timer runs.
- The notch can show a preview when the pointer rests on it: the island grows a little to show what is running, and a click opens the panel.
- A first-run welcome introduces Sysbar and sets it up in three steps: where it lives, which pages it has, and the optional extras such as opening at login and the fan helper.
- In the island, the Timers and Stash pages list their modes and stashes down the left side. The stash list scrolls, with a scroll bar that shows how many there are.
- The fan and keep awake buttons sit in the open island's right ear, on every tab, and open their panel on This Mac.
- The settings button opens the settings of the page you are on.

## 0.6.4 — 2026-11-28

- While a remote device connects, its tab shows its cards and process rows as blanks that fill in when the first numbers arrive, so the panel keeps its shape.
- With the island open, the highlight behind the System tab's readouts has room on both sides instead of touching the notch and the island's edge.

## 0.6.3 — 2026-11-28

- Settings is easier to find your way around: General, Readouts, Menu Bar, Notch and Panel come first, then Features and Devices, with About at the end. Whether Sysbar lives in the menu bar or around the notch is chosen in General, next to the update checks, and the page of the place in use is marked **In use**.
- Each feature's page starts with one switch and a line on what it does. The Stash page groups its settings by what they are for, and This Mac shows its cards and refresh rate before its details.
- The notch shows the readouts chosen on the Readouts page; its own page only sets how many fit beside it. Readouts hidden for the notch alone show again.
- A remote device's cards can be put in any order by dragging, like this Mac's.
- Move the mouse when idle can be turned on or off on the Keep awake page as well.

## 0.6.2 — 2026-11-28

- Sysbar is lighter: in the menu bar it now uses under 1% of one core, and after the panel closes the memory it used is handed back to macOS.
- The panel that opens under the notch has the same rounded corners at the bottom as at the top.

## 0.6.1 — 2026-11-27

- Resting the pointer on the notch opens it again when it is set to open on hover, on the tab of the item under the pointer.
- From the menu bar, the panel opens in place at its full size, and grows or shrinks with the page you switch to or the panel you unfold.
- Keep awake has one menu: choose how long to start it, or Off to stop it. The separate switch and its "When switched on" setting are gone.
- Fans set by hand show a fan beside the notch, like Keep awake does, and fans that are not turning say Stopped instead of 0 rpm.
- Clipboard history keeps images of any size. Its rows are one line each, with the whole text in the tooltip, and lists end on a whole row.
- The notch's background is black, glass, or automatic; the transparent option is gone.
- The Notch settings page shows a true-to-scale miniature of the top of your screen, closed or open.
- General and About are at the top of the Settings sidebar.

## 0.6.0 — 2026-11-27

- Sysbar can live **around the notch** instead of in the menu bar (Settings › Menu Bar › Appearance › Location). The readings sit beside the notch and the features as icons; click one and a panel grows down from under the notch, on that page. Displays without a notch get a small capsule in the middle of the menu bar that works the same way.
- The notch is yours to arrange on the new **Notch** settings page: which items sit left or right of it and in what order, which show only once it is open, which displays show it, a black, glass or clear background, coloured or one-ink icons in three sizes, and whether it opens when the pointer rests on it or only on a click. In full screen it hides until the pointer reaches it, and it can hide like that all the time too.
- **Clipboard history**, a feature of its own: text, links, rich text, images and files you copy are kept on this Mac, searchable and filtered by kind, and put back with a click. A shortcut opens it beside the pointer. Copies that password managers mark as concealed are never kept, and you choose which apps to ignore, how long and how much to keep, and where.
- The file shelf is now the **Stash**: named stashes such as Work or School, each with its colour, that keep their files (followed even when moved or renamed) and copied text and links. Drag files onto the notch and pick the stash they go in; drag them out and they stay.
- Fans and Keep awake are buttons beside Settings in the System page again, and unfold right there. More of their details can be set: how long the switch keeps the Mac awake, when low battery ends it, how soon the mouse moves, and how early the heat warning comes.

## 0.5.13 — 2026-11-08

- File shelves hold files while you move them between apps: shake the pointer during a drag to open one, then drop files on it and take them out in any other app.

## 0.5.12 — 2026-11-06

- A remote Mac can show a **Power** card, built like this Mac's: the watts it draws with a graph, and for a laptop the charge, time left, adapter and what goes into the battery. The tooltip splits the draw into CPU, GPU and Neural Engine. It needs passwordless `sudo` for `powermetrics` on that Mac, and shows the chip's draw rather than the wall's. Turn it on in the device's page in Settings.

## 0.5.11 — 2026-10-30

- The add button beside Devices in Settings is grey in dark mode too, instead of black, and shows its round background.

## 0.5.10 — 2026-10-30

- The Settings sidebar is translucent, so the desktop shows through it as in System Settings.
- Each sidebar group has a chevron that is always visible: click it or the group's name to fold the group away. The add button beside Devices no longer moves when the pointer passes over it.
- The bottom of the sidebar shows Quit and the version on one line.

## 0.5.9 — 2026-10-30

- The Top apps table has a **Net** column: each app's network use, with download and upload split in the tooltip and read by VoiceOver. Click the heading to sort by it.
- With three or more table columns shown, memory and power stay short: `0.7G` rather than `700M`, and `0.7W` rather than `743mW`. With fewer columns the longer values come back.
- VoiceOver names every switch, menu and slider in Settings after its setting, and moves between pages and groups by their headings. Popover cards and each row of the apps table are read as one item, with rates in words, and the results of checking a device or copying a command are announced.
- Reduce Motion now also stops the values counting up in the popover and the pulse of a live device's dot. With Differentiate Without Color on, a device's status dot draws a different symbol for each state.
- Text fields in Settings take the usual ⌘C, ⌘V, ⌘A and ⌘Z, and ⌘W closes the window.
- [ACCESSIBILITY.md](https://github.com/Atanur/sysbar/blob/main/ACCESSIBILITY.md) describes what works and what is still missing, and security problems can be reported privately on GitHub.

## 0.5.8 — 2026-10-29

- Settings is laid out around your devices. The sidebar lists this Mac and every remote device, each with a page of its own, and the + beside Devices adds one by hand or from those found on your network. Menu Bar and Window are split into short pages, and Temperature and fans and Keep awake have their own under Tools.
- A device's page checks it as it opens and shows whether it answers, with a green or red dot in the sidebar. Its cards, refresh rate and keep-monitoring time are set right there, and you can give it an icon: server, cloud, NAS, PC or a Mac.
- This Mac's page shows what the Mac is, which cards its tab shows and how often it is sampled.
- Sysbar suggests devices to add: Macs with Remote Login on in this network, and your Macs and Linux machines in Tailscale, each with the commands to connect it filled in.

## 0.5.7 — 2026-10-28

- This Mac is listed first in Settings › Devices, and you can rename it: its tab in the popover shows the name you give it instead of This Mac. Leave the name empty to go back.

## 0.5.6 — 2026-10-28

- Remote Macs list their apps the way Activity Monitor does: helper processes count toward their app, and memory is each app's footprint, so Arc or Claude show their full size instead of one helper's.
- The processes table of a remote device is right whichever column it is sorted by: Sysbar now gets the busiest apps and the largest ones, from every process rather than the first twelve. Linux servers no longer list idle kernel threads.

## 0.5.5 — 2026-10-28

- Settings › Devices has a short guide, How to connect a device, folded under the list: the few commands to run once on a Mac or a Linux server and on this Mac, each with a copy button. It notices a key you already have and works on a local network or over a VPN such as Tailscale. Sysbar runs none of it and never sees your password.

## 0.5.4 — 2026-10-27

- What's new, in the app: Settings › About shows the changes in the version you run, and the update banner's **What's new** unfolds the notes of the new release before you install it.
- A changelog for every release, on the website and in [CHANGELOG.md](https://github.com/Atanur/sysbar/blob/main/CHANGELOG.md).
- The website and the README describe everything Sysbar does today, from temperature and fans to keep awake.

## 0.5.3 — 2026-10-27

- The Power card's corner shows a bolt whenever the Mac runs on its adapter: green while the battery charges, plain once it is full or macOS holds the charge. A Mac without a battery always shows the plain bolt.

## 0.5.2 — 2026-10-27

- CPU in the Top apps table is now a share of the whole Mac, like the CPU card above it, so the apps no longer seem to add up to more than the total. Shares under 10% keep one decimal.
- Remote devices divide their processes' CPU over the server's cores in the same way.

## 0.5.1 — 2026-10-26

- Lighter on the CPU: the kind of network connection is looked up once per connection instead of on every sample.
- The fan icon no longer spins. It is drawn still, and turns amber, orange and red as the fans work harder.
- App memory switches to gigabytes from 1000 MB, so "1023M" reads "1.0G".

## 0.5.0 — 2026-10-26

- A calmer look: cards are black, white and grey, and colour appears only where it means something, as load turns amber, orange and red, and charge turns green.
- Disk, Network and Power draw both directions either side of a zero line: read and write, download and upload, and what the Mac uses next to what goes into the battery.
- The Disk card shows the room left on the disk, the Network card whether you are on Wi-Fi or Ethernet, and the GPU card its temperature.
- Right-click the menu bar item for Settings, Check for updates, About and Quit.

## 0.4.0 — 2026-10-26

- Keep awake can move the mouse when the Mac is idle, so chat apps do not show you as away. About once a minute the cursor takes a short curved trip and comes back. Nothing is clicked or typed, and it needs the Accessibility permission, which Sysbar asks for only when you turn it on.

## 0.3.3 — 2026-10-26

- Keep awake works on Macs without a lid (Mac mini, Studio, iMac): it keeps them from sleeping while idle.
- A new MacBook icon for keep awake, struck through while the Mac is kept awake.
- The popover closes when you click outside it.

## 0.3.2 — 2026-10-24

- Keep awake has a menu with two new choices: until a time of day, and while the charger is connected.
- "While an app is open" no longer ends when the app briefly disappears, and keep awake records why it ended by itself.

## 0.3.1 — 2026-10-24

- Fixed: while the fans ran, the spinning fan icon made the whole popover slide around and use a lot of CPU.

## 0.3.0 — 2026-10-23

- Keep the Mac awake with its lid closed: for 1 hour, 4 hours, until you turn it off, or while an app you pick stays open. It never stays on by itself: it ends when Sysbar quits or crashes, and on low battery.
- Three menu bar styles: bars and values, bars only, or values only.
- Small animations throughout: bars glide to new levels, the logo waves until the first reading, and pickers and tabs slide. All of them follow Reduce Motion.
- The fan and keep-awake buttons can each be hidden in Settings.

## 0.2.0 — 2026-10-23

- A temperature panel that names what is warming the Mac, such as processor work, graphics work or cooling down, with CPU, GPU, memory and battery temperatures and the fans.
- A thermometer appears in the menu bar only when the heat is out of the ordinary.
- Manual fan control with one slider, through a small helper you approve once. The fans return to automatic when Sysbar quits, crashes or the Mac sleeps.
- The popover frees its memory completely when it closes.

## 0.1.2 — 2026-10-22

- Drag the menu bar readouts and the popover cards into any order.
- Lay the cards out automatically, in one column or in two.
- A fuller About page: version, links, problem and idea forms with your Mac filled in, and Copy diagnostic info.
- Reset all settings, with or without your remote devices.

## 0.1.1 — 2026-10-22

- The battery charge can join the menu bar while unplugged, once it drops to a level you choose.
- In-app updates: Sysbar checks GitHub once a day and installs a new release only if it is signed by the same developer.
- Decimals follow the app's language, such as "10,9G" in Turkish and German.

## 0.1.0 — 2026-10-22

- First release: CPU, GPU, memory, power, disk and network in the menu bar, a popover with live graphs and the busiest apps, remote Linux servers and Macs over SSH, and 13 languages.
