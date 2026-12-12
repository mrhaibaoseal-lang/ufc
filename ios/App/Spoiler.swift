import SwiftUI

// 防暴雷模式：開啟後，已結束場次的結果（勝方、勝法、回合、裁判分數、賽後重點、相關新聞、
// 排名變動…）先藏起來，等你看完回放再逐場（或整場）點開揭曉。
// 做法：資料照常讀進來（預言家結算、排名比對都不受影響），只在「畫面上」把 Bout 換成
// 去掉結果的版本（masked）。揭曉記錄存 UserDefaults，不需要帳號。

@MainActor
final class SpoilerStore: ObservableObject {
    static let enabledKey = "spoilerFree"
    private static let windowKey = "spoilerFree.windowDays"
    private static let boutsKey = "spoilerFree.revealedBouts.v1"
    private static let eventsKey = "spoilerFree.revealedEvents.v1"
    private static let newsKey = "spoilerFree.revealedNews.v1"

    /// 非主執行緒（通知、徽章）也要讀開關，所以直接查 UserDefaults
    nonisolated static var isOn: Bool { UserDefaults.standard.bool(forKey: "spoilerFree") }

    @Published var enabled: Bool { didSet { UserDefaults.standard.set(enabled, forKey: Self.enabledKey) } }
    /// 只保護最近 N 天內的賽事；0 = 全部過去賽事
    @Published var windowDays: Int { didSet { UserDefaults.standard.set(windowDays, forKey: Self.windowKey) } }
    @Published private(set) var revealedBouts: Set<String>
    @Published private(set) var revealedEvents: Set<String>
    @Published private(set) var revealedNews: Set<String>
    /// 最近幾天打完的場次（新聞比對用，由 App 根畫面餵進來）
    @Published private var recentBouts: [Bout] = []

    init() {
        let d = UserDefaults.standard
        enabled = d.bool(forKey: Self.enabledKey)
        windowDays = d.object(forKey: Self.windowKey) as? Int ?? 90
        revealedBouts = Set(d.stringArray(forKey: Self.boutsKey) ?? [])
        revealedEvents = Set(d.stringArray(forKey: Self.eventsKey) ?? [])
        revealedNews = Set(d.stringArray(forKey: Self.newsKey) ?? [])
    }

    // MARK: - 判斷

    private func inWindow(_ date: Date?) -> Bool {
        guard windowDays > 0, let date else { return true }   // 沒日期的一律保護
        return date > Date().addingTimeInterval(-Double(windowDays) * 86_400)
    }

    func isHidden(_ b: Bout) -> Bool {
        enabled && b.status == "post" && !revealedBouts.contains(b.id) && inWindow(b.scheduledAt)
    }

    /// 戰史列表用（ESPN 戰史的 competition id、event id）
    func isHidden(entry e: FightEntry) -> Bool {
        enabled && e.played && !revealedBouts.contains(e.id) && !revealedEvents.contains(e.eventId) && inWindow(e.date)
    }

    /// 預言家：已結算的預測，場次還沒揭曉就不顯示命中／沒中
    func hidesPick(_ p: Pick) -> Bool {
        enabled && p.outcome != .pending && !revealedBouts.contains(p.id) && inWindow(p.scheduledAt)
    }

    func hiddenCount(in event: FightEvent) -> Int {
        guard enabled, !revealedEvents.contains(event.id) else { return 0 }
        return event.bouts.filter { isHidden($0) }.count
    }

    // MARK: - 套用（畫面用）

    /// 去掉結果的場次：保留 status = post（畫面還是「已結束」），把勝方、勝法、回合、戰績（賽後會更新）清掉
    func masked(_ b: Bout) -> Bout {
        guard isHidden(b) else { return b }
        return Bout(id: b.id, order: b.order, segment: b.segment, weightClass: b.weightClass, rounds: b.rounds,
                 titleFight: b.titleFight, scheduledAt: b.scheduledAt, status: b.status, statusText: "結果已隱藏",
                 red: Fighter(id: b.red.id, name: b.red.name, record: nil, country: b.red.country, headshotUrl: b.red.headshotUrl),
                 blue: Fighter(id: b.blue.id, name: b.blue.name, record: nil, country: b.blue.country, headshotUrl: b.blue.headshotUrl),
                 winner: nil, round: nil, clock: nil, result: nil, odds: b.odds)
    }

    func masked(_ e: FightEvent) -> FightEvent {
        guard enabled, e.status == "post" || e.bouts.contains(where: { $0.status == "post" }) else { return e }
        var m = e
        m.bouts = e.bouts.map { masked($0) }
        return m
    }

    // MARK: - 揭曉

    func reveal(bout id: String) {
        revealedBouts.insert(id)
        UserDefaults.standard.set(Array(revealedBouts), forKey: Self.boutsKey)
    }

    func reveal(event: FightEvent) {
        revealedEvents.insert(event.id)
        revealedBouts.formUnion(event.bouts.map(\.id))
        UserDefaults.standard.set(Array(revealedEvents), forKey: Self.eventsKey)
        UserDefaults.standard.set(Array(revealedBouts), forKey: Self.boutsKey)
    }

