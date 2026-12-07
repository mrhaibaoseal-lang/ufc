"""Build news.json: UFC/MMA headlines from six RSS/Atom feeds, de-duplicated.

Usage: python pipeline/build_news.py OUT_DIR
Titles and summaries stay in English here. GitHub Models (the free translation
option) was retired in July 2026, so the app translates on the phone with
Apple's built-in Translation framework (iOS 18+, free, offline once the
language pack is downloaded).
"""
import difflib
import hashlib
import html
import json
import os
import re
import sys
import urllib.request
import xml.etree.ElementTree as ET
from datetime import datetime, timedelta, timezone
from email.utils import parsedate_to_datetime

UA = "Mozilla/5.0 (compatible; OctagonAlertBot/0.2; +https://github.com/mrhaibaoseal-lang/ufc)"
FEEDS = [
    ("mmafighting", "MMA Fighting", "https://www.mmafighting.com/rss/index.xml"),
    ("sherdog", "Sherdog", "https://www.sherdog.com/rss/news.xml"),
    ("mmamania", "MMA Mania", "https://www.mmamania.com/rss/index.xml"),
    ("bloodyelbow", "Bloody Elbow", "https://bloodyelbow.com/feed/"),
    ("mmanews", "MMA News", "https://www.mmanews.com/feed"),
    ("cagesidepress", "Cageside Press", "https://cagesidepress.com/feed/"),
]
KEEP_DAYS = 7
MAX_ITEMS = 160
NON_MMA = {"boxing", "wwe", "wrestling", "pro wrestling", "aew"}

NS = {
    "atom": "http://www.w3.org/2005/Atom",
    "media": "http://search.yahoo.com/mrss/",
    "content": "http://purl.org/rss/1.0/modules/content/",
    "dc": "http://purl.org/dc/elements/1.1/",
}


def fetch(url, data=None, headers=None):
    h = {"User-Agent": UA}
    h.update(headers or {})
    req = urllib.request.Request(url, data=data, headers=h, method="POST" if data else "GET")
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read()


def clean(text, limit=None):
    if not text:
        return ""
    text = re.sub(r"<[^>]+>", " ", text)
    text = html.unescape(html.unescape(text))
    text = re.sub(r"\s+", " ", text).strip()
    text = re.sub(r"\s*(\[…\]|\[\.\.\.\]|…|\.\.\.)\s*$", "…", text)
    if limit and len(text) > limit:
        text = text[:limit].rsplit(" ", 1)[0] + "…"
    return text


def parse_date(s):
    if not s:
        return None
    s = s.strip()
    try:
        d = parsedate_to_datetime(s)
    except (TypeError, ValueError):
        try:
            d = datetime.fromisoformat(s.replace("Z", "+00:00"))
        except ValueError:
            return None
    if d.tzinfo is None:
        d = d.replace(tzinfo=timezone.utc)
    return d.astimezone(timezone.utc)


def first_img(htmltext):
    m = re.search(r"<img[^>]+src=[\"']([^\"']+)", htmltext or "")
    return html.unescape(m.group(1)) if m else None


def parse_feed(key, name, raw):
    root = ET.fromstring(raw)
    out = []
    if root.tag.endswith("feed"):  # Atom
        for e in root.findall("atom:entry", NS):
            link = None
            for l in e.findall("atom:link", NS):
                if l.get("rel", "alternate") == "alternate":
                    link = l.get("href")
            content = e.findtext("atom:content", default="", namespaces=NS)
            out.append({
                "title": e.findtext("atom:title", default="", namespaces=NS),
                "link": link,
                "date": e.findtext("atom:published", namespaces=NS) or e.findtext("atom:updated", namespaces=NS),
                "summary": e.findtext("atom:summary", default="", namespaces=NS) or content,
                "image": first_img(content),
                "author": e.findtext("atom:author/atom:name", namespaces=NS),
                "cats": [c.get("term", "") for c in e.findall("atom:category", NS)],
            })
    else:  # RSS 2.0
        for it in root.iter("item"):
            content = it.findtext("content:encoded", default="", namespaces=NS)
            img = None
            for tag in ("media:content", "media:thumbnail"):
                el = it.find(tag, NS)
                if el is not None and el.get("url"):
                    img = el.get("url")
                    break
            enc = it.find("enclosure")
            if not img and enc is not None and (enc.get("type") or "").startswith("image"):
                img = enc.get("url")
            desc = it.findtext("description", default="")
            out.append({
                "title": it.findtext("title", default=""),
                "link": it.findtext("link"),
                "date": it.findtext("pubDate"),
                "summary": desc or content,
                "image": img or first_img(content) or first_img(desc),
                "author": it.findtext("dc:creator", namespaces=NS) or it.findtext("author"),
                "cats": [c.text or "" for c in it.findall("category")],
            })
    items = []
    for x in out:
        title = clean(x["title"])
        link = (x["link"] or "").strip()
        when = parse_date(x["date"])
        if not title or not link.startswith("http") or not when:
            continue
        cats = [clean(c) for c in x["cats"] if c]
        low = {c.lower() for c in cats}
        if low & NON_MMA and not any(("mma" in c or "ufc" in c) for c in low):
            continue
        author = clean(x["author"] or "")
        author = re.sub(r"^\S+@\S+\s*\((.*)\)$", r"\1", author)
        items.append({
            "id": hashlib.sha1(link.encode()).hexdigest()[:16],
            "source": key,
            "sourceName": name,
            "title": title,
            "summary": clean(x["summary"], 320),
            "url": link,
            "imageUrl": x["image"] if x["image"] and x["image"].startswith("http") else None,
            "author": author or None,
            "publishedAt": when.strftime("%Y-%m-%dT%H:%M:%SZ"),
            "tags": cats[:6],
        })
    return items


