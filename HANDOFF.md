# 交接文件（UFC 賽事提醒 App）

規劃文件：https://claude.ai/artifact/LzKpHASYyBoLS2B2BxmbWr

## 目前進度：P0 地基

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

## 下一步（P1）

賽事列表與過去賽果、選手頁、收藏選手／比賽、可自訂提醒、Widget、行事曆、SwiftData 快取。