    func hideAgain() {
        revealedBouts = []; revealedEvents = []; revealedNews = []
        for k in [Self.boutsKey, Self.eventsKey, Self.newsKey] { UserDefaults.standard.removeObject(forKey: k) }
    }

    var revealedCount: Int { revealedBouts.count }

    // MARK: - 新聞

    func updateRecent(_ events: [FightEvent]) {
        let since = Date().addingTimeInterval(-9 * 86_400)
        recentBouts = events.flatMap(\.bouts).filter { $0.status == "post" && ($0.scheduledAt ?? .distantPast) > since }
    }

    /// 最近打完、還沒揭曉的場次，兩位選手任一位出現在新聞標題／摘要，而且新聞是開打後發的，就當作可能暴雷
    func hides(_ item: NewsItem) -> Bool {
        guard enabled, !revealedNews.contains(item.id) else { return false }
        let text = item.title + " " + (item.summary ?? "")
        for b in recentBouts where isHidden(b) {
            guard let t = b.scheduledAt, item.publishedAt >= t.addingTimeInterval(-3600) else { continue }
            if NameMatch.mentions(text, name: b.red.name) || NameMatch.mentions(text, name: b.blue.name) { return true }
        }
        return false
    }

    func reveal(news id: String) {
        revealedNews.insert(id)
        UserDefaults.standard.set(Array(revealedNews), forKey: Self.newsKey)
    }
}

// MARK: - 共用元件

/// 戰卡列上的小「揭曉」鈕
struct RevealChip: View {
    let boutId: String
    @EnvironmentObject var spoiler: SpoilerStore

    var body: some View {
        Button { withAnimation(.snappy) { spoiler.reveal(bout: boutId) } } label: {
            Label("揭曉", systemImage: "eye")
                .font(.caption.weight(.semibold)).foregroundStyle(Color.octGold)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(Color.octGold.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("揭曉這場結果")
    }
}

/// 對戰詳情、賽事頁用的大卡：說明＋揭曉按鈕
struct SpoilerShield: View {
    let title: String
    let message: String
    let button: String
    let action: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "eye.slash.fill").font(.title2).foregroundStyle(Color.octGold)
            Text(title).font(.headline)
            Text(message).font(.footnote).foregroundStyle(Color.ink2).multilineTextAlignment(.center)
            Button { withAnimation(.snappy) { action() } } label: {
                Text(button).font(.subheadline.weight(.bold)).foregroundStyle(.black)
                    .padding(.horizontal, 18).padding(.vertical, 9)
                    .background(Color.octGold, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .octCard()
    }
}

/// 賽事頁頂端：這場還有 N 場結果被隱藏，一鍵整場揭曉
struct EventSpoilerBar: View {
    let event: FightEvent
    @EnvironmentObject var spoiler: SpoilerStore

    var body: some View {
        let n = spoiler.hiddenCount(in: event)
        if n > 0 {
            HStack(spacing: 10) {
                Image(systemName: "eye.slash.fill").foregroundStyle(Color.octGold)
                VStack(alignment: .leading, spacing: 2) {
                    Text("防暴雷：\(n) 場結果已隱藏").font(.subheadline.weight(.semibold))
                    Text("看完回放再揭曉，也能逐場點開").font(.caption).foregroundStyle(Color.ink2)
                }
                Spacer(minLength: 4)
                Button { withAnimation(.snappy) { spoiler.reveal(event: event) } } label: {
                    Text("全部揭曉").font(.caption.weight(.bold)).foregroundStyle(.black)
                        .padding(.horizontal, 12).padding(.vertical, 6).background(Color.octGold, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(12)
            .background(Color.octGold.opacity(0.12), in: RoundedRectangle(cornerRadius: Space.rowRadius, style: .continuous))
        }
    }
}

/// 「我的」裡的防暴雷設定
struct SpoilerSettingsSection: View {
    @EnvironmentObject var spoiler: SpoilerStore

    var body: some View {
        Section {
            Toggle(isOn: $spoiler.enabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("防暴雷模式")
                    Text("隱藏已結束場次的勝方、勝法、回合、裁判分數、賽後重點、相關新聞與排名變動，看完回放再點開。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if spoiler.enabled {
                Picker("保護範圍", selection: $spoiler.windowDays) {
                    Text("最近 30 天").tag(30)
                    Text("最近 90 天").tag(90)
                    Text("最近一年").tag(365)
                    Text("全部過去賽事").tag(0)
                }
                if spoiler.revealedCount > 0 {
                    Button("重新隱藏已揭曉的結果（\(spoiler.revealedCount) 場）", role: .destructive) { spoiler.hideAgain() }
                }
            }
        } header: {
            Text("防暴雷")
        } footer: {
            if spoiler.enabled {
                Text("預言家照常結算，但戰績頁的積分、命中率會反映已結算的結果；排名變動通知與成就徽章動畫在防暴雷開啟時不發。")
            }
        }
    }
}
