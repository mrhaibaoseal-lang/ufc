"""Build events.json for the app from free sources.

Sources:
  - ESPN public scoreboard (card, times, weight classes, results)
  - The Odds API (moneyline odds), optional: needs ODDS_API_KEY

Usage: python pipeline/build_events.py OUT_DIR
Writes OUT_DIR/events.json. If ESPN fails, nothing is written and the
previous file stays (the script exits 1 so the run shows as failed).
"""
import json
import os
import re
import sys
import time
import unicodedata
import urllib.error
import urllib.request
from datetime import datetime, timezone

UA = "UFCAppData/0.1 (personal project; github.com/mrhaibaoseal-lang/ufc)"
ESPN_URLS = [
    "https://site.api.espn.com/apis/site/v2/sports/mma/ufc/scoreboard",
    "https://site.web.api.espn.com/apis/site/v2/sports/mma/ufc/scoreboard",
]
ODDS_URL = ("https://api.the-odds-api.com/v4/sports/mma_mixed_martial_arts/odds/"
            "?regions=us&markets=h2h&oddsFormat=american&apiKey={key}")
SEGMENTS = ["main", "prelims", "early_prelims"]  # latest start time first


def get_json(url, tries=3):
    last = None
    for i in range(tries):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "application/json"})
            with urllib.request.urlopen(req, timeout=30) as r:
                return json.loads(r.read())
        except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as e:
            last = e
            time.sleep(2 * (i + 1))
    raise RuntimeError(f"{url.split('?')[0]}: {last}")


def norm_name(name):
    s = unicodedata.normalize("NFKD", name or "").encode("ascii", "ignore").decode()
    s = re.sub(r"\b(jr|sr|ii|iii)\b\.?", "", s.lower())
    return re.sub(r"[^a-z]", "", s)


def last_name(name):
    parts = (name or "").split()
    return norm_name(parts[-1]) if parts else ""


def headshot(c, a):
    h = a.get("headshot")
    if isinstance(h, dict) and h.get("href"):
        return h["href"]
    if isinstance(h, str) and h:
        return h
    aid = c.get("id") or a.get("id")
    # ESPN 的選手頭像固定路徑；沒有照片的選手會 404，App 改顯示姓名縮寫
    return f"https://a.espncdn.com/i/headshots/mma/players/full/{aid}.png" if aid else None


SPORTSDB_NEXT = "https://www.thesportsdb.com/api/v1/json/123/eventsnextleague.php?id=4443"
SPORTSDB_PAST = "https://www.thesportsdb.com/api/v1/json/123/eventspastleague.php?id=4443"


def attach_posters(events):
    """Poster from TheSportsDB (free test key), matched by date within 1 day."""
    rows = []
    for url in (SPORTSDB_NEXT, SPORTSDB_PAST):
        try:
            rows += get_json(url).get("events") or []
        except (RuntimeError, AttributeError):
            pass
    n = 0
    for ev in events:
        when = (ev.get("mainCardAt") or ev.get("startAt") or "")[:10]
        if not when:
            continue
        d0 = datetime.strptime(when, "%Y-%m-%d")
        best = None
        for r in rows:
            day = r.get("dateEvent") or ""
            img = r.get("strPoster") or r.get("strThumb") or r.get("strFanart")
            if not day or not img:
                continue
            if abs((datetime.strptime(day, "%Y-%m-%d") - d0).days) <= 1:
                best = {"poster": r.get("strPoster") or None, "thumb": r.get("strThumb") or r.get("strFanart") or None}
                break
        if best:
            ev["posterUrl"] = best["poster"]
            ev["thumbUrl"] = best["thumb"]
            n += 1
        else:
            ev["posterUrl"] = ev["thumbUrl"] = None
    return n


def fighter(c):
    a = c.get("athlete") or {}
    rec = next((r.get("summary") for r in c.get("records") or [] if r.get("summary")), None)
    flag = a.get("flag") or {}
    return {
        "id": str(c.get("id") or a.get("id") or ""),
        "name": a.get("displayName") or a.get("fullName") or "TBA",
        "shortName": a.get("shortName"),
        "record": rec,
        "country": flag.get("alt"),
        "flagUrl": flag.get("href"),
        "headshotUrl": headshot(c, a),
        "winner": c.get("winner"),
    }


