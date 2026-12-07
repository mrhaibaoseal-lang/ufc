"""Probe candidate data sources once and report whether they are usable.

Each source gets a single GET. Results go to stdout and, inside GitHub
Actions, to the job summary.
"""
import json
import os
import re
import time
import urllib.error
import urllib.request
import xml.etree.ElementTree as ET

UA = "UFCAppProbe/0.1 (personal project; github.com/mrhaibaoseal-lang/ufc)"
BROWSER_UA = ("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 "
              "(KHTML, like Gecko) Chrome/131.0 Safari/537.36")
ODDS_KEY = os.environ.get("ODDS_API_KEY", "")


def fetch(url, ua=UA):
    req = urllib.request.Request(url, headers={"User-Agent": ua, "Accept": "*/*"})
    start = time.time()
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            body = r.read()
            return r.status, body, round(time.time() - start, 2), r.headers.get("Content-Type", "")
    except urllib.error.HTTPError as e:
        body = e.read() if hasattr(e, "read") else b""
        return e.code, body, round(time.time() - start, 2), e.headers.get("Content-Type", "") if e.headers else ""
    except Exception as e:  # network error
        return None, str(e).encode(), round(time.time() - start, 2), ""


def check_wiki(body):
    data = json.loads(body)
    text = data["parse"]["wikitext"]["*"]
    sched = "Scheduled events" in text
    upcoming = re.findall(r"\[\[(UFC[^\]|]*)", text.split("Past events")[0])[:3]
    return f"排程段落={'有' if sched else '無'}；即將賽事樣本={upcoming}"


def check_ufcstats_upcoming(body):
    html = body.decode("utf-8", "ignore")
    if "event-details" in html:
        ev = re.findall(r'event-details/[0-9a-f]+[^>]*>\s*([^<]+?)\s*<', html)
        return f"賽事數={len(ev)}；樣本={ev[:3]}；長度={len(html)}"
    names = re.findall(r'class="b-link b-link_style_(?:white|black)"[^>]*>\s*([^<]+?)\s*</a>', html)
    return f"賽事數={len(names)}；樣本={names[:3]}"


def check_ufcstats_fighters(body):
    html = body.decode("utf-8", "ignore")
    rows = re.findall(r'fighter-details/[0-9a-f]+', html)
    return f"選手連結數={len(set(rows))}"


def check_espn(body):
    data = json.loads(body)
    events = data.get("events") or data.get("items") or []
    names = [e.get("name") or e.get("$ref", "")[:60] for e in events[:3]]
    comps = [c for e in events if isinstance(e, dict) for c in e.get("competitions", [])]
    extra = ""
    if comps:
        c = comps[-1]
        who = [x.get("athlete", {}).get("displayName") for x in c.get("competitors", [])]
        extra = (f"；最後一場={who}；欄位={sorted(c.keys())[:25]}；"
                 f"有賠率={'odds' in c}；時間={c.get('date')}；卡別={c.get('cardSegment') or c.get('type')}")
    return f"events={len(events)}；對戰數={len(comps)}；樣本={names}{extra}"


def check_json_any(body):
    data = json.loads(body)
    if isinstance(data, list):
        return f"JSON 陣列，{len(data)} 筆"
    return f"JSON 物件，欄位={list(data)[:6]}"


def check_odds(body):
    data = json.loads(body)
    if isinstance(data, list):
        sample = []
        for d in data[:4]:
            books = d.get("bookmakers", [])
            price = ""
            if books:
                outs = books[0]["markets"][0]["outcomes"]
                price = " / ".join(f"{o['name']} {o['price']}" for o in outs)
            sample.append(f"{d.get('commence_time')} {price} ({len(books)} 家)")
        return f"對戰數={len(data)}；樣本={sample}"
    return f"回應={str(data)[:120]}"


def check_rss(body):
    root = ET.fromstring(body)
    items = root.findall(".//item") or root.findall(".//{http://www.w3.org/2005/Atom}entry")
    titles = []
    for it in items[:3]:
        t = it.find("title")
        if t is None:
            t = it.find("{http://www.w3.org/2005/Atom}title")
        titles.append((t.text or "").strip()[:60] if t is not None else "")
    return f"項目數={len(items)}；樣本={titles}"


def check_sportsdb(body):
    data = json.loads(body)
    events = data.get("events") or []
    return f"賽事數={len(events)}；樣本={[e.get('strEvent') for e in events[:3]]}"


def check_html_marker(body):
    html = body.decode("utf-8", "ignore")
    blocked = any(k in html for k in ("cf-chl", "Just a moment", "challenge-platform", "Attention Required"))
    return f"{'疑似 Cloudflare 驗證頁' if blocked else '一般頁面'}；長度={len(html)}"


def check_reddit(body):
    data = json.loads(body)
    posts = data.get("data", {}).get("children", [])
    return f"貼文數={len(posts)}"


