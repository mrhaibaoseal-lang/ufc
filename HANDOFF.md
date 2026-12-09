# 交接文件（UFC 賽事提醒 App）

規劃文件：https://claude.ai/artifact/LzKpHASYyBoLS2B2BxmbWr
介面改版規劃：https://claude.ai/artifact/UzwALfwmfCMotsJb17d2DU
v0.9 改版計畫（海報、轉播列、賽程頭像）：https://claude.ai/artifact/Vh4gGZjR4DkFPMNvmV7EFF

## 目前進度（最新 v0.20.0 首次導覽與載入骨架）：P0 地基＋緯來觀看連動（v0.5.x）＋選手頁／收藏／賽事列表（v0.6.0）＋行事曆／離線／新聞／排名（v0.7.0）＋介面改版與搜尋（v0.8.x）

| 項目 | 位置 | 說明 |
| --- | --- | --- |
| 資料管線 | `pipeline/build_events.py`、`.github/workflows/data.yml` | ESPN scoreboard 抓下一場戰卡，The Odds API（secret `ODDS_API_KEY`）補 moneyline，輸出 `events.json` 推到 `data` 分支 |
| 資料網址 | `https://raw.githubusercontent.com/mrhaibaoseal-lang/ufc/data/events.json` | App 讀這個；GitHub Pages 尚未開（要的話在 repo 設定 → Pages 選 `data` 分支，再改 App 網址） |
| 排程 | `data.yml` | 平常每 6 小時；比賽日（UTC 週六 22 點～週日 8 點）每 30 分。排程只在 main 上跑 |
| iOS App | `ios/`（XcodeGen `project.yml`） | SwiftUI、iOS 26+（v0.8 起），名稱 UFC FightCard（2026-12-07 定案；內部 target/PRODUCT_NAME 仍為 OctagonAlert，Bundle ID 不動），Bundle ID `app.calcite3909.scorpio3556.ufc`（2026-12-09 改，避免和「起床」App 同 ID 互相覆蓋；Widget 為 `.ufc.widget`；改 ID 後舊版 App 資料不沿用） |
| 打包發佈 | `.github/workflows/ios.yml` | `macos-26` runner（Xcode 26.x） 打未簽名 IPA → `mrhaibaoseal-lang/feather-source@main` 發 Release；CFBundleVersion = run_number |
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

## 選手頁、收藏選手、賽事列表（v0.6.0）

- App 底部三個分頁：下一場（原首頁）、賽事（列表）、收藏。
- 選手頁（`App/FighterView.swift`、資料 `App/AthleteService.swift`）：App 直接讀 ESPN，不經 pipeline。
  - 個人資料：`site.web.api.espn.com/apis/common/v3/sports/mma/athletes/{id}`（戰績、KO／降服勝敗、身高、體重、臂展、年齡、架式、風格、團隊、國旗）。
  - 戰史：`sports.core.api.espn.com/v2/sports/mma/athletes/{id}/eventlog?limit=200`（新到舊，含未打的下一場），每場再抓 competition（日期、量級、勝方、對手 id）、status（方式、回合、時間）、對手 athlete、event（賽事名）。先抓 6 場（近 5 場＋下一場），「載入更多」每次 10 場。core 的 $ref 是 http://，要換 https（ATS）。
  - 快取：Caches/athletes/{id}.json，6 小時內不重抓，下拉強制更新；已打完的場次沿用快取。
  - 沒有單次就能拿完整戰史的端點（試過 fightlog／fighthistory／gamelog 等都 404）；UFCStats 被擋不用。
- 從戰卡點選手（首頁倒數卡大頭照、每場兩邊）進選手頁；戰史裡點對手也能進對手的選手頁。
- 收藏（`App/Favorites.swift`）：UserDefaults `favoriteFighters.v1`，選手頁右上星星切換；收藏分頁顯示戰績與下一場，左滑取消。戰卡上收藏的選手名字旁有星星、頭像框變金色。
- 收藏選手出賽提醒（`NotificationScheduler.scheduleFavoriteAlerts`）：所有已公布賽事中，收藏選手所在卡別開打前 15 分鐘，id `fav-{boutId}`，最多 20 則；收藏、events.json、年份檔有變就整批重排（`OctagonAlertApp.rescheduleFavorites`）。
- 賽事列表（`App/EventList.swift`）：「即將到來」＝今年＋明年未結束賽事；「過去賽事」依年份（右上選年份，2010 起）。點進去是完整戰卡（勝方、方式、回合、裁判分數），已結束的賽事有緯來 Twitch 回放卡。下一場用 events.json 版本（有賠率、即時戰況）。
- 年份資料（`pipeline/build_history.py`，data.yml 每次排程跑）：ESPN `scoreboard?dates=YYYY` 一次回整年全部賽事＋完整戰卡，寫 data 分支 `years/YYYY.json`（跟 events.json 同結構）與 `years/index.json`。去年、今年、明年每次重建；更早的年份寫一次就保留（`FORMAT` 加 1 會全部重建）。舊賽事 ESPN 沒寫方式，有裁判分數就當判定，其他只有回合與時間。
- 年份檔沒有海報（TheSportsDB 免費金鑰只給最近幾場），列表用主賽兩位選手頭像。

