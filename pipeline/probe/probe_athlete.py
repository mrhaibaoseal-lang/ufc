"""Probe ESPN athlete endpoints for the fighter page (dump trimmed JSON to the log)."""
import json
import urllib.error
import urllib.request

UA = "UFCAppProbe/0.1 (personal project; github.com/mrhaibaoseal-lang/ufc)"
IDS = ["2504169"]
B = "https://site.web.api.espn.com/apis/common/v3/sports/mma/athletes/{id}"
URLS = [B + s for s in ["/fighthistory", "/history", "/results", "/gamelog", "/splits", "/bio", "/fights"]] + [
    "https://sports.core.api.espn.com/v2/sports/mma/leagues/ufc/events/600057326/competitions/401838265?lang=en&region=us",
    "https://sports.core.api.espn.com/v2/sports/mma/leagues/ufc/events/600057326/competitions/401838265/competitors/2504169?lang=en&region=us",
    "https://sports.core.api.espn.com/v2/sports/mma/leagues/ufc/events/600057326/competitions/401838265/status?lang=en&region=us",
    "https://sports.core.api.espn.com/v2/sports/mma/athletes/{id}/eventlog?limit=100",
]


def trim(o, depth=0):
    if depth > 6:
        return "…"
    if isinstance(o, dict):
        return {k: trim(v, depth + 1) for k, v in list(o.items())[:40]}
    if isinstance(o, list):
        return [trim(v, depth + 1) for v in o[:3]] + ([f"…+{len(o) - 3}"] if len(o) > 3 else [])
    if isinstance(o, str) and len(o) > 160:
        return o[:160] + "…"
    return o


for aid in IDS:
    for u in URLS:
        url = u.format(id=aid)
        print("=" * 100)
        print(url)
        try:
            req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "application/json"})
            with urllib.request.urlopen(req, timeout=30) as r:
                body = r.read()
            print("OK", len(body), "bytes")
            d = json.loads(body)
            if isinstance(d, dict):
                print("KEYS", list(d.keys()))
            print(json.dumps(trim(d), ensure_ascii=False, indent=1)[:6000])
        except urllib.error.HTTPError as e:
            print("HTTP", e.code)
        except Exception as e:
            print("ERR", e)
    IDS_DONE = True
