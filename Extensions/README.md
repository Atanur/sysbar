# Writing a Sysbar extension

An extension is a folder with two files: `manifest.json`, which says who it is and what it asks for,
and `main.js`, the JavaScript that adds commands to Sysbar's Command Bar, a few characters beside the
notch, and a card on the island's Extensions tab. You need no Apple account,
no Xcode and no build step.

## Start from the template

Copy [Template](Template) somewhere, change the id and name in its `manifest.json`, and load it as
below. It has a command, an item beside the notch, a tab, storage, a commented network example, and
`sysbar.d.ts` with a `jsconfig.json`, so your editor completes and checks the API.

## Try one in a minute

1. Turn on the Command Bar in **Settings › Command Bar**.
2. Open **Settings › Extensions** and click **Load Folder…**.
3. Choose `Extensions/Examples/hello` from this repository.
4. Turn **Hello** on. Sysbar lists what it asks for and asks before turning it on.
5. Open the Command Bar (⌥Space) and type `count` or `hello`.

While a folder is loaded this way, Sysbar reloads it whenever you save a file in it. **Show Log** in the
row's menu shows what it wrote with `console.log`, and its errors with their line numbers.

## manifest.json

```json
{
  "id": "dev.you.weather",
  "name": "Weather",
  "version": "1.0.0",
  "apiVersion": 1,
  "description": "Today's weather where you are.",
  "author": "You",
  "symbol": "cloud.sun",
  "permissions": {
    "network": "Fetches the forecast",
    "notifications": "Tells you when rain is coming"
  },
  "network": ["api.open-meteo.com"]
}
```

| Field | |
|---|---|
| `id` | Lowercase letters, digits, dots and dashes, starting with a letter. It must stay the same between versions. |
| `name` | Up to 40 characters. |
| `version` | Any text, such as `1.2.0`. |
| `apiVersion` | `1`. An extension written for a newer API isn't loaded. |
| `description` | Up to 200 characters, shown in Settings. |
| `symbol` | An [SF Symbol](https://developer.apple.com/sf-symbols/) name for its icon. |
| `main` | The script, if it isn't `main.js`. It must sit beside the manifest. |
| `permissions` | What it asks for, each with the reason shown before it is turned on. |
| `network` | The hosts `sysbar.fetch` may reach: `api.example.com`, or `*.example.com` for its subdomains. |

### Permissions

| Permission | Lets it |
|---|---|
| `network` | Make requests with `sysbar.fetch` to the hosts in `network`, and nowhere else, redirects included. |
| `notifications` | Show a notification with `sysbar.notify`. |
| `clipboardWrite` | Put text on the clipboard with `sysbar.clipboard.writeText`. |
| `clipboardRead` | Read the clipboard with `sysbar.clipboard.readText`. Settings shows this one in colour, as it sees what you copy. |

An extension that asks for something new in a later version stays off until you allow it again.

## main.js

```js
sysbar.register({
  commands: [
    {
      id: "today",
      title: "Weather Today",
      symbol: "cloud.sun",
      keywords: ["forecast"],
      async run() {
        const response = await sysbar.fetch("https://api.open-meteo.com/v1/forecast?latitude=41&longitude=29&current=temperature_2m");
        const data = await response.json();
        return { rows: [{ title: `${data.current.temperature_2m} °C`, subtitle: "Istanbul", copy: String(data.current.temperature_2m) }] };
      },
    },
  ],
});
```

### Beside the notch

```js
sysbar.island.set({ symbol: "cloud.sun", text: "18°" });   // up to 16 characters
sysbar.island.clear();
```

Everything the extensions show sits together in one item of the island, which you can place and hide
in **Settings › Notch** like the others. Updates faster than once a second are merged.

### A card on the Extensions tab

```js
sysbar.register({
  commands: [/* … */],
  async panel() {
    return {
      sections: [
        { title: "Today", rows: [
          { title: "Rain", symbol: "cloud.rain", value: "40%", progress: 0.4 },
          { title: "Open the forecast", symbol: "safari", open: "https://example.com" },
        ] },
      ],
    };
  },
});
```

`panel` is asked again each time the tab opens, every 30 seconds while it stays open, and after a row
with `run` is chosen. Rows on the card can also show a `value` at their end and a `progress` bar.

### What commands return

A command's `run` can return nothing (the bar closes), `{ rows: [...] }` to show a list, `{ open: url }`
or `{ copy: text }`. A row can `open` an address, `copy` text, or `run` a function that returns more
rows. `run` may be `async`.

### What the script can use

- `sysbar.register`, `sysbar.fetch`, `sysbar.storage`, `sysbar.notify`, `sysbar.open`, `sysbar.clipboard`
- `sysbar.island`
- `console.log`, `console.warn`, `console.error`, `setTimeout`, `clearTimeout`, `setInterval` (at most once a second), `clearInterval`
- Modern JavaScript: `async`/`await`, classes, `Promise`, `JSON`, `Math`, `Date`, `Intl`

There is no `window`, `document`, `require`, `import`, file access or way to run programs. Browser
APIs such as `fetch`, `URL` and `TextEncoder` aren't there; use `sysbar.fetch`. Put everything in
the one script, or bundle it into one with a tool such as esbuild.

[sysbar.d.ts](sysbar.d.ts) has the types; reference it from `main.js` for completion in your editor.

## Installing

Copy the folder into `~/Library/Application Support/Sysbar/Extensions/` (**Open Extensions Folder** in
Settings opens it). Extensions there are installed for good; loaded folders are for development.

## Limits

- `main.js` up to 2 MB; storage up to 1 MB; responses up to 5 MB; requests time out after 20 seconds.
- Up to 50 commands, 500 rows per list and 100 timers at once.

## What's coming

A place to publish extensions so others can install them from Sysbar, and more of Sysbar's own
abilities (windows, speech to text) behind their own permissions.
