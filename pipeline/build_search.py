"""搜尋索引：把 years/*.json、events.json、rankings.json 整理成一個小檔 search.json。

App 的搜尋分頁讀這個檔，就不用下載全部年份（約 7 MB）。
- fighters：每位出賽過的選手一筆（id、名字、最新戰績、國家、量級、最後一場日期、出賽場數、排名）
- events：每場賽事一筆（id、名字、年份、日期、主賽兩位選手、狀態）

用法：python pipeline/build_search.py OUT_DIR（OUT_DIR 裡已經有 years/ 與 events.json）
"""
import glob
import json
import os
import sys
from datetime import datetime, timezone


def load(path):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else "out"
    events = {}
    for path in sorted(glob.glob(os.path.join(out_dir, "years", "[0-9]*.json"))):
        doc = load(path) or {}
        for ev in doc.get("events") or []:
            events[ev["id"]] = ev
    # events.json 較新（下一場的戰卡變動先出現在這裡）
    for ev in (load(os.path.join(out_dir, "events.json")) or {}).get("events") or []:
        events[ev["id"]] = ev

    fighters = {}
    ev_rows = []
    for ev in sorted(events.values(), key=lambda e: e.get("startAt") or ""):
        start = ev.get("mainCardAt") or ev.get("startAt") or ""
        bouts = sorted(ev.get("bouts") or [], key=lambda b: b.get("order") or 99)
        main = bouts[0] if bouts else None
        ev_rows.append({
            "id": ev["id"],
            "name": ev.get("name") or ev.get("shortName") or "UFC",
            "year": int(start[:4]) if start[:4].isdigit() else None,
            "date": start or None,
            "status": ev.get("status"),
            "main": [main["red"]["name"], main["blue"]["name"]] if main else None,
            "venue": ", ".join(x for x in [(ev.get("venue") or {}).get("city"), (ev.get("venue") or {}).get("country")] if x) or None,
        })
        for b in bouts:
            for side in ("red", "blue"):
                p = b.get(side) or {}
                pid = p.get("id")
                if not pid or not p.get("name") or "TBA" in p["name"].split() or p["name"] == "TBD":
                    continue
                f = fighters.setdefault(pid, {"id": pid, "name": p["name"], "fights": 0})
                f["fights"] += 1
                # 依時間排序走過，最後一次看到的就是最新資料
                f["name"] = p["name"]
                if p.get("record"):
                    f["record"] = p["record"]
                if p.get("country") and p["country"] != "default":
                    f["country"] = p["country"]
                if b.get("weightClass"):
                    f["weightClass"] = b["weightClass"]
                f["last"] = start or None

    rk = load(os.path.join(out_dir, "rankings.json")) or {}
    for d in rk.get("divisions") or []:
        if d.get("p4p"):
            continue
        for r in d.get("fighters") or []:
            f = fighters.get(r.get("id") or "")
            if f and "rank" not in f:
                f["rank"] = ("冠軍" if r["rank"] == "C" else "暫定冠軍" if r["rank"] == "IC" else f"#{r['rank']}") + " " + d.get("nameZh", "")

    doc = {
        "schemaVersion": 1,
        "generatedAt": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "fighters": sorted(fighters.values(), key=lambda f: f.get("last") or "", reverse=True),
        "events": list(reversed(ev_rows)),
    }
    path = os.path.join(out_dir, "search.json")
    prev_n = len((load(path) or {}).get("fighters") or [])
    if not doc["fighters"] or (prev_n >= 100 and len(doc["fighters"]) < prev_n * 0.5):
        # 年份檔讀不到或大量缺漏：保留上一版，不讓 App 搜尋變空
        print(f"::error::search.json 只整理出 {len(doc['fighters'])} 位選手（上次 {prev_n}），保留上一版")
        return 1
    with open(path, "w", encoding="utf-8") as f:
        json.dump(doc, f, ensure_ascii=False, separators=(",", ":"))
    print(f"search.json：{len(doc['fighters'])} 位選手、{len(doc['events'])} 場賽事，{os.path.getsize(path) // 1024} KB")
    return 0


if __name__ == "__main__":
    sys.exit(main())
