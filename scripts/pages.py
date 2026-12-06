#!/usr/bin/env -S python3 -I
"""Builds the website's guide pages, its changelog page and its sitemap from site/.

  scripts/pages.py            writes docs/<path>/index.html for every page in site/pages, docs/changelog/index.html
                              from CHANGELOG.md, docs/sitemap.xml (with each page's last commit
                              day) and docs/llms-full.txt (llms.txt plus every English guide as text), docs/404.html, and in docs/index.html the guide links of its
                              footer, its hreflang links and its language list (each between start and end comments)

A page in site/pages is an HTML fragment (what goes inside <main>, after the breadcrumb) with a header comment:

  <!--
  title: Keep your Mac awake, even with the lid closed
  description: One or two sentences for search results, under about 160 characters.
  path: /keep-awake/
  crumb: Keep awake
  card: A line for the "more guides" cards on the other pages.
  lang: en                 (optional; en by default)
  order: 10                (optional; the order of the guide lists)
  translation-of: /        (optional; the English page this one translates, for hreflang and the language list)
  -->

Each language has its interface strings, native name, hreflang code and text direction in site/i18n/<lang>.json.

The template (site/template.html) adds the nav, the download box, the other guides and the footer. Questions written
as <details class="q"><summary>…</summary><div><p>…</p></div></details> also go into the page's structured data.
"""
import hashlib
import html
import importlib.util
import json
import pathlib
import re
import subprocess
import datetime

ROOT = pathlib.Path(__file__).resolve().parent.parent
SITE = ROOT / "site"
DOCS = ROOT / "docs"
BASE = "https://sysbar.atanur.dev"
APP_ID = f"{BASE}/#app"
MARKERS = ("guides", "hreflang", "languages")
HEADER = re.compile(r"\A\s*<!--(.*?)-->\s*", re.S)
QUESTION = re.compile(r'<details class="q"><summary>(.*?)</summary>\s*<div>(.*?)</div>\s*</details>', re.S)
TAG = re.compile(r"<[^>]+>")

I18N = SITE / "i18n"


def load_strings():
    return {path.stem: json.loads(path.read_text(encoding="utf-8")) for path in sorted(I18N.glob("*.json"))}


