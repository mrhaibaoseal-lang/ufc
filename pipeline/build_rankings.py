"""Build rankings.json: UFC champions and top 15 for every division.

Source: the English Wikipedia "UFC rankings" article (wikitext via the
MediaWiki API). ESPN's rankings endpoint is years out of date, so it is not
used. Since June 2026 the official list is the Elo-based "Meta UFC Rankings"
(per division, no pound-for-pound); the media panel's pound-for-pound lists
are added while they still exist.

ESPN athlete ids (for headshots and the fighter page) come from names in the
event files this pipeline already wrote (OUT_DIR/events.json, years/*.json).

Usage: python pipeline/build_rankings.py OUT_DIR
"""
import glob
import json
import os
import re
import sys
import urllib.request
from datetime import datetime, timezone

from build_events import norm_name

UA = "OctagonAlertBot/0.2 (personal project; github.com/mrhaibaoseal-lang/ufc)"
WIKI = "https://en.wikipedia.org/w/api.php?action=parse&page=UFC_rankings&prop=wikitext&format=json&formatversion=2"
ARTICLE = "https://en.wikipedia.org/wiki/UFC_rankings"

DIVISIONS_ZH = {
    "heavyweight": "重量級", "light heavyweight": "輕重量級", "middleweight": "中量級",
    "welterweight": "次中量級", "lightweight": "輕量級", "featherweight": "羽量級",
    "bantamweight": "雛量級", "flyweight": "蠅量級", "strawweight": "草量級",
    "pound-for-pound": "不分量級（P4P）",
}


# 維基用的國家代碼（多半是 IOC／FIFA 代碼，偶爾 ISO alpha-3）→ 旗子 emoji
FLAG2 = {
    "USA": "US", "BRA": "BR", "RUS": "RU", "AUS": "AU", "MEX": "MX", "FRA": "FR", "CHN": "CN", "CAN": "CA",
    "NZL": "NZ", "GEO": "GE", "ARG": "AR", "JPN": "JP", "JAP": "JP", "POR": "PT", "PRT": "PT", "UZB": "UZ",
    "UAE": "AE", "ARE": "AE", "NGA": "NG", "NGR": "NG", "ECU": "EC", "SER": "RS", "SRB": "RS", "ARM": "AM",
    "AZE": "AZ", "MMR": "MM", "MYA": "MM", "PAN": "PA", "KGZ": "KG", "DOM": "DO", "MDA": "MD", "CZE": "CZ",
    "NED": "NL", "NLD": "NL", "TUR": "TR", "LIT": "LT", "LTU": "LT", "ZAF": "ZA", "RSA": "ZA", "GER": "DE",
    "DEU": "DE", "IRL": "IE", "UKR": "UA", "POL": "PL", "MAR": "MA", "IRQ": "IQ", "KAZ": "KZ", "KOR": "KR",
    "PER": "PE", "CHI": "CL", "CHL": "CL", "COL": "CO", "VEN": "VE", "CUB": "CU", "JAM": "JM", "SWE": "SE",
    "NOR": "NO", "DEN": "DK", "DNK": "DK", "FIN": "FI", "ISL": "IS", "ITA": "IT", "ESP": "ES", "SUI": "CH",
    "CHE": "CH", "AUT": "AT", "BEL": "BE", "CRO": "HR", "HRV": "HR", "SLO": "SI", "SVN": "SI", "BIH": "BA",
    "MNE": "ME", "BUL": "BG", "BGR": "BG", "ROU": "RO", "ROM": "RO", "HUN": "HU", "SVK": "SK", "BLR": "BY",
    "TJK": "TJ", "TKM": "TM", "MGL": "MN", "MNG": "MN", "PHI": "PH", "PHL": "PH", "THA": "TH", "VIE": "VN",
    "VNM": "VN", "INA": "ID", "IDN": "ID", "TPE": "TW", "TWN": "TW", "HKG": "HK", "IND": "IN", "PAK": "PK",
    "AFG": "AF", "IRN": "IR", "ISR": "IL", "EGY": "EG", "TUN": "TN", "ALG": "DZ", "DZA": "DZ", "CMR": "CM",
    "COD": "CD", "GHA": "GH", "KEN": "KE", "SEN": "SN", "BAH": "BS", "PUR": "PR", "PRI": "PR", "BOL": "BO",
    "PAR": "PY", "PRY": "PY", "URU": "UY", "URY": "UY", "CRC": "CR", "GUA": "GT", "HON": "HN", "SAL": "SV",
    "NCA": "NI", "TRI": "TT", "SUR": "SR", "GUY": "GY", "SAM": "WS", "TGA": "TO", "FIJ": "FJ", "GRE": "GR",
    "GRC": "GR", "CYP": "CY", "MLT": "MT", "LAT": "LV", "LVA": "LV", "EST": "EE", "ALB": "AL", "MKD": "MK",
    "KOS": "XK", "SYR": "SY", "LBN": "LB", "JOR": "JO", "KSA": "SA", "SAU": "SA", "QAT": "QA", "BHR": "BH",
    "KUW": "KW", "OMA": "OM", "YEM": "YE", "GBR": "GB",
}
SUBDIV = {"ENG": "gbeng", "SCO": "gbsct", "WAL": "gbwls"}


