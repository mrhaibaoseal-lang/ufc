"""Probe RSS feeds, rankings sources and GitHub Models for the news / rankings tabs."""
import json, os, re, urllib.error, urllib.request

UA = "Mozilla/5.0 (compatible; OctagonAlertBot/0.1; +https://github.com/mrhaibaoseal-lang/ufc)"

def fetch(url, headers=None, data=None):
    h = {"User-Agent": UA}
    h.update(headers or {})
    req = urllib.request.Request(url, headers=h, data=data)
    with urllib.request.urlopen(req, timeout=30) as r:
        return r.status, r.headers.get("content-type"), r.read()

def show(name, url, n=600, **kw):
    print("=" * 100); print(name, url)
    try:
        s, ct, b = fetch(url, **kw)
        print("HTTP", s, ct, len(b))
        print(b[:n].decode("utf-8", "replace"))
        return b
    except urllib.error.HTTPError as e:
        print("HTTP", e.code, e.read()[:300])
    except Exception as e:
        print("ERR", repr(e))

FEEDS = {
    "mmafighting": "https://www.mmafighting.com/rss/index.xml",
    "sherdog": "https://www.sherdog.com/rss/news.xml",
    "mmamania": "https://www.mmamania.com/rss/index.xml",
    "bloodyelbow": "https://bloodyelbow.com/feed/",
    "mmanews": "https://www.mmanews.com/feed",
    "cagesidepress": "https://cagesidepress.com/feed/",
}
for k, u in FEEDS.items():
    b = show(k, u, 200)
    if b:
        t = b.decode("utf-8", "replace")
        items = re.findall(r"<(item|entry)[ >].*?</\1>", t, re.S)
        print("items", len(items))
        if items:
            it = re.search(r"<(item|entry)[ >].*?</\1>", t, re.S).group(0)
            print(it[:1500])

for u in [
    "https://site.api.espn.com/apis/site/v2/sports/mma/ufc/rankings",
    "https://site.web.api.espn.com/apis/site/v2/sports/mma/ufc/rankings",
    "https://sports.core.api.espn.com/v2/sports/mma/leagues/ufc/rankings",
    "https://site.api.espn.com/apis/site/v2/sports/mma/rankings",
]:
    show("espn-rank", u, 1500)

b = show("wiki", "https://en.wikipedia.org/w/api.php?action=parse&page=UFC_rankings&prop=wikitext&format=json&formatversion=2", 300)
if b:
    wt = json.loads(b)["parse"]["wikitext"]
    print("wikitext len", len(wt))
    i = wt.find("Heavyweight")
    print(wt[:3000])
    print("....")
    print(wt[i:i+3000])

tok = os.environ.get("GITHUB_TOKEN", "")
body = json.dumps({"model": "openai/gpt-4o-mini", "messages": [
    {"role": "system", "content": "把 UFC 新聞標題翻成台灣繁體中文，只回譯文。"},
    {"role": "user", "content": "Jon Jones vacates heavyweight title, retires from MMA"}]}).encode()
show("ghmodels", "https://models.github.ai/inference/chat/completions", 1500,
     headers={"Authorization": f"Bearer {tok}", "Content-Type": "application/json", "Accept": "application/json"}, data=body)