METHODS = [("decision", "Decision"), ("kotko", "KO/TKO"), ("ko", "KO/TKO"), ("tko", "KO/TKO"),
           ("submission", "Submission"), ("dq", "DQ"), ("disqualif", "DQ"), ("draw", "Draw"),
           ("no contest", "No Contest")]


def result(comp, comps):
    """Method/round/time and judges' scores for a finished bout."""
    st = comp.get("status") or {}
    if ((st.get("type") or {}).get("state")) != "post":
        return None
    method = None
    for d in comp.get("details") or []:
        text = ((d.get("type") or {}).get("text") or "").lower()
        if text.startswith("unofficial winner") or text.startswith("official winner") or "draw" in text:
            for key, label in METHODS:
                if key in text:
                    method = label
                    break
            if method:
                break
    scores = []
    try:
        a = comps[0]["linescores"][0]["linescores"]
        b = comps[1]["linescores"][0]["linescores"]
        scores = [f"{int(x['value'])}-{int(y['value'])}" for x, y in zip(a, b)]
    except (KeyError, IndexError, TypeError, ValueError):
        pass
    if not method and scores:
        method = "Decision"  # 舊賽事 ESPN 沒寫方式，有裁判分數就是判定
    return {"method": method, "round": st.get("period"), "time": st.get("displayClock"),
            "scores": scores or None}


def bout(comp):
    comps = sorted(comp.get("competitors") or [], key=lambda c: c.get("order", 9))
    red = fighter(comps[0]) if comps else fighter({})
    blue = fighter(comps[1]) if len(comps) > 1 else fighter({})
    st = (comp.get("status") or {}).get("type") or {}
    winner = "red" if red.pop("winner") else ("blue" if blue.pop("winner") else None)
    blue.pop("winner", None)
    fmt = (comp.get("format") or {}).get("regulation") or {}
    wc = (comp.get("type") or {}).get("abbreviation") or (comp.get("type") or {}).get("text")
    notes = " ".join(n.get("headline", "") for n in comp.get("notes") or [])
    return {
        "id": str(comp.get("id")),
        "weightClass": wc,
        "rounds": fmt.get("periods"),
        "titleFight": "title" in (notes + " " + (wc or "")).lower(),
        "scheduledAt": comp.get("date") or comp.get("startDate"),
        "status": st.get("state") or "pre",  # pre / in / post
        "statusText": st.get("shortDetail") or st.get("description"),
        "red": red,
        "blue": blue,
        "winner": winner,
        "round": (comp.get("status") or {}).get("period"),
        "clock": (comp.get("status") or {}).get("displayClock"),
        "result": result(comp, comps),
        "odds": None,
    }


def event(ev):
    comps = ev.get("competitions") or []
    bouts = [bout(c) for c in comps]
    # ESPN lists bouts from the first early prelim to the main event.
    bouts.reverse()
    times = sorted({b["scheduledAt"] for b in bouts if b["scheduledAt"]}, reverse=True)
    seg_of = {t: SEGMENTS[min(i, len(SEGMENTS) - 1)] for i, t in enumerate(times)}
    for i, b in enumerate(bouts):
        b["order"] = i + 1
        b["segment"] = seg_of.get(b["scheduledAt"], "main")
    if bouts:
        bouts[0]["mainEvent"] = True
    venue = (comps[0].get("venue") if comps else None) or {}
    addr = venue.get("address") or {}
    st = (ev.get("status") or {}).get("type") or {}
    return {
        "id": str(ev.get("id")),
        "name": ev.get("name"),
        "shortName": ev.get("shortName"),
        "startAt": times[-1] if times else ev.get("date"),
        "mainCardAt": times[0] if times else ev.get("date"),
        "endAt": ev.get("endDate"),
        "status": st.get("state") or "pre",
        "venue": {"name": venue.get("fullName"), "city": addr.get("city"),
                  "state": addr.get("state"), "country": addr.get("country")},
        "bouts": bouts,
    }


