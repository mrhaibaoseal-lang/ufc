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
                // 收藏、戰卡（events.json 或年份檔）有變就重排「收藏選手出賽」提醒
                .onChange(of: favorites.list) { _, _ in rescheduleFavorites() }
                .onChange(of: store.file?.generatedAt) { _, _ in rescheduleFavorites() }
                .onChange(of: history.upcoming.map { "\($0.id)\($0.startAt?.timeIntervalSince1970 ?? 0)" }) { _, _ in rescheduleFavorites() }
                .task { await history.load(HistoryStore.thisYear); await history.load(HistoryStore.thisYear + 1) }
                .task { await search.refresh() }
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

    private func rescheduleFavorites() {
        let events = history.upcomingMerged(with: store.file)
        let list = favorites.list
        Task { await NotificationScheduler.shared.scheduleFavoriteAlerts(events: events, favorites: list) }
    }
}
