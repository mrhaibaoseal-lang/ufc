import SwiftUI

/// 「我的」分頁：收藏選手、通知設定、資料來源與更新時間。
struct MeView: View {
    @EnvironmentObject var store: EventStore
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var history: HistoryStore
    @EnvironmentObject var spoiler: SpoilerStore
    @EnvironmentObject var news: NewsStore
    @EnvironmentObject var rankings: RankingsStore
    @EnvironmentObject var favBouts: FavoriteBoutsStore
    @EnvironmentObject var reminder: ReminderPrefsStore
    @EnvironmentObject var picks: PicksStore
    @EnvironmentObject var badges: BadgeStore
    @AppStorage("showOdds") private var showOdds = true
    @AppStorage(RankAlerts.enabledKey) private var rankAlerts = true
    @State private var notifyText: String?
    @State private var pending: Int?

    var body: some View {
        NavigationStack {
            List {
                picksSection
                favoritesSection
                favoriteBoutsSection
                SpoilerSettingsSection()
                notifySection
                timingSection
                displaySection
                aboutSection
            }
            .listStyle(.insetGrouped)
            .octScreen()
            .navigationTitle("我的")
            .octDestinations()
            .task { pending = await NotificationScheduler.shared.pendingCount() }
            .alert(notifyText ?? "", isPresented: Binding(get: { notifyText != nil }, set: { if !$0 { notifyText = nil } })) {
                Button("好") {}
            }
        }
    }

    // MARK: - 預言家

    private var picksSection: some View {
        Section {
            NavigationLink(value: PicksRoute()) {
                VStack(alignment: .leading, spacing: 10) {
                    PickStatsGrid(stats: picks.stats)
                    let s = picks.stats
                    Text(s.settled + s.pending == 0
                         ? "在戰卡上點「預言家」預測勝方，賽後自動計分。"
                         : (picks.newlyGraded > 0 ? "新結算 \(picks.newlyGraded) 場 · " : "") + (s.pending > 0 ? "待結算 \(s.pending) 場 · " : "") + "看全部預測")
                        .font(.footnote).foregroundStyle(picks.newlyGraded > 0 ? Color.octGold : Color.ink2)
                }
                .padding(.vertical, 4)
            }
            .listRowBackground(Color.octCard)
            Toggle("開打前提醒我下注、賽後提醒結算", isOn: $picks.remind)
                .listRowBackground(Color.octCard)
                .tint(.octGold)
            Toggle("解鎖成就徽章時通知（\(badges.unlockedBadges.count)/\(BadgeCatalog.all.count)）", isOn: $badges.notify)
                .listRowBackground(Color.octCard)
                .tint(.octGold)
        } header: {
            Label("預言家", systemImage: "wand.and.stars")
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
            if !favorites.list.isEmpty { Text("左滑可取消收藏。收藏選手的名次有變時，App 開著會發通知。") }
        }
    }