def flag_emoji(code):
    if not code:
        return None
    if code in SUBDIV:
        return "\U0001F3F4" + "".join(chr(0xE0000 + ord(c)) for c in SUBDIV[code]) + "\U000E007F"
    a2 = FLAG2.get(code)
    if not a2:
        print(f"::notice::沒有對照的國家代碼 {code}")
        return None
    return "".join(chr(0x1F1E6 + ord(c) - ord("A")) for c in a2)


def wiki_text():
    req = urllib.request.Request(WIKI, headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.loads(r.read())["parse"]["wikitext"]


def strip_refs(t):
    t = re.sub(r"<ref[^>]*/>", "", t)
    t = re.sub(r"<ref[^>]*>.*?</ref>", "", t, flags=re.S)
    return re.sub(r"<!--.*?-->", "", t, flags=re.S)


def plain(v):
    """wikitext 片段轉純文字：[[a|b]]→b、{{nowrap|x}}→x、拿掉粗斜體與 HTML。"""
    v = re.sub(r"\[\[(?:[^|\]]*\|)?([^\]]*)\]\]", r"\1", v)
    v = re.sub(r"\{\{(?:nowrap|small|color\|[^|}]*)\|([^{}]*)\}\}", r"\1", v)
    v = re.sub(r"\{\{[^{}]*\}\}", "", v)
    v = re.sub(r"<br\s*/?>", " ", v)
    v = re.sub(r"<[^>]+>", "", v)
    v = v.replace("'''", "").replace("''", "").replace("&nbsp;", " ")
    return re.sub(r"\s+", " ", v).strip()


def split_cell(line):
    """'| align=center| 15–2' → (attrs, value)；沒有屬性就 attrs 空白。"""
    body = line[1:]
    m = re.match(r"^([^|\[{]*=[^|\[{]*)\|(?!\|)(.*)$", body)
    if m:
        return m.group(1), m.group(2).strip()
    return "", body.strip()


def parse_rank(head):
    _, v = split_cell(head) if "|" in head[1:] and "{{" not in head.split("|", 1)[0] else ("", head[1:].strip())
    # 「! style="background:gold"|{{Tooltip|C|Champion}}」
    raw = head
    if re.search(r"Interim", raw, re.I):
        return "IC"
    if re.search(r"\{\{Tooltip\|C\|", raw) or re.search(r"Champion", raw):
        return "C"
    m = re.search(r"(\d+)\s*(?:\(T\))?\s*$", plain(v) or plain(raw))
    if m:
        return m.group(1) + ("T" if "(T)" in raw else "")
    m = re.search(r"!\s*(?:[^|]*\|)?\s*(\d+)", raw)
    return m.group(1) if m else None


def move_of(v):
    if "steady" in v:
        return 0
    if "new entry" in v.lower() or "new" == plain(v).lower():
        return "new"
    m = re.search(r"\{\{fluc\|(-?\d+)\}\}", v)
    if m:
        return int(m.group(1))
    m = re.search(r"\{\{(increase|decrease)\}\}\s*(\d+)", v, re.I)
    if m:
        return int(m.group(2)) * (1 if m.group(1).lower() == "increase" else -1)
    return None


def parse_table(section):
    rows = []
    start = section.find("{|")
    end = section.find("\n|}", start)
    if start < 0:
        return rows
    table = section[start:end if end > 0 else None]
    for chunk in re.split(r"\n\|-[^\n]*", table)[1:]:
        lines = [l for l in chunk.strip("\n").split("\n")]
        head = next((l for l in lines if l.startswith("!")), None)
        if not head:
            continue
        rank = parse_rank(head)
        if not rank:
            continue
        cells = []
        for l in lines:
            if not l.startswith("|") or l.startswith("|}"):
                continue
            attrs, v = split_cell(l)
            span = re.search(r"colspan\s*=\s*\"?(\d+)", attrs)
            cells.append(v)
            for _ in range(int(span.group(1)) - 1 if span else 0):
                cells.append(v)
        if len(cells) < 3:
            continue
        flag = re.search(r"\{\{flag(?:icon|athlete)?\|([A-Z]{3})", cells[0])
        name = plain(cells[1])
        if not name:
            continue
        r = {
            "rank": rank,
            "name": name,
            "country": flag.group(1) if flag else None,
            "flag": flag_emoji(flag.group(1)) if flag else None,
            "record": plain(cells[2]).replace("–", "-") if len(cells) > 2 else None,
            "move": move_of(cells[3]) if len(cells) > 3 else None,
        }
        if len(cells) > 4:
            streak = re.match(r"\d+", plain(cells[4]))
            r["streak"] = int(streak.group(0)) if streak else None
            d = re.search(r"\((\d+) def\)", plain(cells[4]))
            if d:
                r["defenses"] = int(d.group(1))
        if len(cells) > 7:
            r["last"] = {"result": plain(cells[5]) or None, "event": plain(cells[6]) or None, "opponent": plain(cells[7]) or None}
        if len(cells) > 10:
            ev, opp = plain(cells[9]), plain(cells[10])
            if ev and ev.upper() not in ("TBD", "TBA", "TO BE DETERMINED"):
                r["next"] = {"event": ev, "opponent": opp if opp and opp != ev else None}
        rows.append(r)
    return rows


def division_key(title):
    t = title.lower().replace("women's ", "").replace("men's ", "").strip()
    return t


def build(wt):
    wt = strip_refs(wt)
    released = re.search(r"Rankings released on ([A-Z][a-z]+ \d{1,2}, \d{4})(?:, after \[\[(?:[^|\]]*\|)?([^\]]*)\]\])?", wt)
    groups = []
    for g in re.finditer(r"^==\s*([^=].*?)\s*==\s*$", wt, re.M):
        groups.append((g.start(), g.group(1)))
    groups.append((len(wt), "END"))
    divisions = []
    for (gs, gname), (ge, _) in zip(groups, groups[1:]):
        low = gname.lower()
        if "rankings" not in low:
            continue
        women = low.startswith("women")
        media = "media" in low
        body = wt[gs:ge]
        subs = list(re.finditer(r"^===\s*(.*?)\s*===\s*$", body, re.M))
        for i, s in enumerate(subs):
            title = s.group(1)
            key = division_key(title)
            if media and key != "pound-for-pound":
                continue  # 量級排名用官方 Meta 版本；媒體版只取 P4P
            sec = body[s.end(): subs[i + 1].start() if i + 1 < len(subs) else len(body)]
            fighters = parse_table(sec)
            if key == "pound-for-pound":
                # P4P 表的欄位不同（量級、量級內名次），不取上一場／下一場
                for f in fighters:
                    note = (f.get("last") or {}).get("event")
                    for k in ("last", "next", "streak", "defenses", "move"):
                        f.pop(k, None)
                    f["note"] = note
            if not fighters:
                print(f"::warning::{gname} / {title} 沒解析到選手")
                continue
            note = re.search(r"Rankings released on ([A-Z][a-z]+ \d{1,2}, \d{4})", sec)
            limit = re.search(r"Weight limit:\s*([^<\n]*)", sec)
            divisions.append({
                "key": ("w-" if women else "m-") + key.replace(" ", "-"),
                "name": title,
                "nameZh": ("女子" if women else "") + DIVISIONS_ZH.get(key, title),
                "women": women,
                "p4p": key == "pound-for-pound",
                "source": "媒體評審" if media else "Meta UFC Rankings",
                "weightLimit": plain(limit.group(1)) if limit else None,
                "released": plain(note.group(1)) if note else None,
                "fighters": fighters,
            })
    return divisions, released


def espn_ids(out_dir):
    ids = {}
    paths = sorted(glob.glob(os.path.join(out_dir, "years", "*.json")))
    paths = [p for p in paths if re.search(r"\d{4}\.json$", p)][-5:] + [os.path.join(out_dir, "events.json")]
    for p in paths:  # 新的檔案後讀，覆蓋舊的
        try:
            with open(p, encoding="utf-8") as f:
                evs = json.load(f).get("events", [])
        except (OSError, ValueError):
            continue
        for ev in evs:
            for b in ev.get("bouts", []):
                for side in ("red", "blue"):
                    a = b.get(side) or {}
                    if a.get("id") and a.get("name"):
                        ids[norm_name(a["name"])] = a["id"]
    return ids


def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else "out"
    path = os.path.join(out_dir, "rankings.json")
    try:
        divisions, released = build(wiki_text())
    except Exception as e:
        print(f"::warning::排名抓取失敗，保留舊檔：{e}")
        return
    if len(divisions) < 8:
        print(f"::warning::只解析到 {len(divisions)} 個量級，可能維基改版了，保留舊檔")
        return
    ids = espn_ids(out_dir)
    matched = total = 0
    for d in divisions:
        for f in d["fighters"]:
            total += 1
            f["id"] = ids.get(norm_name(f["name"]))
            matched += f["id"] is not None
    doc = {
        "schemaVersion": 1,
        "generatedAt": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "source": "Wikipedia：UFC rankings（CC BY-SA）",
        "sourceUrl": ARTICLE,
        "released": released.group(1) if released else None,
        "releasedAfter": released.group(2) if released and released.group(2) else None,
        "divisions": divisions,
    }
    with open(path, "w", encoding="utf-8") as f:
        json.dump(doc, f, ensure_ascii=False, separators=(",", ":"))
    print("### rankings.json")
    print(f"{len(divisions)} 個排名表、{total} 位選手，對到 ESPN id {matched} 位；公布日 {doc['released']}（{doc['releasedAfter']} 後）")
    for d in divisions:
        top = d["fighters"][0]
        print(f"- {d['nameZh']}：{len(d['fighters'])} 人，{top['rank']} {top['name']} {top.get('record')}")


if __name__ == "__main__":
    main()
