# 交接文件（UFC 賽事提醒 App）

規劃文件：https://claude.ai/artifact/LzKpHASYyBoLS2B2BxmbWr

## 目前進度：P0 地基＋緯來觀看連動（v0.5.0～0.5.1）

| 項目 | 位置 | 說明 |
| --- | --- | --- |
| 資料管線 | `pipeline/build_events.py`、`.github/workflows/data.yml` | ESPN scoreboard 抓下一場戰卡，The Odds API（secret `ODDS_API_KEY`）補 moneyline，輸出 `events.json` 推到 `data` 分支 |
| 資料網址 | `https://raw.githubusercontent.com/mrhaibaoseal-lang/ufc/data/events.json` | App 讀這個；GitHub Pages 尚未開（要的話在 repo 設定 → Pages 選 `data` 分支，再改 App 網址） |
| 排程 | `data.yml` | 平常每 6 小時；比賽日（UTC 週六 22 點～週日 8 點）每 30 分。排程只在 main 上跑 |
| iOS App | `ios/`（XcodeGen `project.yml`） | SwiftUI、iOS 17+，名稱暫定 Octagon Alert，Bundle ID `app.calcite3909.scorpio3556` |
| 打包發佈 | `.github/workflows/ios.yml` | macOS runner 打未簽名 IPA → `mrhaibaoseal-lang/feather-source@main` 發 Release；CFBundleVersion = run_number |
| 來源探測 | `pipeline/probe/`、`probe-sources.yml` | 上一階段的來源實測工具 |

## events.json 結構（schemaVersion 1）

`events[]`：`id, name, startAt（早場）, mainCardAt（主卡）, status(pre/in/post), venue, posterUrl, thumbUrl, bouts[]`
`bouts[]`：`order（1 = 主賽）, segment(main/prelims/early_prelims), weightClass, rounds, titleFight, scheduledAt, status, red/blue{id,name,record,country,headshotUrl}, winner(red/blue/null), round, clock, result{method(KO/TKO/Submission/Decision/DQ/Draw/No Contest),round,time,scores[紅-藍]}, odds{red,blue,books,updatedAt}`
時間一律 UTC，App 換成台灣時間。卡別是用各場開打時間分組推出來的（最晚 = 主卡）。

## App 現在會做的事

- 讀 events.json（離線用快取），顯示下一場賽事倒數、主卡／副卡／早場戰卡、賠率與去抽水勝率。
- 即時戰況：每次開 App（含回到前景）都直接讀 ESPN scoreboard 一次；比賽時段（早場前 15 分～主卡後 6 小時，或有場次 in）App 開著時每 60 秒更新，顯示 LIVE 場次與回合、已結束場次的方式／回合／裁判分數（`LiveService.swift`）。背景不即時（側載沒有推播）。
- 動態島／鎖定畫面即時動態（`App/LiveActivityManager.swift`、`Widget/FightLiveActivity.swift`）：比賽時段 App 開著時自動開啟，顯示正在打的場次、回合（R2/3）、本地跑的回合倒數（用 ESPN 本回合已打時間估）、上一場結果；全部打完 1 小時後收起。沒有推播，App 關著不更新。
- 桌面小工具（`Widget/NextEventWidget.swift`）：小／中尺寸，下一場倒數、主賽對戰、台灣時間。小工具自己抓 events.json，不靠 App Group。
- 共用程式碼在 `ios/Shared/`（模型、解碼、台灣時間、即時動態資料）。
- 圖片（`App/RemoteImage.swift`）：選手大頭照用 ESPN 固定路徑 `a.espncdn.com/i/headshots/mma/players/full/{id}.png`，缺圖（404）顯示姓名縮寫；賽事海報／縮圖來自 TheSportsDB（測試金鑰 123，用日期 ±1 天對應）。圖片快取在 Caches/images，離線可看。
- 右上鈴鐺：要通知權限、10 秒後測試通知、排「賽前 1 天」「主卡前 30 分」兩則 Time Sensitive 本地通知。

## 緯來觀看連動（v0.5.0～0.5.1）

- 使用者有付費訂閱緯來：Twitch 頻道 `vlsportofficial1`、緯來電視網 App（App Store id6756598143）。
- v0.5.2：還沒開播時縮圖是專屬畫面（宣傳圖模糊壓暗＋「尚未開播」＋開打倒數；轉播時段內改「等待直播訊號」），直播中才換成 Twitch 截圖並加紅框，賽後是「觀看回放」畫面。
- v0.5.1：轉播卡改成 YouTube 首頁式（大 16:9 縮圖＋頻道圓頭像＋標題），整張可點。縮圖：在播時用 Twitch 公開預覽圖 `static-cdn.jtvnw.net/previews-ttv/live_user_vlsportofficial1-640x360.jpg`（沒在播會轉址到 404_preview，用這點判斷「直播中」，不需金鑰，每 60 秒重查）；沒在播用賽事宣傳圖。賽程轉播時段顯示「轉播時段」。使用者手機註冊 Twitch 開發者應用失敗，金鑰暫不設，Helix 程式保留為可選。
- 賽事頁倒數卡下方「緯來體育 轉播」卡（`App/Videoland.swift` 的 `WatchCard`）：（v0.5.0 原始版本，下面幾點仍適用）
  - 賽前／比賽中：「在 Twitch 看緯來」→ `twitch://stream/vlsportofficial1`，沒裝 Twitch 就開網頁；twitch.json 說直播中（45 分內的資料）顯示紅色「直播中」和直播標題。
  - 賽後：「在 Twitch 看回放」→ 找早場前 3 小時～主卡後 10 小時建立的影片（優先 archive），`twitch://video/{id}`；找不到就開頻道影片頁。
  - 「緯來電視網 App」：查不到公開 URL scheme，開 App Store 頁（已安裝會顯示「打開」），失敗開 sport.videoland.com.tw。
- 通知（`NotificationScheduler`）：賽前 1 天、主卡前 30 分、早場開打、主卡開打；後三則 userInfo 帶 `openURL`，`AppDelegate`（在 Videoland.swift）點通知直接開 Twitch。App 在前景也會跳通知。
- 直播偵測：`pipeline/build_twitch.py` 用 Twitch Helix（client credentials）查 streams 與 videos，寫 `data` 分支的 `twitch.json`；金鑰只在 GitHub Secrets `TWITCH_CLIENT_ID`、`TWITCH_CLIENT_SECRET`，沒設就略過（App 按鈕照常可用，只是沒有「直播中」與精準回放）。跟 events.json 同一個排程（data.yml）。
- 注意：排程只在 main 上跑，PR 還沒合併前只有 push 分支或手動 Run workflow 才會更新資料。

## 下一步（P1）

賽事列表與過去賽果、選手頁、收藏選手／比賽、可自訂提醒、Widget、行事曆、SwiftData 快取。
