"""Build twitch.json: is 緯來 (Twitch vlsportofficial1) live, and its latest videos.

Uses the Twitch Helix API with an app access token (client credentials).
Needs env TWITCH_CLIENT_ID and TWITCH_CLIENT_SECRET (GitHub repo secrets);
the keys never go into the app. Without them, or if Twitch fails, nothing
is written and the previous twitch.json stays.

Usage: python pipeline/build_twitch.py OUT_DIR
"""
import json
import os
import sys
import urllib.parse
import urllib.request
from datetime import datetime, timezone

CHANNEL = "vlsportofficial1"
TIMEOUT = 20


def http_json(url, data=None, headers=None):
    req = urllib.request.Request(url, data=data, headers=headers or {})
    with urllib.request.urlopen(req, timeout=TIMEOUT) as r:
        return json.load(r)


def token(client_id, secret):
    body = urllib.parse.urlencode({
        "client_id": client_id,
        "client_secret": secret,
        "grant_type": "client_credentials",
    }).encode()
    return http_json("https://id.twitch.tv/oauth2/token", data=body)["access_token"]


def helix(path, params, client_id, access):
    url = "https://api.twitch.tv/helix/" + path + "?" + urllib.parse.urlencode(params)
    return http_json(url, headers={"Client-Id": client_id, "Authorization": "Bearer " + access})["data"]


def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else "out"
    client_id = os.environ.get("TWITCH_CLIENT_ID", "").strip()
    secret = os.environ.get("TWITCH_CLIENT_SECRET", "").strip()
    if not client_id or not secret:
        print("::warning::沒有設定 TWITCH_CLIENT_ID / TWITCH_CLIENT_SECRET，略過緯來直播偵測")
        return
    try:
        access = token(client_id, secret)
        users = helix("users", {"login": CHANNEL}, client_id, access)
        if not users:
            print(f"::error::Twitch 找不到頻道 {CHANNEL}")
            return
        user = users[0]
        streams = helix("streams", {"user_id": user["id"]}, client_id, access)
        videos = helix("videos", {"user_id": user["id"], "first": 20, "sort": "time"}, client_id, access)
    except Exception as e:  # noqa: BLE001 — keep last good file on any failure
        print(f"::error::Twitch API 失敗，保留上一版 twitch.json：{e}")
        return

    s = streams[0] if streams else None
    data = {
        "schemaVersion": 1,
        "generatedAt": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "channel": CHANNEL,
        "displayName": user.get("display_name") or CHANNEL,
        "live": s is not None,
        "stream": None if s is None else {
            "title": s.get("title"),
            "gameName": s.get("game_name"),
            "startedAt": s.get("started_at"),
            "viewerCount": s.get("viewer_count"),
        },
        "videos": [
            {
                "id": v["id"],
                "title": v.get("title"),
                "type": v.get("type"),          # archive（直播存檔）/ highlight / upload
                "createdAt": v.get("created_at"),
                "duration": v.get("duration"),
                "url": v.get("url"),
            }
            for v in videos
        ],
    }
    os.makedirs(out_dir, exist_ok=True)
    with open(os.path.join(out_dir, "twitch.json"), "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=1)
    state = "直播中：" + (s.get("title") or "") if s else "沒有直播"
    print(f"緯來 Twitch（{CHANNEL}）{state}；影片 {len(videos)} 部")


if __name__ == "__main__":
    main()
