"""選手頭像索引 headshots.json：對 ESPN 頭像網址做 HEAD 檢查，記下哪些選手沒有照片。

App 讀這個檔，對 missing 的選手不再發請求，直接顯示縮寫。
- 選手 id 來自 OUT_DIR 裡的 events.json 與 years/*.json。
- 只查「新」選手；missing 的人超過 30 天才重查（ESPN 之後可能補照片）。
- 每次最多查 MAX_NEW 位，其餘留到下次，避免拖長排程。
- 缺圖率寫到 GITHUB_STEP_SUMMARY（雲端 Claude 環境連不到 espncdn，只能在 Actions 量）。

用法：python pipeline/build_headshots.py OUT_DIR
"""
import glob
import json
import os
import sys
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone

URL = "https://a.espncdn.com/i/headshots/mma/players/full/{}.png"
MAX_NEW = 1500
RECHECK_DAYS = 30


def load(path):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def collect_ids(out_dir):
    ids = set()
    paths = glob.glob(os.path.join(out_dir, "years", "[0-9]*.json")) + [os.path.join(out_dir, "events.json")]
    for p in paths:
        for ev in (load(p) or {}).get("events") or []:
            for b in ev.get("bouts") or []:
                for side in ("red", "blue"):
                    pid = (b.get(side) or {}).get("id")
                    if pid and str(pid).isdigit():
                        ids.add(str(pid))
    return ids


def check(pid):
    """True 有照片、False 404/410、None 暫時查不到（網路錯誤，下次再試）"""
    req = urllib.request.Request(URL.format(pid), method="HEAD", headers={"User-Agent": "Mozilla/5.0"})
    for attempt in range(2):
        try:
            with urllib.request.urlopen(req, timeout=15) as r:
                return r.status == 200
        except urllib.error.HTTPError as e:
            if e.code in (404, 410):
                return False
            time.sleep(1)
        except Exception:
            time.sleep(1)
    return None


def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else "out"
    now = datetime.now(timezone.utc)
    prev = load(os.path.join(out_dir, "headshots.json")) or {}
    ok = set(prev.get("ok") or [])
    missing = {str(k): v for k, v in (prev.get("missing") or {}).items()}  # id -> 檢查日 YYYY-MM-DD

    ids = collect_ids(out_dir)
    today = now.strftime("%Y-%m-%d")
    stale = {i for i, d in missing.items()
             if (now - datetime.strptime(d, "%Y-%m-%d").replace(tzinfo=timezone.utc)).days >= RECHECK_DAYS}
    todo = sorted((ids - ok - set(missing)) | (stale & ids), key=int)[:MAX_NEW]

    unknown = 0
    if todo:
        with ThreadPoolExecutor(max_workers=16) as ex:
            for pid, res in zip(todo, ex.map(check, todo)):
                if res is True:
                    ok.add(pid)
                    missing.pop(pid, None)
                elif res is False:
                    ok.discard(pid)
                    missing[pid] = today
                else:
                    unknown += 1

    total = len(ok) + len(missing)
    rate = len(missing) / total * 100 if total else 0
    doc = {
        "schemaVersion": 1,
        "generatedAt": now.strftime("%Y-%m-%dT%H:%M:%SZ"),
        "ok": sorted(ok, key=int),
        "missing": dict(sorted(missing.items(), key=lambda kv: int(kv[0]))),
    }
    os.makedirs(out_dir, exist_ok=True)
    with open(os.path.join(out_dir, "headshots.json"), "w", encoding="utf-8") as f:
        json.dump(doc, f, ensure_ascii=False, separators=(",", ":"))

    msg = (f"### headshots.json\n本次檢查 {len(todo)} 位（暫時失敗 {unknown}）；"
           f"已知 {total} 位，有照片 {len(ok)}、缺圖 {len(missing)}（缺圖率 {rate:.1f}%）；"
           f"賽事檔內選手共 {len(ids)} 位，尚未檢查 {len(ids - ok - set(missing))} 位\n")
    print(msg)
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as f:
            f.write(msg)


if __name__ == "__main__":
    main()
