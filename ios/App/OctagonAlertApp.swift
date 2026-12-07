import SwiftUI

@main
struct OctagonAlertApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = EventStore()
    @StateObject private var favorites = FavoritesStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(favorites)
                .onChange(of: favorites.list) { _, list in
                    // 收藏有變就重排「收藏選手出賽」提醒
                    Task { await NotificationScheduler.shared.scheduleFavoriteAlerts(file: store.file, favorites: list) }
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
}