    private func favoriteRow(_ fav: FavoriteFighter) -> some View {
        HStack(spacing: 12) {
            Headshot(fighter: fav.fighter, color: .octGold, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(fav.name).font(.headline).foregroundStyle(.white).lineLimit(1)
                    if let e = rankings.entries(forFighter: fav.id).first {
                        Text(RankText.label(division: e.division.nameZh, rank: e.entry.rank) + (spoiler.enabled ? "" : (RankText.moveText(e.entry.move).map { " \($0)" } ?? "")))
                            .font(.caption2.bold()).foregroundStyle(e.entry.isChampion ? Color.octGold : Color.ink2)
                            .lineLimit(1)
                    }
                }
                if let fb = history.upcomingMerged(with: store.file).upcomingBout(for: fav.id) {
                    let t = fb.bout.scheduledAt ?? fb.event.startAt
                    Text("下一場 " + (t.map { TW.monthDay($0) + " · " } ?? "") + "vs \(fb.opponent.name)")
                        .font(.footnote).foregroundStyle(Color.ink2).lineLimit(1)
                } else {
                    Text([spoiler.enabled ? nil : fav.record, "尚未排上戰卡"].compactMap { $0 }.joined(separator: " · "))
                        .font(.footnote.monospacedDigit()).foregroundStyle(Color.ink3).lineLimit(1)
                }
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: - 收藏單場

    @ViewBuilder private var favoriteBoutsSection: some View {
        let events = history.upcomingMerged(with: store.file)
        let rows = favBouts.list.compactMap { fb -> (FavoriteBout, Bout?)? in
            let live = events.flatMap(\.bouts).first { $0.id == fb.id }
            if let live, live.status == "post" { return nil }
            return (fb, live)
        }
        if !rows.isEmpty {
            Section {
                ForEach(rows, id: \.0.id) { fb, bout in
                    let row = VStack(alignment: .leading, spacing: 2) {
                        Text("\(fb.redName) vs \(fb.blueName)").font(.headline).foregroundStyle(.white).lineLimit(1)
                        Text([fb.eventTitle, bout?.scheduledAt.map { TW.short($0) }].compactMap { $0 }.joined(separator: " · "))
                            .font(.footnote).foregroundStyle(Color.ink2).lineLimit(1)
                    }
                    if let bout {
                        NavigationLink(value: bout) { row }.listRowBackground(Color.octCard)
                    } else {
                        row.listRowBackground(Color.octCard)
                    }
                }
                .onDelete { idx in
                    let ids = idx.map { rows[$0].0.id }
                    favBouts.remove(at: IndexSet(favBouts.list.indices.filter { ids.contains(favBouts.list[$0].id) }))
                }
            } header: {
                Text("收藏單場")
            } footer: {
                Text("在戰卡或對戰詳情按鈴鐺收藏；已結束的場次自動隱藏。左滑可取消。")
            }
        }
    }

    // MARK: - 顯示

    private var displaySection: some View {
        Section {
            Toggle("戰卡顯示賠率與勝率", isOn: $showOdds)
        } header: {
            Text("顯示")
        } footer: {
            Text("關閉後戰卡列與對戰詳情都不顯示賠率、勝率條。預言家的冷門加分仍會顯示。")
        }
        .listRowBackground(Color.octCard)
        .tint(.octGold)
    }

    // MARK: - 提醒時間

    private var timingSection: some View {
        Section {
            menu("賽事提醒（早場前）", \.dayBefore, ReminderPrefs.dayOptions)
            menu("主卡前提醒", \.mainBefore, ReminderPrefs.minuteOptions)
            Toggle("早場開打時提醒", isOn: $reminder.prefs.startAlert)
            Toggle("主卡開打時提醒", isOn: $reminder.prefs.mainAlert)
            menu("收藏選手出賽前", \.favFighterBefore, ReminderPrefs.minuteOptions)
            menu("收藏單場開打前", \.boutBefore, ReminderPrefs.minuteOptions)
            Toggle("收藏選手名次變動時通知", isOn: $rankAlerts).tint(.octGold)
        } header: {
            Text("提醒時間")
        } footer: {
            Text("調整後自動重排。側載版沒有推播，提醒都是本機通知；賽程改期要開 App 才會更新。")
        }
        .listRowBackground(Color.octCard)
        .tint(.octGold)
    }

    private func menu(_ title: String, _ key: WritableKeyPath<ReminderPrefs, Int>, _ options: [Int]) -> some View {
        Picker(title, selection: Binding(get: { reminder.prefs[keyPath: key] },
                                         set: { reminder.prefs[keyPath: key] = $0 })) {
            ForEach(options, id: \.self) { Text(ReminderPrefs.label($0)).tag($0) }
        }
        .pickerStyle(.menu)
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
            Text("下一場賽事：賽前 1 天、主卡前 30 分、早場開打、主卡開打；收藏選手與收藏單場：開打前的時間可在下方調整。"
                 + (pending.map { "目前已排 \($0) 則。" } ?? ""))
        }
        .listRowBackground(Color.octCard)
        .tint(.white)
    }

    private func enableNotifications(test: Bool) async {
        let ok = await NotificationScheduler.shared.requestPermission()
        guard ok else {
            notifyText = "通知權限沒開，請到「設定 > 通知 > UFC FightCard」開啟"
            return
        }
        if test { await NotificationScheduler.shared.scheduleTest() }
        if let ev = store.nextEvent { await NotificationScheduler.shared.scheduleReminders(for: ev) }
        let events = history.upcomingMerged(with: store.file)
        await NotificationScheduler.shared.scheduleFavoriteAlerts(events: events, favorites: favorites.list)
        await NotificationScheduler.shared.scheduleBoutAlerts(events: events, bouts: favBouts.list)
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
            NavigationLink { ReleaseNotesView() } label: {
                Label("更新說明", systemImage: "sparkles").foregroundStyle(.white)
            }
            Button { UserDefaults.standard.set(false, forKey: Onboarding.key) } label: {
                Label("重看新手導覽", systemImage: "questionmark.circle")
            }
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
