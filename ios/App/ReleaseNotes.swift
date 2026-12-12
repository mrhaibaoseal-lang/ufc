import SwiftUI

// App 內「更新說明」：更新後第一次開啟自動跳出（只列你上次看過之後的版本），
// 「我的 → 關於資料 → 更新說明」隨時能看全部。
// 新增版本：在 ReleaseCatalog.all 最前面加一筆（版本號要跟 project.yml 的 MARKETING_VERSION 一致）。

struct ReleaseNote: Identifiable, Hashable {
    let version: String
    let date: String
    let title: String
    let items: [String]
    var id: String { version }
}

enum ReleaseCatalog {
    /// 新的在前
    static let all: [ReleaseNote] = [
        ReleaseNote(version: "0.22.0", date: "2026/12/07", title: "防暴雷模式", items: [
            "「我的 → 防暴雷」打開後，已結束場次的勝方、勝法、回合、裁判分數、賽後重點都先隱藏，戰卡列、賽程、賽事頁、對戰詳情都不會看到結果。",
            "看完回放再揭曉：戰卡列右邊點「揭曉」逐場打開，或在賽事頁一鍵「全部揭曉」；揭曉記錄存在手機上，可在設定裡重新隱藏。",
            "連帶隱藏：可能含賽果的新聞標題（點一下才顯示）、選手頁的最近戰績與圖表、排名變動與名次通知、預言家的命中結果。",
            "保護範圍可選最近 30 天、90 天、一年或全部過去賽事（預設 90 天）。預言家照常結算，但戰績頁的總積分與命中率仍反映已結算的結果。",
        ]),
        ReleaseNote(version: "0.21.0", date: "2026/12/07", title: "預言家與賽後重點改版", items: [
            "對戰詳情的預言卡改成紅藍角對戰卡面：點選手押勝方會蓋上「你的預言」章並有震動回饋；勝法改成三塊圖示磚、回合改成八角按鈕，下方積分階梯即時顯示最高可得分數。",
            "開打後預言卡變成票根，結算時蓋上「命中 +分／沒中」印章，逐項顯示勝方、冷門、勝法、回合有沒有中。",
            "整張戰卡預測頁每場都是迷你對戰卡面，上方有進度圓環與每場一格的進度條，底部浮動列顯示已預測場數與最高分；戰卡入口與「我的」戰績摘要也重新設計。",
            "賽後重點重新整理：勝者大頭與勝法徽章、回合時間軸、三位裁判計分卡；賽事回顧加主賽對決卡、勝法分布條與最快終結。",
        ]),
        ReleaseNote(version: "0.20.0", date: "2026/12/07", title: "首次導覽與載入骨架", items: [
            "第一次開啟 App 會有簡短導覽，介紹主要功能並引導開啟通知；「我的 → 關於資料」可以重看。",
            "焦點、賽程、新聞、排名載入時改顯示灰色流光骨架畫面，不再一片空白。",
        ]),
        ReleaseNote(version: "0.19.0", date: "2026/12/07", title: "預言家回顧、備份與更新說明", items: [
            "預言家新增「每週與年度回顧」：命中率、積分、最佳一週、冷門神預測、最準量級、你 vs 莊家，一鍵分享圖卡。",
            "預言家資料可以匯出成備份檔，換手機或重裝後在戰績頁匯入，不會再遺失；匯入是合併，不會蓋掉已結算的結果。",
            "新增這個更新說明頁：更新後第一次開啟會跳出，「我的」頁隨時能再看。",
        ]),
        ReleaseNote(version: "0.18.0", date: "2026/12/07", title: "比賽日即時模式與選手戰史圖表", items: [
            "比賽時段焦點頁鎖定戰況：進度條、正在打的場次與回合、回合倒數、下一場預告，螢幕不自動鎖定。",
            "選手頁新增「圖表」分頁：勝敗趨勢、勝法比例、量級分布。",
        ]),
        ReleaseNote(version: "0.17.3", date: "2026/12/07", title: "新 App 圖示", items: [
            "換上新的 App 圖示：曜黑金框 UFC。",
        ]),
        ReleaseNote(version: "0.17.2", date: "2026/12/07", title: "預言家改名", items: [
            "「籠邊預言家」改稱「預言家」，App 顯示名稱改為 UFC FightCard。",
        ]),
        ReleaseNote(version: "0.17.1", date: "2026/12/07", title: "穩定性整理", items: [
            "資料格式有小問題或離線時不再整頁空白，改顯示說明與「重試」。",
            "通知重排更穩，賽事改期或取消會自動跟著調整。",
        ]),
        ReleaseNote(version: "0.17.0", date: "2026/12/07", title: "預言家成就徽章", items: [
            "9 枚成就徽章：連勝、冷門 KO 王、主卡全對、累積積分等，解鎖時有動畫與通知。",
        ]),
        ReleaseNote(version: "0.16.0", date: "2026/12/07", title: "選手對比與賽後重點", items: [
            "新增選手完整對比頁。",
            "已結束的對戰顯示賽後重點：勝法、回合、裁判分數與精華連結。",
        ]),
        ReleaseNote(version: "0.15.0", date: "2026/12/07", title: "預言家延伸", items: [
            "戰績頁新增各量級命中率與「你 vs 莊家」，可分享戰績圖卡。",
        ]),
        ReleaseNote(version: "0.14.0", date: "2026/12/07", title: "排名變動通知", items: [
            "選手頁與收藏顯示名次變動；收藏選手升降名次時發通知。",
        ]),
        ReleaseNote(version: "0.13.0", date: "2026/12/07", title: "選手頁相關新聞", items: [
            "選手頁顯示近期相關新聞。",
        ]),
        ReleaseNote(version: "0.12.0", date: "2026/12/07", title: "追蹤選手小工具與賠率開關", items: [
            "新增追蹤選手桌面小工具，長按小工具可自選選手。",
            "「我的」可關閉戰卡賠率與勝率顯示。",
        ]),
        ReleaseNote(version: "0.11.0", date: "2026/12/07", title: "預言家上線", items: [
            "在戰卡上預測勝方、勝法與回合，賽後自動計分。",
        ]),
        ReleaseNote(version: "0.10.0", date: "2026/12/07", title: "收藏單場與自訂提醒時間", items: [
            "戰卡可收藏單場並提醒；各種提醒的時間都能自訂。",
        ]),
        ReleaseNote(version: "0.9.0", date: "2026/12/07", title: "新版焦點頁", items: [
            "焦點頁改為海報橫幅與 YouTube 式轉播列，賽程列加上選手頭像。",
        ]),
    ]
}

