"""Probe ESPN rankings structure and GitHub Models."""
import json, os, urllib.error, urllib.request

UA = "Mozilla/5.0 (compatible; OctagonAlertBot/0.1; +https://github.com/mrhaibaoseal-lang/ufc)"

def get(url, headers=None, data=None):
    h = {"User-Agent": UA}; h.update(headers or {})
    req = urllib.request.Request(url, headers=h, data=data, method="POST" if data else "GET")
    with urllib.request.urlopen(req, timeout=60) as r:
        print("URL", r.geturl(), r.status, r.headers.get("content-type"))
        return r.read()

d = json.loads(get("https://site.api.espn.com/apis/site/v2/sports/mma/ufc/rankings"))
print("KEYS", list(d.keys()))
rk = d.get("rankings") or []
print("rankings", len(rk))
for r in rk:
    ranks = r.get("ranks") or []
    print("RANKING", {k: v for k, v in r.items() if k not in ("ranks",)} if len(json.dumps({k: v for k, v in r.items() if k != "ranks"})) < 600 else list(r.keys()), "ranks", len(ranks))
if rk:
    print(json.dumps(rk[2], ensure_ascii=False)[:4000])

for model in ["openai/gpt-4o-mini", "openai/gpt-4.1-mini"]:
    tok = os.environ.get("GITHUB_TOKEN", "")
    body = json.dumps({"model": model, "messages": [
        {"role": "system", "content": "把 UFC 新聞標題翻成台灣繁體中文，只回譯文。"},
        {"role": "user", "content": "Jon Jones vacates heavyweight title, retires from MMA"}]}).encode()
    try:
        print(model, get("https://models.github.ai/inference/chat/completions",
            headers={"Authorization": f"Bearer {tok}", "Content-Type": "application/json", "Accept": "application/json",
                     "X-GitHub-Api-Version": "2022-11-28"}, data=body)[:1500])
    except urllib.error.HTTPError as e:
        print(model, "HTTP", e.code, e.read()[:500])