SOURCES = [
    ("維基百科 UFC 賽事列表", "https://en.wikipedia.org/w/api.php?action=parse&page=List_of_UFC_events&prop=wikitext&format=json", UA, check_wiki),
    ("UFCStats 即將賽事", "http://ufcstats.com/statistics/events/upcoming", UA, check_ufcstats_upcoming),
    ("UFCStats 即將賽事（瀏覽器 UA）", "http://ufcstats.com/statistics/events/upcoming", BROWSER_UA, check_ufcstats_upcoming),
    ("UFCStats 選手列表 A", "http://ufcstats.com/statistics/fighters?char=a&page=all", UA, check_ufcstats_fighters),
    ("ESPN site.api scoreboard", "https://site.api.espn.com/apis/site/v2/sports/mma/ufc/scoreboard", UA, check_espn),
    ("ESPN site.web.api scoreboard", "https://site.web.api.espn.com/apis/site/v2/sports/mma/ufc/scoreboard", UA, check_espn),
    ("ESPN core events", "https://sports.core.api.espn.com/v2/sports/mma/leagues/ufc/events", UA, check_espn),
    ("API-Sports MMA（無金鑰，只測連線）", "https://v1.mma.api-sports.io/status", UA, check_json_any),
    ("The Odds API MMA" + ("" if ODDS_KEY else "（無金鑰，只測連線）"),
     f"https://api.the-odds-api.com/v4/sports/mma_mixed_martial_arts/odds/?regions=us&markets=h2h&oddsFormat=american&apiKey={ODDS_KEY}" if ODDS_KEY
     else "https://api.the-odds-api.com/v4/sports/?apiKey=missing", UA, check_odds),
    ("TheSportsDB 下一場賽事（免費金鑰 123）", "https://www.thesportsdb.com/api/v1/json/123/eventsnextleague.php?id=4443", UA, check_sportsdb),
    ("RSS MMA Fighting index", "https://www.mmafighting.com/rss/index.xml", UA, check_rss),
    ("RSS MMA Fighting feed", "https://www.mmafighting.com/feed", UA, check_rss),
    ("RSS MMA Junkie", "https://mmajunkie.usatoday.com/feeds/all", UA, check_rss),
    ("RSS MMA Junkie (rss)", "https://mmajunkie.usatoday.com/rss", UA, check_rss),
    ("RSS ESPN MMA", "https://www.espn.com/espn/rss/mma/news", UA, check_rss),
    ("RSS Bloody Elbow", "https://bloodyelbow.com/feed/", UA, check_rss),
    ("RSS MMA News", "https://www.mmanews.com/feed/", UA, check_rss),
    ("RSS Cageside Press", "https://cagesidepress.com/feed/", UA, check_rss),
    ("RSS Sherdog", "https://www.sherdog.com/rss/news.xml", UA, check_rss),
    ("RSS MMA Mania", "https://www.mmamania.com/rss/index.xml", UA, check_rss),
    ("YouTube UFC 頻道 RSS", "https://www.youtube.com/feeds/videos.xml?channel_id=UCvgfXK4nTYKudb0rFR6noLA", UA, check_rss),
    ("Tapology FightCenter", "https://www.tapology.com/fightcenter", BROWSER_UA, check_html_marker),
    ("Reddit r/MMA JSON", "https://www.reddit.com/r/MMA/hot.json?limit=5", UA, check_reddit),
    ("BestFightOdds", "https://www.bestfightodds.com/", BROWSER_UA, check_html_marker),
]


def dump_espn_finished():
    """Print the shape of a finished and a live ESPN bout (fields for live results)."""
    url = "https://site.api.espn.com/apis/site/v2/sports/mma/ufc/scoreboard?dates=20261101-20261207"
    status, body, _, _ = fetch(url)
    print(f"ESPN-DUMP status={status}")
    if status != 200:
        return
    data = json.loads(body)
    for ev in data.get("events", [])[-2:]:
        print("ESPN-DUMP event", ev.get("name"), ev.get("date"), json.dumps(ev.get("status"))[:400])
        for c in (ev.get("competitions") or [])[-2:]:
            c2 = {k: v for k, v in c.items() if k not in ("broadcasts", "geoBroadcasts", "venue", "highlights")}
            for comp in c2.get("competitors", []):
                comp.pop("athlete", None)
            print("ESPN-DUMP comp", json.dumps(c2, ensure_ascii=False)[:3000])


def main():
    if os.environ.get("PROBE_ESPN_DUMP", "1") == "1":
        dump_espn_finished()
    rows = []
    only = os.environ.get("PROBE_ONLY", "")
    if only:
        for name, url, ua, _ in SOURCES:
            if only in name:
                status, body, secs, ctype = fetch(url, ua)
                html = body.decode("utf-8", "ignore")
                print(f"DEBUG {name} status={status} secs={secs} ctype={ctype} len={len(html)}")
                for m in re.finditer(r"(event-details|fighter-details|b-link|<title>)", html):
                    print("DEBUG ctx:", html[max(0, m.start()-80):m.start()+160].replace("\n", " "))
                    break
                print("DEBUG head:", html[:400].replace("\n", " "))
                print("DEBUG mid:", html[len(html)//2:len(html)//2+600].replace("\n", " "))
        return
    for name, url, ua, check in SOURCES:
        status, body, secs, ctype = fetch(url, ua)
        if status == 200:
            try:
                detail = check(body)
                verdict = "OK"
            except Exception as e:
                detail = f"解析失敗：{type(e).__name__}: {str(e)[:100]}"
                verdict = "解析失敗"
        else:
            verdict = "失敗"
            detail = body[:160].decode("utf-8", "ignore").replace("\n", " ")
        rows.append((name, verdict, status, secs, detail))
        print(json.dumps({"source": name, "verdict": verdict, "status": status, "secs": secs, "detail": detail}, ensure_ascii=False))
        time.sleep(1.5)

    lines = ["| 來源 | 結果 | HTTP | 秒 | 細節 |", "| --- | --- | --- | --- | --- |"]
    for name, verdict, status, secs, detail in rows:
        lines.append(f"| {name} | {verdict} | {status} | {secs} | {detail.replace('|', '/')} |")
    md = "\n".join(lines)
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as f:
            f.write("## 資料來源探測結果\n\n" + md + "\n")
    with open("probe-results.md", "w", encoding="utf-8") as f:
        f.write(md + "\n")


if __name__ == "__main__":
    main()