def attach_odds(events, odds_rows):
    by_pair = {}
    by_last = {}
    for row in odds_rows:
        prices = {}
        books = row.get("bookmakers") or []
        for bk in books:
            for m in bk.get("markets") or []:
                if m.get("key") != "h2h":
                    continue
                for o in m.get("outcomes") or []:
                    prices.setdefault(o["name"], []).append(o["price"])
        if len(prices) != 2:
            continue
        a, b = list(prices)
        entry = {"prices": prices, "books": len(books),
                 "updatedAt": max((bk.get("last_update") or "" for bk in books), default=None)}
        by_pair[frozenset((norm_name(a), norm_name(b)))] = entry
        by_last[frozenset((last_name(a), last_name(b)))] = entry

    def median(xs):
        xs = sorted(xs)
        return xs[len(xs) // 2]

    matched = 0
    for ev in events:
        for b in ev["bouts"]:
            r, bl = b["red"]["name"], b["blue"]["name"]
            entry = by_pair.get(frozenset((norm_name(r), norm_name(bl)))) \
                or by_last.get(frozenset((last_name(r), last_name(bl))))
            if not entry:
                continue
            red_p = blue_p = None
            for name, ps in entry["prices"].items():
                if norm_name(name) == norm_name(r) or last_name(name) == last_name(r):
                    red_p = median(ps)
                else:
                    blue_p = median(ps)
            if red_p is None or blue_p is None:
                continue
            b["odds"] = {"red": red_p, "blue": blue_p, "books": entry["books"],
                         "updatedAt": entry["updatedAt"]}
            matched += 1
    return matched


def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else "out"
    os.makedirs(out_dir, exist_ok=True)

    data, errors = None, []
    for url in ESPN_URLS:
        try:
            data = get_json(url)
            break
        except RuntimeError as e:
            errors.append(str(e))
    if data is None:
        print("::error::ESPN 全部失敗，保留上一版 events.json：" + " / ".join(errors))
        return 1

    events = [event(ev) for ev in data.get("events") or []]
    events = [e for e in events if e["bouts"]]
    if not events:
        print("::error::ESPN 回傳沒有戰卡，保留上一版 events.json")
        return 1

    sources = ["ESPN"]
    if attach_posters(events):
        sources.append("TheSportsDB")
    key = os.environ.get("ODDS_API_KEY", "")
    if key:
        try:
            rows = get_json(ODDS_URL.format(key=key))
            n = attach_odds(events, rows)
            sources.append("The Odds API")
            print(f"賠率：對上 {n} 場")
        except RuntimeError as e:
            print(f"::warning::賠率抓取失敗，這版不含賠率：{str(e).replace(key, '***')}")

    doc = {
        "schemaVersion": 1,
        "generatedAt": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "sources": sources,
        "events": events,
    }
    path = os.path.join(out_dir, "events.json")
    with open(path, "w", encoding="utf-8") as f:
        json.dump(doc, f, ensure_ascii=False, indent=1)
    for ev in events:
        print(f"{ev['name']}｜主卡 {ev['mainCardAt']}｜{len(ev['bouts'])} 場｜海報 {ev.get('posterUrl')}｜縮圖 {ev.get('thumbUrl')}")
        for b in ev["bouts"]:
            o = b["odds"]
            odds = f" ({o['red']:+d} / {o['blue']:+d})" if o else ""
            print(f"  {b['order']:>2}. [{b['segment']}] {b['red']['name']} vs {b['blue']['name']} [{b['red']['headshotUrl']}]"
                  f" · {b['weightClass']} · {b['rounds']}R{odds}")
    if os.environ.get("DUMP_RAW"):
        with open(os.path.join(out_dir, "raw-espn-scoreboard.json"), "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=1)
    return 0


if __name__ == "__main__":
    sys.exit(main())
