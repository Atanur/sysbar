/// <reference path="./sysbar.d.ts" />
// A starting point for a Sysbar extension. Load this folder in Settings › Extensions › Load Folder…,
// turn it on, and open the Command Bar. Save this file and Sysbar reloads it; Show Log shows what
// console.log writes, and any error with its line.

// --- Remembering things -------------------------------------------------------------------------
// sysbar.storage keeps values as JSON on this Mac, up to 1 MB.
function visits() {
  return sysbar.storage.get("visits") || 0;
}

// --- Beside the notch (optional) ----------------------------------------------------------------
// An SF Symbol and up to 16 characters. Leave it out and the extension has no item on the island.
function showOnIsland() {
  sysbar.island.set({ symbol: "puzzlepiece.extension", text: String(visits()) });
}

// --- Talking to the internet (optional) ---------------------------------------------------------
// Add "network" to the manifest's permissions, with a reason, and list the hosts:
//   "permissions": { "network": "Fetches the weather" },
//   "network": ["api.open-meteo.com"]
// async function weather() {
//   const response = await sysbar.fetch("https://api.open-meteo.com/v1/forecast?latitude=41&longitude=29&current=temperature_2m");
//   if (!response.ok) throw new Error(`The service answered ${response.status}`);
//   const data = await response.json();
//   return { rows: [{ title: `${data.current.temperature_2m} °C`, symbol: "thermometer", copy: String(data.current.temperature_2m) }] };
// }

sysbar.register({
  // Commands in the Command Bar. `run` may return nothing (the bar closes), { rows: [...] } to show a
  // list, { open: "https://…" } or { copy: "text" }. It may be async.
  commands: [
    {
      id: "hello",
      title: "Hello from My Extension",
      symbol: "hand.wave",
      keywords: ["hello"],
      run() {
        sysbar.storage.set("visits", visits() + 1);
        showOnIsland();
        return {
          rows: [
            { title: "Open the extension guide", symbol: "book", open: "https://sysbar.atanur.dev/extensions/" },
            { title: "Copy a greeting", symbol: "doc.on.doc", copy: "Hello from Sysbar!" },
            { title: `You have been here ${visits()} times`, symbol: "number" },
          ],
        };
      },
    },
  ],

  // Its tab in the panel (optional): sections of rows, asked again each time the tab opens.
  panel() {
    return {
      sections: [
        {
          title: "Overview",
          rows: [
            { title: "Visits", symbol: "number", value: visits() },
            { title: "Reset", symbol: "arrow.counterclockwise", run() { sysbar.storage.remove("visits"); showOnIsland(); } },
          ],
        },
      ],
    };
  },
});

showOnIsland();
