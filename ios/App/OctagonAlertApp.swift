import SwiftUI

@main
struct OctagonAlertApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = EventStore()
    @StateObject private var favorites = FavoritesStore()
    @StateObject private var history = HistoryStore()
    @StateObject private var news = NewsStore()
    @StateObject private var rankings = RankingsStore()
    @StateObject private var search = SearchStore()
    @StateObject private var favBouts = FavoriteBoutsStore()
    @StateObject private var reminderPrefs = ReminderPrefsStore()
    @StateObject private var picks = PicksStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(favorites)
                .environmentObject(history)
                .environmentObject(news)
                .environmentObject(rankings)
                .environmentObject(search)
                .environmentObject(favBouts)
                .environmentObject(reminderPrefs)
                .environmentObject(picks)
                // 籠邊預言家：戰卡或即時戰況有變就結算；預測有變就重排提醒
                .onChange(of: store.file?.generatedAt) { _, _ in gradePicks() }
                .onChange(of: store.liveUpdatedAt) { _, _ in gradePicks() }
                .onChange(of: history.events.mapValues(\.count)) { _, _ in gradePicks() }
                .onChange(of: picks.picks.count) { _, _ in reschedulePicks() }
                .onChange(of: picks.remind) { _, _ in reschedulePicks() }
                .task {
                    // 跨年的預測要載入那一年的年份檔才結算得到
                    for y in picks.pendingYears where history.events[y] == nil { await history.load(y) }
                    gradePicks()
                }
                .onChange(of: favBouts.list) { _, _ in rescheduleFavorites() }
                .onChange(of: reminderPrefs.prefs) { _, _ in rescheduleAll() }
                // 收藏、戰卡（events.json 或年份檔）有變就重排「收藏選手出賽」提醒
                .onChange(of: favorites.list) { _, _ in rescheduleFavorites() }
                .onChange(of: store.file?.generatedAt) { _, _ in rescheduleFavorites() }
                .onChange(of: history.upcoming.map { "\($0.id)\($0.startAt?.timeIntervalSince1970 ?? 0)" }) { _, _ in rescheduleFavorites() }
                .task { await history.load(HistoryStore.thisYear); await history.load(HistoryStore.thisYear + 1) }
                .task { await search.refresh() }
                .task {
                    // 頭像索引（沒照片的人不發請求），再預抓賽程前 20 場主賽頭像
                    await HeadshotIndex.shared.refresh()
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    await prefetchHeadshots()
                }
                .preferredColorScheme(.dark)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                Task { await store.refresh() }
                store.startLiveLoop()
            } else {
                store.stopLiveLoop()
            }
        }
    }

    private func prefetchHeadshots() async {
        let urls = history.upcomingMerged(with: store.file).prefix(20).flatMap { ev -> [URL] in
            guard let m = ev.bouts.min(by: { $0.order < $1.order }) else { return [] }
            return [m.red, m.blue].compactMap { $0.headshotUrl.flatMap(URL.init(string:)) }
        }
        await ImageCache.shared.prefetch(urls)
    }

    private func rescheduleFavorites() {
        let events = history.upcomingMerged(with: store.file)
        let list = favorites.list
        let bouts = favBouts.list
        Task {
            await NotificationScheduler.shared.scheduleFavoriteAlerts(events: events, favorites: list)
            await NotificationScheduler.shared.scheduleBoutAlerts(events: events, bouts: bouts)
        }
    }

    private func gradePicks() {
        let events = history.events.values.flatMap { $0 } + (store.file?.events ?? [])
        picks.grade(events: events)
        reschedulePicks()
    }

    private func reschedulePicks() {
        let events = history.upcomingMerged(with: store.file)
        let list = Array(picks.picks.values)
        let on = picks.remind
        Task { await NotificationScheduler.shared.schedulePickAlerts(events: events, picks: list, enabled: on) }
    }

    /// 提醒時間改了：下一場賽事提醒也要重排
    private func rescheduleAll() {
        rescheduleFavorites()
        if let ev = store.nextEvent { Task { await NotificationScheduler.shared.scheduleReminders(for: ev) } }
    }
}
