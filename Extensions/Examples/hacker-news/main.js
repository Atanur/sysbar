const API = "https://hacker-news.firebaseio.com/v0";

async function json(path) {
  const response = await sysbar.fetch(`${API}/${path}.json`);
  if (!response.ok) throw new Error(`Hacker News answered ${response.status}`);
  return response.json();
}

async function topStories(limit = 25) {
  const ids = await json("topstories");
  const stories = await Promise.all(ids.slice(0, limit).map((id) => json(`item/${id}`)));
  return {
    rows: stories.filter(Boolean).map((story) => ({
      title: story.title,
      subtitle: `${story.score} points · ${story.descendants || 0} comments`,
      symbol: "link",
      open: story.url || `https://news.ycombinator.com/item?id=${story.id}`,
    })),
  };
}

sysbar.register({
  commands: [
    { id: "top", title: "Hacker News", subtitle: "Top stories", symbol: "newspaper", keywords: ["hn", "news"], run: () => topStories() },
  ],
  // The first five on the island's Extensions tab.
  async panel() {
    const { rows } = await topStories(5);
    return { sections: [{ title: "Top stories", rows }] };
  },
});
