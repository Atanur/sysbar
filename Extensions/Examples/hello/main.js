// A first extension. Save this file while it is loaded and Sysbar reloads it.

function total() {
  return sysbar.storage.get("count") || 0;
}

// Beside the notch: a hand and the count.
function showOnIsland() {
  sysbar.island.set({ symbol: "hand.wave", text: String(total()) });
}

function count() {
  const next = total() + 1;
  sysbar.storage.set("count", next);
  showOnIsland();
  if (next % 10 === 0) sysbar.notify("Counted", `You have counted to ${next}.`);
  console.log("count is now", next);
}

function reset() {
  sysbar.storage.remove("count");
  showOnIsland();
}

function greetings() {
  const names = ["World", "Sysbar", "Mac"];
  return {
    rows: names.map((name) => ({
      title: `Hello, ${name}!`,
      subtitle: "Return copies it",
      symbol: "text.bubble",
      copy: `Hello, ${name}!`,
    })),
  };
}

sysbar.register({
  commands: [
    { id: "count", title: "Count Up", subtitle: "Hello", symbol: "plus.circle", keywords: ["counter"], run: count },
    { id: "greet", title: "Say Hello", subtitle: "Hello", symbol: "hand.wave", run: greetings },
  ],
  // Its part of the island's Extensions tab, asked again each time the tab opens.
  panel() {
    const n = total();
    return {
      sections: [
        {
          title: "Counter",
          rows: [
            { title: "Count", subtitle: "Every tenth one sends a notification", symbol: "number", value: String(n), progress: (n % 10) / 10 },
            { title: "Count up", symbol: "plus.circle", run: count },
            { title: "Reset", symbol: "arrow.counterclockwise", run: reset },
          ],
        },
      ],
    };
  },
});

showOnIsland();
