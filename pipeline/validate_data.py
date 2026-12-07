"""發佈到 data 分支前的最後一道關：每個 JSON 都要解得開、而且不是空的。

不合格的檔案還原成 data 分支上一版（新檔直接刪掉），App 永遠只會讀到上一份好資料。
腳本中途當掉留下寫一半的檔、來源回空資料、格式改版，都在這裡擋下來。

用法：python pipeline/validate_data.py OUT_DIR（OUT_DIR 是 data 分支的 worktree）
"""
import glob
import json
import os
import subprocess
import sys


def check_events(doc, min_events=1):
    evs = doc.get("events")
    if not isinstance(evs, list):
        return "events 不是陣列"
    if len(evs) < min_events:
        return f"只有 {len(evs)} 場賽事"
    for ev in evs:
        if not isinstance(ev, dict) or not ev.get("id") or not isinstance(ev.get("bouts"), list):
            return "賽事缺 id 或 bouts"
        for b in ev["bouts"]:
            if not isinstance(b, dict) or not b.get("id") or not isinstance(b.get("red"), dict) or not isinstance(b.get("blue"), dict):
                return "場次缺 id 或選手"
    if min_events and not any(ev["bouts"] for ev in evs):
        return "沒有任何戰卡"
    return None


def check_news(doc):
    items = doc.get("items")
    if not isinstance(items, list) or not items:
        return "沒有新聞"
    return None


def check_rankings(doc):
    divs = doc.get("divisions")
    if not isinstance(divs, list) or len(divs) < 8:
        return f"量級太少（{len(divs) if isinstance(divs, list) else 0}）"
    if not all(isinstance(d, dict) and d.get("fighters") for d in divs):
        return "有量級沒有選手"
    return None


def check_search(doc):
    if not isinstance(doc.get("fighters"), list) or not doc["fighters"]:
        return "沒有選手"
    return None


def check_years_index(doc):
    if not isinstance(doc.get("years"), list) or not doc["years"]:
        return "沒有年份"
    return None


def check_dict(doc):
    return None if isinstance(doc, dict) else "不是物件"


RULES = {
    "events.json": check_events,
    "news.json": check_news,
    "rankings.json": check_rankings,
    "search.json": check_search,
    "years/index.json": check_years_index,
    "headshots.json": check_dict,
    "twitch.json": check_dict,
}


def restore(out_dir, rel):
    """還原成 data 分支上一版；上一版沒有這個檔就刪掉"""
    r = subprocess.run(["git", "-C", out_dir, "checkout", "HEAD", "--", rel], capture_output=True, text=True)
    if r.returncode == 0:
        return "已還原上一版"
    try:
        os.remove(os.path.join(out_dir, rel))
    except OSError:
        pass
    return "上一版沒有這個檔，已刪除"


def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else "out"
    targets = dict(RULES)
    for path in glob.glob(os.path.join(out_dir, "years", "[0-9]*.json")):
        # 年份檔可以是空的（例如明年還沒排賽事），但格式要對
        targets[os.path.relpath(path, out_dir)] = lambda d: check_events(d, min_events=0)

    bad = 0
    print("### 資料檢查")
    for rel, rule in sorted(targets.items()):
        path = os.path.join(out_dir, rel)
        if not os.path.exists(path):
            continue
        try:
            with open(path, encoding="utf-8") as f:
                doc = json.load(f)
            problem = rule(doc) if isinstance(doc, dict) else "最外層不是物件"
        except (OSError, ValueError) as e:
            problem = f"JSON 解析失敗：{e}"
        if problem:
            bad += 1
            print(f"::error::{rel} 不合格（{problem}），{restore(out_dir, rel)}")
    print("全部通過" if not bad else f"{bad} 個檔案不合格，已擋下")
    return 0


if __name__ == "__main__":
    sys.exit(main())
