"""Probe Wikipedia rankings layout and GitHub Models."""
import json, os, re, subprocess, urllib.request

UA = "OctagonAlertBot/0.1 (personal project; github.com/mrhaibaoseal-lang/ufc)"
req = urllib.request.Request("https://en.wikipedia.org/w/api.php?action=parse&page=UFC_rankings&prop=wikitext&format=json&formatversion=2", headers={"User-Agent": UA})
wt = json.loads(urllib.request.urlopen(req, timeout=60).read())["parse"]["wikitext"]
for m in re.finditer(r"^(=+)\s*(.*?)\s*=+\s*$", wt, re.M):
    print("H", m.group(1), m.group(2))
i = wt.find("Women's Meta")
print(wt[i:i+1500] if i >= 0 else "no women's meta")
i = wt.find("=== Lightweight ===")
print(wt[i:i+5000])

tok = os.environ["GITHUB_TOKEN"]
body = json.dumps({"model": "openai/gpt-4o-mini", "messages": [{"role": "user", "content": "Translate to Traditional Chinese (Taiwan): Jon Jones retires"}]})
for url in ["https://models.github.ai/inference/chat/completions", "https://models.inference.ai.azure.com/chat/completions"]:
    print("=" * 80, url)
    print(subprocess.run(["curl", "-sS", "-i", "-X", "POST", url, "-H", "Accept: application/vnd.github+json",
        "-H", f"Authorization: Bearer {tok}", "-H", "X-GitHub-Api-Version: 2022-11-28", "-H", "Content-Type: application/json",
        "-d", body], capture_output=True, text=True).stdout[:2000])