def load_changelog():
    """scripts/changelog.py as a module, for its release parser (-I keeps the script's folder off the path)."""
    spec = importlib.util.spec_from_file_location("changelog", ROOT / "scripts" / "changelog.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def read_page(path):
    text = path.read_text(encoding="utf-8")
    header = HEADER.match(text)
    if not header:
        raise SystemExit(f"{path.relative_to(ROOT)}: missing the header comment")
    meta = {}
    for line in header.group(1).strip().splitlines():
        key, _, value = line.partition(":")
        meta[key.strip()] = value.strip()
    for key in ("title", "description", "path", "crumb", "card"):
        if not meta.get(key):
            raise SystemExit(f"{path.relative_to(ROOT)}: the header needs '{key}'")
    meta.setdefault("lang", "en")
    meta["order"] = int(meta.get("order", 100))
    meta["content"] = text[header.end():].rstrip() + "\n"
    meta["source"] = path
    return meta


def plain(fragment):
    return html.unescape(TAG.sub("", fragment)).strip()


def structured_data(page, strings):
    url = BASE + page["path"]
    crumbs = [{"@type": "ListItem", "position": 1, "name": "Sysbar", "item": BASE + strings["home"]}]
    if page["path"] != strings["home"]:
        crumbs.append({"@type": "ListItem", "position": 2, "name": page["crumb"], "item": url})
    graph = [
        {"@type": "WebPage", "@id": url, "url": url, "name": page["title"], "description": page["description"],
         "inLanguage": page["lang"], "isPartOf": {"@id": f"{BASE}/#website"}, "about": {"@id": APP_ID}},
        {"@type": "BreadcrumbList", "itemListElement": crumbs},
    ]
    questions = QUESTION.findall(page["content"])
    if questions:
        graph.append({"@type": "FAQPage", "mainEntity": [
            {"@type": "Question", "name": plain(q), "acceptedAnswer": {"@type": "Answer", "text": plain(a)}} for q, a in questions
        ]})
    return json.dumps({"@context": "https://schema.org", "@graph": graph}, ensure_ascii=False, indent=1)


def translations(original, pages):
    """{lang: path} of an English page and the pages that translate it, English first."""
    found = {"en": original}
    for page in pages:
        if page.get("translation-of") == original:
            found[page["lang"]] = page["path"]
    return found


def hreflang_links(found, strings):
    """hreflang links between the versions of a page, with English as the default."""
    if len(found) < 2:
        return ""
    links = [f'<link rel="alternate" hreflang="{strings[lang]["hreflang"]}" href="{BASE}{path}">' for lang, path in found.items()]
    links.append(f'<link rel="alternate" hreflang="x-default" href="{BASE}{found["en"]}">')
    return "\n".join(links) + "\n"


def language_list(found, strings, current):
    """The versions of the home page by their own names, for the footer; the current one is marked, not linked."""
    items = []
    for lang, path in found.items():
        info = strings[lang]
        if lang == current:
            items.append(f'<span aria-current="page" lang="{info["hreflang"]}">{info["name"]}</span>')
        else:
            items.append(f'<a href="{path}" hreflang="{info["hreflang"]}" lang="{info["hreflang"]}" dir="{info["dir"]}">{info["name"]}</a>')
    return '<span aria-hidden="true"> · </span>'.join(items)


def guide_list(pages, lang, current=None):
    return [p for p in sorted(pages, key=lambda p: (p["order"], p["path"])) if p["lang"] == lang and p["path"] != current and p.get("guide", "yes") != "no"]


def render(template, page, pages, all_strings, css_version, related=True):
    strings = all_strings[page["lang"]]
    homes = translations("/", pages)
    versions = translations(page.get("translation-of") or page["path"], pages) if page["lang"] != "en" or page["path"] in homes.values() else {"en": page["path"]}
    # The footer lists the English guides on every page; a language's own guides show in its related cards.
    guides = guide_list(pages, "en")
    others = guide_list(pages, page["lang"], current=page["path"])
    related_html = ""
    if related and others:
        cards = "\n".join(f'      <li><a href="{p["path"]}"><b>{p["crumb"]}</b><span>{p["card"]}</span></a></li>' for p in others)
        related_html = f'  <section class="related" aria-labelledby="related-title">\n    <h2 id="related-title">{strings["t_more"]}</h2>\n    <ul>\n{cards}\n    </ul>\n  </section>'
    values = dict(strings)
    values.update({
        "lang": page["lang"], "title": html.escape(page["title"]), "description": html.escape(page["description"]),
        "url": BASE + page["path"], "alternates": hreflang_links(versions, all_strings), "css_version": css_version,
        "languages": language_list(homes, all_strings, page["lang"]),
        "jsonld": structured_data(page, strings), "crumb": page["crumb"], "content": page["content"], "related": related_html,
        "guide_links": "\n".join(f'          <li><a href="{p["path"]}">{p["crumb"]}</a></li>' for p in guides),
    })
    return re.sub(r"\{\{(\w+)\}\}", lambda m: values[m.group(1)], template)


def changelog_page():
    changelog = load_changelog()
    articles = []
    for version, date, items in changelog.releases():
        when = ""
        if date:
            when = f' <time datetime="{date}">{changelog.datetime.date.fromisoformat(date).strftime("%b %-d, %Y")}</time>'
        rows = "".join(f"<li>{changelog.inline(item)}</li>" for item in items)
        articles.append(f'    <article id="v{version}"><h2>{version}{when}</h2><ul>{rows}</ul></article>')
    content = (
        '  <header class="hero">\n    <p class="eyebrow">Changelog</p>\n    <h1>What\'s new in Sysbar</h1>\n'
        '    <p class="lead">Every release of Sysbar, newest first, in plain words. The app offers each one as it comes out, '
        'and installs it only when it is signed by the same developer.</p>\n  </header>\n'
        '  <div class="rel">\n' + "\n".join(articles) + "\n  </div>\n"
    )
    return {"title": "Sysbar changelog: what's new in each release", "lang": "en", "order": 1000, "guide": "no",
            "description": "Every release of Sysbar, the native system monitor for the Mac notch and menu bar, newest first, in plain words.",
            "path": "/changelog/", "crumb": "Changelog", "card": "Every release, newest first.", "content": content}


def as_text(fragment):
    """A guide's words as Markdown-like plain text, for answer engines: headings, paragraphs and list items."""
    text = re.sub(r"<(script|style|svg)\b.*?</\1>", "", fragment, flags=re.S)
    text = re.sub(r'<[^>]*aria-hidden="true"[^>]*>.*?</(div|span|figure)>', "", text, flags=re.S)
    for level in (1, 2, 3):
        text = re.sub(rf"<h{level}[^>]*>(.*?)</h{level}>", lambda m, l=level: "\n\n" + "#" * (l + 1) + " " + m.group(1) + "\n\n", text, flags=re.S)
    text = re.sub(r"<summary[^>]*>(.*?)</summary>", r"\n\n**\1**\n", text, flags=re.S)
    text = re.sub(r"<li[^>]*>", "\n- ", text)
    text = re.sub(r"</(p|li|ul|ol|div|section|header|details|figcaption|tr)>|<br\s*/?>", "\n", text)
    text = html.unescape(TAG.sub("", text))
    lines = [re.sub(r"[ \t]+", " ", line).strip() for line in text.splitlines()]
    text = re.sub(r"\n{3,}", "\n\n", "\n".join(lines))
    return re.sub(r"\n\n(?=- )", "\n", text).strip()


def llms_full(pages):
    """llms.txt followed by the full text of every English guide, so a model can read the whole site in one file."""
    parts = [(DOCS / "llms.txt").read_text(encoding="utf-8").strip()]
    for page in sorted((p for p in pages if p["lang"] == "en"), key=lambda p: (p["order"], p["path"])):
        parts.append(f"# {page['title']}\n\nSource: {BASE}{page['path']}\n\n{as_text(page['content'])}")
    return "\n\n---\n\n".join(parts) + "\n"


def not_found_page():
    """docs/404.html, which Cloudflare serves for any address that isn't on the site."""
    content = (
        '  <header class="hero">\n    <p class="eyebrow">Not found</p>\n    <h1>This page isn\'t here.</h1>\n'
        '    <p class="lead">The address may have changed or never existed. Start from the <a href="/">home page</a>, '
        'or pick one of the guides below.</p>\n  </header>\n'
    )
    return {"title": "Page not found — Sysbar", "lang": "en", "order": 1001, "guide": "no",
            "description": "This page isn't on the Sysbar website. Start from the home page or one of the guides.",
            "path": "/404/", "crumb": "Not found", "card": "", "content": content}


def fill_landing(parts):
    """Writes each part of the hand-made landing page between its <!-- name:start --> and <!-- name:end --> comments."""
    home = DOCS / "index.html"
    page = home.read_text(encoding="utf-8")
    for name in MARKERS:
        start, end = f"<!-- {name}:start -->", f"<!-- {name}:end -->"
        if page.count(start) != 1 or page.count(end) != 1:
            raise SystemExit(f"docs/index.html needs exactly one {start} and one {end}")
        head, rest = page.split(start)
        _, tail = rest.split(end)
        page = head + start + "\n" + parts[name] + end + tail
    home.write_text(page, encoding="utf-8")


def last_changed(path):
    """The day a source file was last committed, or today while it has changes that aren't committed yet."""
    if subprocess.run(["git", "diff", "--quiet", "HEAD", "--", str(path)], cwd=ROOT).returncode == 0:
        day = subprocess.run(["git", "log", "-1", "--format=%cs", "--", str(path)], cwd=ROOT,
                             capture_output=True, text=True).stdout.strip()
        if day:
            return day
    return datetime.date.today().isoformat()


def sitemap(paths, sources):
    rows = "\n".join(f"  <url>\n    <loc>{BASE}{path}</loc>\n    <lastmod>{last_changed(sources[path])}</lastmod>\n  </url>"
                     for path in paths)
    return f'<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n{rows}\n</urlset>\n'


def main():
    template = (SITE / "template.html").read_text(encoding="utf-8")
    strings = load_strings()
    css_version = hashlib.sha256((DOCS / "assets" / "page.css").read_bytes()).hexdigest()[:10]
    pages = [read_page(path) for path in sorted((SITE / "pages").rglob("*.html"))]
    for page in pages:
        if page["lang"] not in strings:
            raise SystemExit(f"{page['path']}: no site/i18n/{page['lang']}.json")
    seen = set()
    for page in pages:
        if page["path"] in seen or not (page["path"].startswith("/") and page["path"].endswith("/")) or page["path"] == "/":
            raise SystemExit(f"page path {page['path']!r} is repeated, the home page, or not /like-this/")
        seen.add(page["path"])
    built = pages + [changelog_page()]
    for page in built:
        target = DOCS / page["path"].strip("/") / "index.html"
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(render(template, page, pages, strings, css_version, related=page.get("guide", "yes") != "no"), encoding="utf-8")
    missing = not_found_page()
    (DOCS / "404.html").write_text(render(template, missing, pages, strings, css_version).replace(
        '<meta name="robots" content="index, follow, max-image-preview:large, max-snippet:-1">', '<meta name="robots" content="noindex">').replace(f'<link rel="canonical" href="{BASE}/404/">\n', ""), encoding="utf-8")
    ordered = ["/"] + [p["path"] for p in sorted(built, key=lambda p: (p["lang"] != "en", p["order"], p["path"]))]
    sources = {"/": DOCS / "index.html", "/changelog/": ROOT / "CHANGELOG.md"}
    sources.update({p["path"]: p["source"] for p in pages})
    (DOCS / "sitemap.xml").write_text(sitemap(ordered, sources), encoding="utf-8")
    (DOCS / "llms-full.txt").write_text(llms_full(pages), encoding="utf-8")
    homes = translations("/", pages)
    fill_landing({
        "guides": "".join(f'          <li><a href="{p["path"]}">{p["crumb"]}</a></li>\n' for p in guide_list(pages, "en")),
        "hreflang": hreflang_links(homes, strings),
        "languages": language_list(homes, strings, "en") + "\n",
    })
    print(f"docs: {len(built)} pages, sitemap with {len(ordered)} addresses")


if __name__ == "__main__":
    main()