## 加入行事曆、離線快取、新聞、排名（v0.7.0）

- 底部五個分頁：下一場、賽事、新聞、排名、收藏。
- 加入行事曆（`App/CalendarExport.swift`）：倒數卡上「加入行事曆」選單（只在賽前顯示），可選主卡／副卡／早場／整場，各段時間取該卡別最早一場的 scheduledAt，結束時間 = 下一段開始，主卡抓 3 小時。用系統 `EKEventEditViewController`（iOS 17 起不需要行事曆權限，按「加入」才寫入），時區 Asia/Taipei、開打前 30 分提醒、備註列出對戰與緯來 Twitch 網址。Info.plist 仍放了行事曆用途說明以防萬一。
- 離線快取（`App/LocalStore.swift`）：events.json、twitch.json、years/*.json、news.json、rankings.json、新聞翻譯都存 Application Support/data（Caches 會被系統清掉）；讀不到就退回舊版 Caches 的檔案。沒網路時首頁／新聞／排名頂端顯示金色「離線中，顯示 X 下載的資料」，倒數照常跑。選手頁快取仍在 Caches/athletes。
- 新聞（`pipeline/build_news.py` → data 分支 `news.json`；App `App/NewsView.swift`）：MMA Fighting、Sherdog、MMA Mania、Bloody Elbow、MMA News、Cageside Press 六個 RSS／Atom，留 7 天、最多 160 篇，網址與標題相似度（>0.86）去重（重複的記在 alsoIn），拳擊／摔角分類濾掉。來源抓失敗時沿用上次的文章。App：全部／收藏選手篩選（標題＋摘要比對收藏選手全名或 4 字以上的姓）、左上選來源、點開用 App 內 Safari 看原文。
- 新聞中文：GitHub Models 已在 2026/7/30 停用，所以改用 iPhone 內建翻譯（Translation 框架，iOS 18 起，免費；第一次會跳下載語言）。翻過的存 `news-zh.json` 不重翻；右上「中／EN」切換。iOS 17 顯示原文。
- 排名（`pipeline/build_rankings.py` → `rankings.json`；App `App/RankingsView.swift`）：ESPN 排名端點多年沒更新（冠軍還是 Ngannou），改用英文維基「UFC rankings」wikitext。2026/6 起官方是 Meta 數學模型排名（各量級，沒有 P4P）；P4P 取維基上媒體評審版本。每人有名次、國旗 emoji、戰績、名次變動、連勝、衛冕、上一場、下一場。ESPN 選手 id 用最近 5 年年份檔＋events.json 的姓名對（實測 205 人對到 201），有 id 的可點進選手頁。維基解析出少於 8 個量級就保留舊檔。
- data.yml 新增 Build news.json、Build rankings.json 兩步，跟原本排程一起跑。

## 介面改版（v0.8.0～0.8.3）

使用者決定：五分頁（焦點、賽程、新聞、排名、我的，收藏併入我的）、最低 iOS 26、賠率只在對戰詳情（戰卡只留勝率條）、主卡／副卡／早場用切換、選手名維持英文、固定深色、新增搜尋（選手＋賽事）。

- 設計系統：`Shared/Theme.swift`（背景 #0B0B0D、卡片 #16161A／#202026、品牌紅 #E10600 只給直播與主要按鈕、紅方 #FF5A5F、藍方 #4C8DFF、金 #D4AF37 給冠軍／收藏／勝方、勝場綠；文字 ink2 64%、ink3 42%；`Space` 間距與圓角）。量級中文 `WeightClassName.zh`（Models.swift）。
- 共用元件 `App/Components.swift`：StatusPill、LiveDot、SectionHeader、WinProbabilityBar、`.octCard()`、`.octScreen()`（深色底＋右上搜尋鈕）、PillButtonStyle。
- 分頁殼 `App/ContentView.swift`：iOS 26 `Tab` API、`.tabBarMinimizeBehavior(.onScrollDown)`；每個分頁 `.liveBar()`（有場次在打時底部浮一條玻璃 LIVE 小條，點了開 Twitch）。沒用 `tabViewBottomAccessory`（iOS 26 條件顯示有 bug）。
- 導覽目的地統一用 `.octDestinations()`（FocusView.swift）：Fighter、Bout、FightEvent、SearchIndex.EventEntry。`Bout` 以 id 做 Hashable。
- 焦點 `App/FocusView.swift`：`EventPage`（焦點與賽程點進去共用）。賽前：`EventHeroCard`（海報當模糊底色、右上看大圖、天／時／分倒數、1 小時內分／秒、提醒我＋加入行事曆）→ `WatchBar` 一行 → `BoutCardSection` 分段切換。比賽時段：大縮圖 `WatchCard` → `LiveNowCard` → `RecentResults` → 分段戰卡。`BoutRow` 整列點進 `BoutDetailView`。
- 對戰詳情 `App/BoutDetailView.swift`：兩位選手（點頭像進選手頁）、勝率條＋賠率、選手比較（戰績、年齡、身高、臂展、架式、KO／降服勝、國家、近 5 場），用 AthleteService 快取。
- 選手頁 `App/FighterView.swift`：大頭照＋英文全名＋戰績，排名與連勝膠囊；「概覽」三欄數據格、近 5 場、下一場（點進對戰詳情）、選手資料；「戰史」完整列表＋載入更多。
- 賽程 `App/EventList.swift`：依月份分組、左邊大日期、右側倒數天數膠囊、收藏選手出賽標星、左滑「提醒我」；即將到來改用 `upcomingMerged`（下一場用 events.json 版本）。
- 我的 `App/MeView.swift`：收藏選手（下一場）、通知（開啟並排提醒、測試通知）、關於資料（各資料來源更新時間、版本）。原本首頁右上鈴鐺移到這裡。
- 搜尋 `App/SearchView.swift`：任何分頁右上放大鏡開（sheet）。資料 `pipeline/build_search.py` → data 分支 `search.json`（約 530 KB：2,750 位選手的 id／名字／最新戰績／國家／量級／最後出賽／排名，777 場賽事的名字／日期／主賽），data.yml 排程一起跑。不分大小寫與重音、可多字；範圍「全部／選手／賽事」、最近搜尋、沒打字時列收藏與即將到來。點賽事用 `EventLoaderView` 載入那一年的年份檔。
- 小工具、動態島：換成新配色（紅藍方用柔和色、倒數用壓縮粗體白字）。

## 首次導覽與載入骨架（v0.20.0）

- `App/Onboarding.swift`：首次啟動全螢幕導覽（4 頁功能介紹＋通知權限頁，可略過），完成旗標 `@AppStorage("onboardingDone.v1")`；「我的」關於資料有「重看新手導覽」。
- `App/Skeleton.swift`：`.shimmer()` 流光、`SkeletonRow/SkeletonList/FocusSkeleton`；焦點、賽程、新聞、排名載入中改用骨架取代轉圈。深淺色主題使用者說不做。

## 下一步

### v0.9 改版（2026-12-07 使用者已確認，轉播選方案 A）

使用者說的「海豹」＝「海報」。計畫頁見上方連結，分三步：

- v0.9.0 焦點（`FocusView.swift`）【已實作，PR 待合併；雲端沒有 swiftc，尚未編譯，請看 Actions 結果】：
  - `EventHeroCard`：海報不再當模糊 35% 底色，改成卡片頂端 16:9 清楚橫幅（thumbUrl 優先），下緣約 45% 漸層融進卡片，賽事名壓在圖底；點橫幅開 `PosterViewer`；刪掉右上 `photo` 按鈕。沒海報時用主賽兩位頭像左右對切＋紅藍漸層。
  - 轉播方案 A：賽前／賽後把 `WatchBar` 換成 YouTube 側欄式一列（左 16:9 小縮圖約 116pt：紫色緯來底＋「尚未開播」＋倒數，賽後「回放」；右標題、緯來體育 · Twitch、開播時間；⋯ 選單放「改用緯來電視網 App」）。小縮圖不用海報，避免跟橫幅重複。比賽時段維持現行 16:9 大 `WatchCard` 排第一。
- v0.9.1 賽程【已實作，PR 待合併；雲端沒有 swiftc，尚未編譯，請看 Actions 結果。已做：`MainEventAvatars`（賽程列右側重疊頭像、勝方金框、敗方灰階、未公布「?」）、`Headshot` 缺圖縮寫＋漸層／剪影、`CountryFlag`（events.json 只有國家名，轉國旗 emoji；沒有 flagUrl）、`BoutRow` 缺圖加國旗徽章。未做：下一場海報精選卡、收藏選手換頭像、缺圖率量測】：每列右側主賽紅藍兩位重疊圓頭像 34pt（收藏金框），倒數膠囊在最右；賽後勝方金框在前、敗方灰階；戰卡未公布顯示「?」；「即將到來」置頂下一場海報精選卡。`Headshot` 缺圖改縮寫＋紅藍深色漸層底＋右下國旗徽章（`flagUrl` 已在資料裡）；`BoutRow` 頭像也加國旗。可選：收藏選手出賽時頭像換成收藏選手。
- v0.9.2 快取【已實作，PR 待合併；雲端沒有 swiftc，尚未編譯，請看 Actions 結果】：
  - `pipeline/build_headshots.py`（`data.yml` 新增一步）：對 events.json＋years/*.json 內的選手 id 做 ESPN 頭像 HEAD 檢查，寫 data 分支 `headshots.json`（`ok` 清單、`missing` {id: 檢查日}）。只查新選手，missing 超過 30 天重查，每次最多 1500 位。**缺圖率會印在該次 Actions 的 Step Summary**（第一次跑完看一下）。
  - `RemoteImage.swift`：`HeadshotIndex`（讀 headshots.json、存 Application Support，missing 的選手不發請求直接顯示縮寫）；`ImageCache` 記憶體依顯示尺寸 ImageIO 縮圖（`RemoteImage.targetSize`，`Headshot` 已傳入）、同網址下載合併、404 失敗清單存 Caches/image-failed.json 7 天、磁碟超過 150 MB 啟動後刪最舊的到 80%、`prefetch`。
  - `OctagonAlertApp`：啟動後更新頭像索引，再預抓「即將到來」前 20 場主賽的兩位頭像。
  - 評估後沒做：下一場海報精選卡（焦點分頁已有 `EventHeroCard`，賽程再放一張重複）、收藏選手出賽時換頭像（要改 `MainEventAvatars` 判斷與排序，價值小）；之後想做再開。

### v0.10.0 收藏單場與自訂提醒時間【已實作，PR 待合併；雲端沒有 swiftc，尚未編譯，請看 Actions 結果】

- `App/Reminders.swift`：`ReminderPrefs`（UserDefaults `reminderPrefs.v1`：賽事提醒、主卡前、早場／主卡開打當下開關、收藏選手前、收藏單場前；0 = 關）、`FavoriteBoutsStore`（`favoriteBouts.v1`）、`BoutStarButton`（鈴鐺）。
- 戰卡列（`BoutRow`）與對戰詳情右上有鈴鐺，收藏後開打前 N 分鐘本地通知（id `bout-{boutId}`，最多 20 則）；已收藏單場的選手提醒不重複發。
- 「我的」新增「收藏單場」與「提醒時間」區；改設定自動重排（`OctagonAlertApp.rescheduleAll`）。
- 行事曆 v0.7.0 已做過。Widget 加收藏選手沒做：小工具不靠 App Group，要先改共用儲存，之後再開。

### v0.11.0 預言家（猜勝負）【已實作，PR 待合併】

- 全部在 `App/Picks.swift`，存 UserDefaults `picks.v1`（以 boutId 為 key），不需要帳號。
- 計分 `PickScoring`：猜中勝方 +10；押冷門加 美式賠率/10（+250 → +25，最多 +30，賠率是最後一次選擇時的快照）；勝法（KO/TKO、降服、判定）也中 +5；KO／降服再猜中回合 +5。平手、無效比賽不計；賽事已過 3 天戰卡裡找不到該場（取消、換人）作廢。
- 開打前（status pre 且 scheduledAt 未到）都能改，之後鎖定。
- 入口：戰卡分段上方 `PredictEntry`（已預測 X/Y 場）→ `PredictCardView` 整張戰卡快速押；對戰詳情 `PredictCard` 加碼勝法／回合；戰卡列 `PickBadge`（紅／藍、結算後 +分或 ✗）。
- 結算：`OctagonAlertApp.gradePicks()` 在 events.json 更新、即時戰況更新、年份檔載入時跑；跨年的待結算預測會先載入該年份檔。新結算場數在「我的」分頁顯示 badge。
- 「我的」最上方「預言家」：積分、命中率、目前／最佳連勝，點進 `PicksHistoryView`（依賽事分組、計分方式說明）。
- 本地通知（id `pick-`，`NotificationScheduler.schedulePickAlerts`）：最近 3 場賽事早場前 2 小時提醒下注（寫已預測幾場），有預測的賽事主卡後 5 小時提醒回來結算；「我的」可關（UserDefaults `picks.remind`）。

### v0.12.0 追蹤選手小工具＋賠率開關【已實作，PR 待合併；雲端沒有 swiftc，尚未編譯，請看 Actions 結果】

- 賠率開關：「我的」→「顯示」→「戰卡顯示賠率與勝率」，`@AppStorage("showOdds")`（預設開）；關閉後 `BoutRow` 勝率條與 `BoutDetailView` 賠率區都隱藏。預言家的冷門加分不受影響。
- 追蹤選手小工具（`Widget/FavoriteFightersWidget.swift`，小／中尺寸）：**不用 App Group**。Feather 重簽會改 bundle id／entitlements，App Group 很可能失效，所以小工具不讀 App 的收藏，改成 AppIntent 設定：長按小工具 → 編輯小工具 → 搜尋挑最多 3 位選手（名單來自 `search.json`）。賽程自己抓 `events.json`＋`years/今年.json`＋`years/明年.json`，找選手最近一場未打完的比賽，顯示對手、賽事、台灣時間與倒數；大頭照小工具自己下載縮圖，缺圖用縮寫。1 小時刷新，6 小時內有比賽 15 分鐘。
- 取捨：收藏清單不會自動同步到小工具，要在小工具上自己挑（App Group 在你的簽名環境若能用，之後可再加「同步收藏」）。

### v0.13.0 選手頁相關新聞【已實作，PR 待合併；雲端沒有 swiftc，請看 Actions 結果】

- `FighterView` 概覽在「下一場」後新增「相關新聞」：從 `NewsStore`（news.json，7 天）用 `NameMatch.mentions` 比對標題＋摘要，最多 5 則，用 `NewsRow`，點開 App 內 Safari；中文標題用新聞頁已翻好的（跟新聞頁「中／EN」開關同步，沒翻過顯示原文）。進頁時順便 `news.refresh()`。

### v0.14.0 排名顯示與名次變動通知【已實作，PR 待合併；雲端沒有 swiftc，請看 Actions 結果】

- 選手頁頭部排名膠囊加名次變動（「輕量級 #3 ▲2」，`RankText`、`RankingsStore.entries(forFighter:)`）；「我的」收藏列名字旁顯示排名＋變動，冠軍金色。
- `App/RankAlerts.swift`：App 啟動／回前景／收藏變動時讀 rankings.json，跟 UserDefaults `rankSnapshot.v1`（收藏選手各量級名次）比對，升降、進榜、跌出榜外發本機通知（`NotificationScheduler.notifyRankChanges`，2 秒後響，最多 10 則）。第一次看到某位收藏選手只記錄不通知。「我的」→ 提醒時間有開關（`rank.alerts`，預設開）。
- 限制：側載沒有推播，App 沒開就偵測不到；排名資料本身每 6 小時排程更新（維基來源，官方通常每週二更新）。

### v0.15.0 猜勝負延伸【已實作，PR 待合併；雲端沒有 swiftc，請看 Actions 結果】

- `Pick` 新增 `weightClass`、`favSide`（賠率熱門那方，`Odds.favoriteSide`＝美式賠率數字小的）、`winnerSide`（皆 optional，舊資料相容；結算與每次開 App 時從戰卡補）。
- 戰績頁（`PicksHistoryView`）新增「各量級命中率」「你 vs 莊家」（只算有賠率的已結算場；莊家＝賠率熱門那方的預測）。
- 分享戰績圖卡：`PicksShareCard`（360×480，`ImageRenderer` 3 倍轉圖）＋右上 `ShareLink`，有結算過才出現。
- 注意：舊預測若結算時戰卡已沒有賠率，就不列入莊家比較。

### v0.16.0 選手對比與賽後重點【已實作，PR 待合併；雲端沒有 swiftc，尚未編譯，請看 Actions 結果】

- 選手對比（`App/FighterCompare.swift`）：路由 `CompareRoute`（已加進 `octDestinations`）。入口：對戰詳情「選手比較」上方「完整對比」、選手頁右上雙人圖示（`ComparePicker`，空白時列收藏選手，打字搜 search.json）。畫面：戰績、勝率、年齡、身高、臂展、KO／降服／判定勝（判定 = 總勝 − KO − 降服）、架式、風格、國家，數值項有紅藍長條與金色領先；近 5 場、連勝連敗、上一場。資料同選手頁（`AthleteService.loadFresh` 6 小時快取）。
- 賽後重點（`App/PostFight.swift`）：對戰詳情 `PostFightCard`（status post 才顯示：勝方、勝法、回合、時間、裁判分數、YouTube 精華搜尋連結、相關新聞）；已結束賽事頁 `PostEventRecap`（場數、KO／降服／判定統計、主賽結果、精華搜尋、相關新聞）。新聞用 `NameMatch` 比對兩位選手（賽事則比對主賽兩位），發布時間需在開打前 1～2 天以後。精華連結是 YouTube 搜尋，沒有官方影片 id。

### v0.17.0 預言家成就徽章【已實作，PR 待合併；雲端沒有 swiftc，請看 Actions 結果】

- `App/Badges.swift`（新檔，盡量不碰其他檔）：`BadgeCatalog` 9 枚徽章（首戰告捷、3／5／10 連勝、冷門 KO 王＝押冷門＋猜中 KO/TKO、主卡全對＝主卡至少 3 場全中、累積 100／500 分、預測過 10 場賽事＝不同 eventId）。`BadgeEngine` 由 picks＋戰卡算進度；`BadgeStore`（UserDefaults `badges.v1` id→解鎖時間、`badges.notify` 通知開關、`badges.seeded`）。
- 接線：`PicksGrading.grade()` 結算後呼叫 `badges.evaluate`；根畫面 overlay `BadgeUnlockOverlay`（解鎖動畫，排隊一次一枚，點一下關）；`NotificationScheduler.notifyBadges`（id `badge-*`，不用 `pick-` 前綴，免得被預測提醒重排清掉）。
- 升級上來第一次評估只靜靜補上已達成的徽章，不跳動畫、不通知。
- 戰績頁 `BadgeWallSection`（徽章牆，未解鎖顯示進度）；分享圖卡 `PicksShareCard(stats:badges:)` 底部帶已解鎖徽章；「我的」預言家區有徽章通知開關。
- 新增徽章：在 `BadgeCatalog.all` 加一項並在 `BadgeEngine.progress` 補進度。

### v0.17.1 穩定性整理【PR 待合併，請看 Actions 結果】

- 寬鬆解碼（`Shared/Shared.swift` 的 `Lossy`、`KeyedDecodingContainer.soft/lossy`）：events.json、年份檔、rankings、news、search、twitch 欄位缺漏或型別變了補預設值，單一賽事／場次／文章壞掉只略過那筆，不會整份解不開。自訂 `init(from:)` 寫在 extension 裡，保留成員初始化器。
- 離線快取：下載成功但解不開或是空的（沒有戰卡、0 篇新聞、0 個量級、0 位選手），不覆蓋手上的資料與 Application Support 快取；橫幅區分「離線中」與「資料暫時有問題」，都有「重試」。移除 v0.7 以前 Caches 舊檔退回。
- 空狀態：共用 `ErrorStateView`（說明＋重試），焦點、賽程（即將到來／過去年份，`HistoryStore.failedYears`）、新聞、排名、搜尋、選手頁、搜尋點進的賽事都不會一直轉圈或空白。
- 競態：`EventStore.refresh` 同時只跑一次；`refreshLive` 在 ESPN 回來後才取最新 file 套用，不把新 events.json 蓋回舊的；已結束的場次不被 ESPN 暫時的 pre 蓋掉。News／Rankings／Search 也防重入。
- 通知：所有重排經 `SerialGate` 一次跑一個（避免交錯留下舊通知）；`refreshEventReminders` 讓已排的賽事提醒（下一場、左滑提醒我）跟著改期或在取消／結束時移除；收藏選手／單場上限各 16（iOS 待發上限 64）；同一場不重複；結果提醒只算未結算的預測；排名通知 id 加序號（同選手兩量級不互蓋）；排名檔少了某量級不報「跌出排名」。
- 預言家：ESPN 剛轉 post 還沒寫勝方時先不判作廢（平手／無效比賽或開打 1 天後才作廢）。
- 小工具：下一場小工具區分「暫時抓不到賽程」（15 分鐘後重試）與「還沒有公布下一場」，placeholder 用 redacted；追蹤選手小工具頭像並行下載、抓不到任何賽程時不誤顯示「尚無已公布賽程」、移除強制解包；網路回來的不是合法 JSON 不蓋快取。
- 其他：`Odds` 非法賠率不除以零、`TW` 日期格式器快取、`AthleteService` ref／played 對齊與載入更多去重、移除死碼（`RankingsStore.ranks`、`PicksStore.remindEnabled`、`octBlue`、`failedDirty`）。
- pipeline：`build_history` ESPN 回空或少一半以上保留舊年份檔；`build_news` 全部來源失敗不重寫；`build_search` 選手數為 0 或少一半以上保留舊檔；新增 `pipeline/validate_data.py`（data.yml 發佈前一步）：每個 JSON 要解得開且不空，不合格就還原 data 分支上一版（新檔刪除），以 `::error` 標出。
- ios.yml：feather-source 建 Release 沒指定 commit，tag 會建在當下 main 最新 commit（分支建置也是），所以以前的 tag 都不可信。現在發佈後把 `feather-v{版本}-{run}` tag 移到這次建置的 commit（`GITHUB_SHA`）。v0.17.0 以前的舊 tag 沒改。

### v0.18.0 比賽日即時模式＋戰史圖表【PR 待合併；雲端沒有 swiftc，尚未編譯，請看 Actions 結果】
- 比賽日即時模式（`App/LiveMode.swift` 新檔；`EventPage` 比賽時段改用 `LiveModePanel`，取代 `LiveNowCard`，該 struct 已無人用）：整場進度條與「幾秒前更新」、正在打的場次（52pt 頭像、R1..Rn 回合進度、依 ESPN 本回合已打時間＋上次更新後經過時間推估的回合倒數，標「推估」）、下一場預告（order 大的先打）、場間休息／即將開打／全部打完狀態。畫面出現時 `isIdleTimerDisabled = true` 不自動鎖屏。
- 更積極更新（`EventStore.startLiveLoop`）：有場次在打每 15 秒、比賽時段其他時間每 30 秒讀 ESPN scoreboard；Twitch 狀態約每 60 秒。非比賽時段維持 10 分鐘。
- 選手頁新增「圖表」分頁（`App/FighterCharts.swift` 新檔，Swift Charts）：勝敗趨勢（累積淨勝場折線＋勝敗點）、勝法比例（環圈圖，勝／敗切換，KO/TKO、降服、判定）、量級分布（各量級勝敗長條）。戰史是分批載入，沒載完時頂端提示並有「載入全部戰史」（`FighterView.loadAll`）。
- 取捨：ESPN 沒有每位對手的量級，「量級分布」是這位選手自己出賽的量級；深淺色切換依使用者指示不做。

### 小工具同步收藏（評估結論）

不做 App Group 同步：Feather 重簽會改 bundle id 與 entitlements，App Group 在側載環境很可能失效。v0.12.0 已改成小工具用 AppIntent 自選最多 3 位選手，不依賴 App Group。

### 其他待辦

（HANDOFF 列的項目已全部完成。）

### v0.17.2 預言家改名【PR 待合併】
- 全 App「籠邊預言家」一律改稱「預言家」（介面、通知、徽章、分享圖卡、文件）。無邏輯變更。
- App 顯示名稱改為「UFC FightCard」（CFBundleDisplayName、通知文案）；Bundle ID、PRODUCT_NAME 不動，避免 Feather 視為新 App。

### v0.19.0 預言家回顧、備份與更新說明【PR 待合併；雲端沒有 swiftc，請看 Actions 結果】

- 預言家回顧（`App/PicksRecap.swift`，新檔）：戰績頁「每週與年度回顧」→ `PicksRecapView`。`RecapSummary` 由 `picks.v1` 即時算（台灣時間、週一起算）：命中率、積分、最佳一週（年度）、冷門神預測（押中且賠率最高）、最準量級（至少 2 場）、你 vs 莊家、最長連勝、期間內解鎖的徽章（沒有就顯示最接近解鎖的徽章進度）。`RecapCard` 360×480，畫面與 `ImageRenderer` 分享共用。
- 備份（`App/PicksBackup.swift`，新檔）：戰績頁「備份與還原」。JSON（`format: ufc-fightcard-picks`、`version: 1`、iso8601 日期，含預測與徽章解鎖時間）用 `ShareLink` 匯出，`fileImporter` 匯入。匯入是合併（`PicksStore.merge`）：已結算勝過待結算，永遠不把已結算蓋回待結算；徽章取聯集（`BadgeStore.merge`，不跳動畫）。匯入後 `PicksGrading` 會重新結算。
- 更新說明（`App/ReleaseNotes.swift`，新檔）：`ReleaseCatalog.all` 手動維護（新版加在最前面，版本號要跟 project.yml 一致）。更新後第一次開啟自動跳 sheet（只列上次看過之後的版本，最多 4 則；UserDefaults `releaseNotes.lastSeen`）；全新安裝（沒有舊資料）不跳，只記版本。「我的 → 關於資料 → 更新說明」看全部。
- 舊 release tag 校正沒做：使用者說舊 tag 不用校正，v0.17.1 起 ios.yml 已自動把新 tag 指向實際建置的 commit。
- 與其他分支併行：其他 PR（v0.17.3 圖示、v0.18.0 即時模式）不會自動加更新說明條目，合併後記得在 `ReleaseCatalog.all` 補一筆。

## Android TV 電視版（tv 1.0.0，2026-12-08）

使用者的電視盒是 **Onn 4K Plus（Google TV）**，不是 Apple TV，所以電視版做原生 Android TV App，不做 tvOS（Feather 只能裝到自己那台 iPhone，Apple TV 在 Windows 上側載也很麻煩）。

| 項目 | 位置 | 說明 |
| --- | --- | --- |
| 專案 | `android/`（Gradle 8.14.3、AGP 8.10.1、Kotlin 2.1.21、Compose for TV `tv-material` 1.0.0、Coil 3） | 套件 `app.calcite3909.fightcard.tv`，minSdk 26，LEANBACK_LAUNCHER＋橫幅 `res/drawable-xhdpi/banner.png` |
| 資料 | `Models.kt`、`Repository.kt`、`MainViewModel.kt` | 跟 iOS 讀同一份 data 分支 `events.json`、`twitch.json`、`years/YYYY.json`（去年～明年），org.json 寬鬆解析；比賽時段直接讀 ESPN scoreboard（15／30 秒，邏輯同 iOS `EventStore.refreshLive`），其他時間 10 分鐘；快取在 filesDir/data |
| 畫面 | `Screens.kt`、`Components.kt`、`MainActivity.kt` | 上方分頁：下一場（倒數、主賽對決＋去抽水勝率、緯來 Twitch 卡、主卡／副卡／早場貨架）、完整戰卡、賽事（即將到來＋最近結果）。點場次看單場詳情，點賽事看該場完整戰卡，返回鍵一層層退。比賽時段 keepScreenOn |
| 打包 | `.github/workflows/android.yml` | push `android/**` 觸發，ubuntu runner 打 release APK；versionCode = run_number，versionName 在 `app/build.gradle.kts` 的 `appVersionName` |
| 發佈 | `tv-dist` 分支（每次 force-push 只留一個 commit） | `ufc-tv.apk`＋`version.json`。**不發 GitHub Release**，避免 feather-source 把 APK 那筆當成最新 iOS 版 |
| App 內更新 | `Updater.kt` | 讀 `tv-dist/version.json`，versionCode 比自己大就在首頁顯示「有新版」，按下去下載 APK 交給系統安裝程式（FileProvider `${applicationId}.files`） |
| 簽章 | repo Secret `TV_KEYSTORE_BASE64`（密碼預設 `fightcard-sideload`，可用 Secret `TV_KEYSTORE_PASSWORD` 覆寫） | 沒設 Secret 時用 debug 簽章、只上傳 artifact、**不發佈**。keystore 原檔在專案檔案 `android-tv/`，不要 commit 進 repo（公開 repo） |

- 雲端 session 連不到 dl.google.com，本機無法編譯 Android，一律看 Actions 結果；也沒有模擬器，畫面沒有實機截圖驗證過。
- 下載網址：`https://raw.githubusercontent.com/mrhaibaoseal-lang/ufc/tv-dist/ufc-tv.apk`（電視上用 Downloader App 輸入；或 Windows 用 `adb connect 電視IP:5555` 後 `adb install`）。
- 可以再做：選手頁、預言家同步（電視版目前沒有）、Twitch App 在 Google TV 的確切 deep link 待實機確認（目前試 `twitch://stream/…`，不行就顯示提示）。

## 路線圖（2026-12-07 重新排序，使用者確認）
**P1 體驗打磨**
- 深色／淺色主題切換（目前固定深色）
- 首次啟動導覽與通知權限引導
- 賽程與戰卡載入骨架畫面

**P2 內容加值**
- 比賽日即時模式（LIVE 時鎖定戰況頁、回合計時）
- 選手頁戰史圖表（勝敗趨勢、勝法圓餅）
- ~~預言家每週與年度回顧~~（v0.19.0 已做）

**P3 可選**
- ~~預言家匯出／匯入備份~~（v0.19.0 已做）
- 舊 release tag 校正
- ~~App 內版本更新說明頁~~（v0.19.0 已做）