/// 版本字串比較（"0.19.0" > "0.17.2"）
private func versionGreater(_ a: String, _ b: String) -> Bool {
    a.compare(b, options: .numeric) == .orderedDescending
}

private let lastSeenKey = "releaseNotes.lastSeen"

/// 更新後第一次開啟要顯示的說明；第一次安裝（還沒有任何資料）不跳，只記下版本，免得跟首次導覽打架。
@MainActor
final class ReleaseNotesState: ObservableObject {
    @Published var pending: [ReleaseNote] = []

    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    init() {
        let ud = UserDefaults.standard
        let cur = Self.currentVersion
        if let seen = ud.string(forKey: lastSeenKey) {
            guard versionGreater(cur, seen) else { return }
            pending = Array(ReleaseCatalog.all.filter { versionGreater($0.version, seen) && !versionGreater($0.version, cur) }.prefix(4))
        } else if Self.looksLikeUpgrade {
            // 舊版升上來（沒有記錄過）：只顯示這一版
            pending = ReleaseCatalog.all.filter { $0.version == cur }
        } else {
            ud.set(cur, forKey: lastSeenKey)
        }
    }

    /// 舊版用過的痕跡：離線資料檔、預測、收藏、提醒設定
    private static var looksLikeUpgrade: Bool {
        let ud = UserDefaults.standard
        if ["picks.v1", "favoriteFighters.v1", "reminderPrefs.v1", "badges.seeded", "showOdds"].contains(where: { ud.object(forKey: $0) != nil }) {
            return true
        }
        let f = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("data/events.json")
        return FileManager.default.fileExists(atPath: f.path)
    }

    func markSeen() {
        UserDefaults.standard.set(Self.currentVersion, forKey: lastSeenKey)
        pending = []
    }
}

/// 掛在根畫面：有新版說明就用 sheet 顯示
struct ReleaseNotesPresenter: ViewModifier {
    @StateObject private var state = ReleaseNotesState()

    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding(get: { !state.pending.isEmpty }, set: { if !$0 { state.markSeen() } })) {
            NavigationStack {
                ReleaseNotesView(notes: state.pending, isSheet: true) { state.markSeen() }
            }
            .preferredColorScheme(.dark)
            .presentationDetents([.large])
        }
    }
}

extension View {
    func releaseNotesPresenter() -> some View { modifier(ReleaseNotesPresenter()) }
}

struct ReleaseNotesView: View {
    var notes: [ReleaseNote] = ReleaseCatalog.all
    var isSheet = false
    var onDone: () -> Void = {}

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.gap) {
                if isSheet {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("更新說明").font(.octHeavy(28)).foregroundStyle(.white)
                        Text("UFC FightCard 已更新到 \(ReleaseNotesState.currentVersion)").font(.subheadline).foregroundStyle(Color.ink2)
                    }
                }
                ForEach(Array(notes.enumerated()), id: \.element.id) { i, n in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("v\(n.version)").font(.headline.monospacedDigit()).foregroundStyle(Color.octGold)
                            if n.version == ReleaseNotesState.currentVersion {
                                StatusPill(text: "目前版本", kind: .gold)
                            }
                            Spacer()
                            Text(n.date).font(.caption).foregroundStyle(Color.ink3)
                        }
                        Text(n.title).font(.title3.weight(.bold)).foregroundStyle(.white)
                        ForEach(n.items, id: \.self) { item in
                            HStack(alignment: .top, spacing: 8) {
                                Text("•").foregroundStyle(Color.octGold)
                                Text(item).font(.subheadline).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .octCard()
                    .opacity(isSheet || i < 3 ? 1 : 0.85)
                }
                if isSheet {
                    Button(action: onDone) {
                        Text("知道了").font(.headline).foregroundStyle(.black)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(Color.octGold, in: Capsule())
                    }
                    .padding(.top, 4)
                }
            }
            .padding(.horizontal, Space.screen)
            .padding(.vertical, Space.gap)
        }
        .background(Color.octBG.ignoresSafeArea())
        .navigationTitle(isSheet ? "" : "更新說明")
        .navigationBarTitleDisplayMode(.inline)
    }
}
