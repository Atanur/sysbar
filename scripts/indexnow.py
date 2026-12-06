#!/usr/bin/env -S python3 -I
"""Tells Bing, Yandex and the other IndexNow search engines which pages of the site changed, after a deploy.

  scripts/indexnow.py            sends every address in docs/sitemap.xml whose lastmod is today
  scripts/indexnow.py --all      sends every address in docs/sitemap.xml

The key is the name of the one docs/<32 hex>.txt file, which holds the key itself and proves the site is ours.
Run it after `npx wrangler deploy`, so the key file and the pages are already live.
"""
import datetime
import json
import pathlib
import re
import sys
import urllib.request

DOCS = pathlib.Path(__file__).resolve().parent.parent / "docs"
HOST = "sysbar.atanur.dev"


def main():
    keys = [p for p in DOCS.glob("*.txt") if re.fullmatch(r"[0-9a-f]{32}", p.stem)]
    if len(keys) != 1:
        raise SystemExit("docs/ needs exactly one <32 hex>.txt IndexNow key file")
    key = keys[0].stem
    sitemap = (DOCS / "sitemap.xml").read_text(encoding="utf-8")
    entries = re.findall(r"<loc>(.*?)</loc>\s*<lastmod>(.*?)</lastmod>", sitemap)
    today = datetime.date.today().isoformat()
    urls = [loc for loc, day in entries if "--all" in sys.argv or day == today]
    if not urls:
        print("indexnow: nothing changed today")
        return
    body = json.dumps({"host": HOST, "key": key, "keyLocation": f"https://{HOST}/{key}.txt", "urlList": urls}).encode()
    request = urllib.request.Request("https://api.indexnow.org/indexnow", data=body,
                                     headers={"Content-Type": "application/json; charset=utf-8"})
    with urllib.request.urlopen(request, timeout=30) as response:
        print(f"indexnow: sent {len(urls)} addresses, status {response.status}")


if __name__ == "__main__":
    main()
