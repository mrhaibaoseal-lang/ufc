import SwiftUI

/// 「我的」分頁：收藏選手、通知設定、資料來源與更新時間。
struct MeView: View {
    @EnvironmentObject var store: EventStore
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var history: HistoryStore
    @EnvironmentObject var news: NewsStore
    @EnvironmentObject var rankings: RankingsStore
    @State private var notifyText: String?
    @State private var pending: Int?

    var body: some View {
        NavigationStack {
            List {
                favoritesSection
                notifySection
                aboutSection
            }
            .listStyle(.insetGrouped)
            .octScreen()
            .navigationTitle("我的")
            .navigationDestination(for: Fighter.self) { FighterView(fighter: $0) }
            .task { pending = await NotificationScheduler.shared.pendingCount() }
            .alert(notifyText ?? "", isPresented: Binding(get: { notifyText != nil }, set: { if !$0 { notifyText = nil } })) {
                Button("好") {}
            }
        }
    }

    // MARK: - 收藏選手

    @ViewBuilder private var favoritesSection: some View {
        Section {
            if favorites.list.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Label("還沒有收藏的選手", systemImage: "star").font(.headline).foregroundStyle(Color.octGold)
                    Text("在戰卡或搜尋點選手進入選手頁，按右上角星星收藏。收藏的選手排上戰卡時，會在他那個卡別開打前 15 分鐘提醒你。")
                        .font(.subheadline).foregroundStyle(Color.ink2)
                }
                .padding(.vertical, 6)
                .listRowBackground(Color.octCard)
            } else {
                ForEach(favorites.list) { fav in
                    NavigationLink(value: fav.fighter) { favoriteRow(fav) }
                        .listRowBackground(Color.octCard)
                }
                .onDelete { favorites.remove(at: $0) }
            }
        } header: {
            HStack {
                Text("收藏選手")
                Spacer()
                if !favorites.list.isEmpty { Text("\(favorites.list.count) 位") }
            }
        } footer: {
            if !favorites.list.isEmpty { Text("左滑可取消收藏。") }
        }
    }

    private func favoriteRow(_ fav: FavoriteFighter) -> some View {
        HStack(spacing: 12) {
            Headshot(fighter: fav.fighter, color: .octGold, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(fav.name).font(.headline).foregroundStyle(.white).lineLimit(1)
                if let fb = history.upcomingMerged(with: store.file).upcomingBout(for: fav.id) {
                    let t = fb.bout.scheduledAt ?? fb.event.startAt
                    Text("下一場 " + (t.map { TW.monthDay($0) + " · " } ?? "") + "vs \(fb.opponent.name)")
                        .font(.footnote).foregroundStyle(Color.ink2).lineLimit(1)
                } else {
                    Text([fav.record, "尚未排上戰卡"].compactMap { $0 }.joined(separator: " · "))
                        .font(.footnote.monospacedDigit()).foregroundStyle(Color.ink3).lineLimit(1)
                }
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: - 通知

    private var notifySection: some View {
        Section {
            Button {
                Task { await enableNotifications(test: false) }
            } label: {
                Label("開啟通知並排好提醒", systemImage: "bell.badge")
            }
            Button {
                Task { await enableNotifications(test: true) }
            } label: {
                Label("傳一則測試通知（10 秒後）", systemImage: "bell.and.waves.left.and.right")
            }
        } header: {
            Text("通知")
        } footer: {
            Text("下一場賽事：賽前 1 天、主卡前 30 分、早場開打、主卡開打；收藏選手：所在卡別開打前 15 分。"
                 + (pending.map { "目前已排 \($0) 則。" } ?? ""))
        }
        .listRowBackground(Color.octCard)
        .tint(.white)
    }

    private func enableNotifications(test: Bool) async {
        let ok = await NotificationScheduler.shared.requestPermission()
        guard ok else {
            notifyText = "通知權限沒開，請到「設定 > 通知 > Octagon Alert」開啟"
            return
        }
        if test { await NotificationScheduler.shared.scheduleTest() }
        if let ev = store.nextEvent { await NotificationScheduler.shared.scheduleReminders(for: ev) }
        await NotificationScheduler.shared.scheduleFavoriteAlerts(events: history.upcomingMerged(with: store.file),
                                                                  favorites: favorites.list)
        let n = await NotificationScheduler.shared.pendingCount()
        pending = n
        notifyText = (test ? "10 秒後會收到測試通知。" : "") + "目前已排 \(n) 則提醒"
    }

    // MARK: - 關於資料

    private var aboutSection: some View {
        Section {
            if let f = store.file {
                info("賽事與戰卡", "\(f.sources.joined(separator: "、")) · \(TW.time(f.generatedAt))")
            }
            if let t = store.liveUpdatedAt {
                info("即時戰況", "ESPN · \(TW.seconds(t))（比賽時段每分鐘）")
            }
            if let n = news.file {
                info("新聞", "\(n.sources.count) 個 MMA 媒體 · \(TW.time(n.generatedAt))")
            }
            if let r = rankings.file {
                info("排名", "\(r.source) · \(TW.time(r.generatedAt))")
            }
            info("轉播", "緯來體育 Twitch（vlsportofficial1）")
            info("版本", Bundle.main.versionText)
        } header: {
            Text("關於資料")
        } footer: {
            Text("時間一律是台灣時間。沒網路時顯示上次下載的資料。")
        }
        .listRowBackground(Color.octCard)
    }

    private func info(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline).foregroundStyle(.white)
            Text(value).font(.footnote).foregroundStyle(Color.ink2)
        }
        .padding(.vertical, 2)
    }
}

extension Bundle {
    var versionText: String {
        let v = infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let b = infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(v)（\(b)）"
    }
}
