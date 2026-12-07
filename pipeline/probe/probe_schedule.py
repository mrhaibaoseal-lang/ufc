"""Probe ESPN endpoints for the event list (upcoming + history)."""
import json
import urllib.error
import urllib.request

UA = "UFCAppProbe/0.1 (personal project; github.com/mrhaibaoseal-lang/ufc)"
SB = "https://site.api.espn.com/apis/site/v2/sports/mma/ufc/scoreboard"


def get(url):
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "application/json"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.loads(r.read())


def show(url, f):
    print("=" * 100)
    print(url)
    try:
        f(get(url))
    except urllib.error.HTTPError as e:
        print("HTTP", e.code)
    except Exception as e:
        print("ERR", repr(e))


def board(d):
    print("KEYS", list(d.keys()))
    lg = (d.get("leagues") or [{}])[0]
    cal = lg.get("calendar") or []
    print("calendarType", lg.get("calendarType"), "calendar len", len(cal),
          "start", lg.get("calendarStartDate"), "end", lg.get("calendarEndDate"))
    for c in cal[:3] + cal[-3:]:
        print("  CAL", json.dumps(c, ensure_ascii=False)[:400])
    evs = d.get("events") or []
    print("events", len(evs))
    for e in evs[:5]:
        comps = e.get("competitions") or []
        print("  EV", e.get("id"), e.get("date"), e.get("name"), "bouts", len(comps),
              (e.get("status") or {}).get("type", {}).get("state"))


for u in [SB, SB + "?dates=2025", SB + "?dates=20250301-20250331", SB + "?dates=2016",
          SB + "?dates=20251004", SB + "?dates=2027", SB + "?limit=200&dates=2026"]:
    show(u, board)

show("https://sports.core.api.espn.com/v2/sports/mma/leagues/ufc/events?dates=2025&limit=100",
     lambda d: print("count", d.get("count"), "items", len(d.get("items") or []),
                     json.dumps((d.get("items") or [])[:2])))
show("https://sports.core.api.espn.com/v2/sports/mma/leagues/ufc/calendar/ondays?dates=2025",
     lambda d: print(json.dumps(d)[:1500]))
show("https://sports.core.api.espn.com/v2/sports/mma/leagues/ufc/seasons",
     lambda d: print(json.dumps(d)[:800]))
