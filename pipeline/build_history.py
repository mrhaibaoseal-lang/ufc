"""Build per-year event files for the app's event list (upcoming + history).

ESPN's public scoreboard returns every UFC event of a year, full card and
results included, in one request: scoreboard?dates=YYYY.

Usage: python pipeline/build_history.py OUT_DIR
Writes OUT_DIR/years/YYYY.json (same shape as events.json) and
OUT_DIR/years/index.json. Finished years are written once and then kept;
last year, this year and next year are rebuilt on every run.
"""
import json
import os
import sys
import time
from datetime import datetime, timezone

from build_events import event, get_json

SCOREBOARD = "https://site.api.espn.com/apis/site/v2/sports/mma/ufc/scoreboard?dates={year}&limit=200"
FIRST_YEAR = 2010
FORMAT = 2  # 解析方式改了就加 1，下次排程會把舊年份全部重建


def build_year(year):
    data = get_json(SCOREBOARD.format(year=year))
    events = [event(ev) for ev in data.get("events") or []]
    events = [e for e in events if e["bouts"]]
    events.sort(key=lambda e: e.get("startAt") or "")
    return events


def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else "out"
    ydir = os.path.join(out_dir, "years")
    os.makedirs(ydir, exist_ok=True)
    now = datetime.now(timezone.utc)
    stamp = now.strftime("%Y-%m-%dT%H:%M:%SZ")
    live_years = {now.year - 1, now.year, now.year + 1}

    index_path = os.path.join(ydir, "index.json")
    try:
        with open(index_path, encoding="utf-8") as f:
            index = {y["year"]: y for y in json.load(f).get("years", [])}
    except (OSError, ValueError):
        index = {}

    failed = 0
    for year in range(FIRST_YEAR, now.year + 2):
        path = os.path.join(ydir, f"{year}.json")
        # FORMAT 變了就全部重抓一次
        if year not in live_years and os.path.exists(path) and index.get(year, {}).get("format") == FORMAT:
            continue
        try:
            events = build_year(year)
        except RuntimeError as e:
            print(f"::warning::{year} 抓取失敗，保留舊檔：{e}")
            failed += 1
            continue
        old_n = index.get(year, {}).get("events") or 0
        if not events:
            if old_n and os.path.exists(path):
                # ESPN 偶爾回空陣列：有舊檔就保留，不把整年清掉
                print(f"::warning::{year} 這次回傳沒有賽事，保留舊檔（{old_n} 場）")
                failed += 1
            else:
                print(f"{year}：沒有賽事")
                index.pop(year, None)
            continue
        if old_n >= 10 and len(events) < old_n * 0.5:
            # 賽事數突然少一半以上，多半是來源異常：保留舊檔
            print(f"::warning::{year} 只抓到 {len(events)} 場（上次 {old_n} 場），疑似來源異常，保留舊檔")
            failed += 1
            continue
        doc = {"schemaVersion": 1, "generatedAt": stamp, "sources": ["ESPN"], "events": events}
        with open(path, "w", encoding="utf-8") as f:
            json.dump(doc, f, ensure_ascii=False, separators=(",", ":"))
        done = sum(1 for e in events if e["status"] == "post")
        index[year] = {"year": year, "events": len(events), "finished": done, "format": FORMAT}
        print(f"{year}：{len(events)} 場賽事（已結束 {done}）")
        time.sleep(1)

    years = sorted(index.values(), key=lambda y: y["year"], reverse=True)
    with open(index_path, "w", encoding="utf-8") as f:
        json.dump({"schemaVersion": 1, "generatedAt": stamp, "years": years}, f, ensure_ascii=False, indent=1)
    print(f"index：{len(years)} 年")
    return 0 if failed < 3 else 1


if __name__ == "__main__":
    sys.exit(main())