def norm_title(t):
    return re.sub(r"[^a-z0-9 ]", "", t.lower())


def dedupe(items):
    items.sort(key=lambda x: x["publishedAt"], reverse=True)
    kept, seen_urls = [], set()
    for it in items:
        u = re.sub(r"[?#].*$", "", it["url"]).rstrip("/")
        if u in seen_urls:
            continue
        nt = norm_title(it["title"])
        dup = next((k for k in kept if difflib.SequenceMatcher(None, nt, norm_title(k["title"])).ratio() > 0.86), None)
        if dup:
            if it["sourceName"] != dup["sourceName"] and it["sourceName"] not in dup.get("alsoIn", []):
                dup.setdefault("alsoIn", []).append(it["sourceName"])
            continue
        seen_urls.add(u)
        kept.append(it)
    return kept


def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else "out"
    os.makedirs(out_dir, exist_ok=True)
    path = os.path.join(out_dir, "news.json")
    try:
        with open(path, encoding="utf-8") as f:
            prev = {x["id"]: x for x in json.load(f).get("items", [])}
    except (OSError, ValueError):
        prev = {}

    items, report, ok_feeds = [], [], 0
    for key, name, url in FEEDS:
        try:
            got = parse_feed(key, name, fetch(url))
            items += got
            ok_feeds += 1
            report.append(f"| {name} | {len(got)} |")
        except Exception as e:  # 一個來源壞掉不影響其他
            report.append(f"| {name} | 失敗：{type(e).__name__} {str(e)[:80]} |")
            print(f"::warning::{name} 抓取失敗：{e}")

    cutoff = (datetime.now(timezone.utc) - timedelta(days=KEEP_DAYS)).strftime("%Y-%m-%dT%H:%M:%SZ")
    # 來源暫時抓不到時，沿用上次的文章（在保留期限內）
    fresh_sources = {i["source"] for i in items}
    items += [p for p in prev.values() if p["source"] not in fresh_sources and p["publishedAt"] >= cutoff]
    items = [i for i in items if i["publishedAt"] >= cutoff]
    items = dedupe(items)[:MAX_ITEMS]

    if ok_feeds == 0:
        # 全部來源都失敗：不重寫檔案（generatedAt 不更新，App 不會以為有新資料）
        print("::error::新聞來源全部抓取失敗，保留上一版 news.json")
        return 1
    if not items and prev:
        print("::warning::這次整理後沒有任何文章，保留上一版 news.json")
        return 1

    doc = {
        "schemaVersion": 1,
        "generatedAt": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "sources": [n for _, n, _ in FEEDS],
        "items": items,
    }
    with open(path, "w", encoding="utf-8") as f:
        json.dump(doc, f, ensure_ascii=False, separators=(",", ":"))

    print("### news.json")
    print(f"{len(items)} 篇（{KEEP_DAYS} 天內，已去重）")
    print("\n| 來源 | 篇數 |\n| --- | --- |")
    print("\n".join(report))
    for i in items[:5]:
        print(f"- {i['publishedAt']} [{i['sourceName']}] {i['title']}")


if __name__ == "__main__":
    main()
