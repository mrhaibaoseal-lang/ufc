import SwiftUI

/// 自訂提醒時間（提前幾分鐘；0 = 關閉）。存 UserDefaults，通知排程直接讀。
struct ReminderPrefs: Codable, Equatable {
    var dayBefore: Int = 1440      // 賽前提醒（早場前），0 = 關
    var mainBefore: Int = 30       // 主卡前
    var startAlert: Bool = true    // 早場開打當下
    var mainAlert: Bool = true     // 主卡開打當下
    var favFighterBefore: Int = 15 // 收藏選手出賽前
    var boutBefore: Int = 15       // 收藏單場前

    private static let key = "reminderPrefs.v1"
    nonisolated static func load() -> ReminderPrefs {
        guard let d = UserDefaults.standard.data(forKey: key),
              let p = try? JSONDecoder().decode(ReminderPrefs.self, from: d) else { return ReminderPrefs() }
        return p
    }
    func save() {
        if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: Self.key) }
    }

    static func label(_ minutes: Int) -> String {
        if minutes == 0 { return "關閉" }
        if minutes % 1440 == 0 { return "\(minutes / 1440) 天前" }
        if minutes % 60 == 0 { return "\(minutes / 60) 小時前" }
        return "\(minutes) 分鐘前"
    }
    static let dayOptions = [0, 360, 720, 1440, 2880]
    static let minuteOptions = [0, 5, 10, 15, 30, 60, 120]
}

@MainActor
final class ReminderPrefsStore: ObservableObject {
    @Published var prefs = ReminderPrefs.load() { didSet { prefs.save() } }
}

/// 收藏的單場比賽（本機）。快照名字，戰卡暫時查不到時列表也能顯示。
struct FavoriteBout: Codable, Identifiable, Hashable {
    let id: String
    var eventId: String
    var eventTitle: String
    var redName: String
    var blueName: String
    var addedAt: Date
}

private let favoriteBoutsKey = "favoriteBouts.v1"

@MainActor
final class FavoriteBoutsStore: ObservableObject {
    @Published private(set) var list: [FavoriteBout] = []
    init() { list = Self.saved() }

    nonisolated static func saved() -> [FavoriteBout] {
        guard let d = UserDefaults.standard.data(forKey: favoriteBoutsKey),
              let l = try? JSONDecoder().decode([FavoriteBout].self, from: d) else { return [] }
        return l
    }
    func contains(_ id: String) -> Bool { list.contains { $0.id == id } }
    func toggle(_ b: Bout, in event: FightEvent?) {
        if contains(b.id) {
            list.removeAll { $0.id == b.id }
        } else {
            list.insert(FavoriteBout(id: b.id, eventId: event?.id ?? "", eventTitle: event?.title ?? "",
                                     redName: b.red.name, blueName: b.blue.name, addedAt: Date()), at: 0)
        }
        if let d = try? JSONEncoder().encode(list) { UserDefaults.standard.set(d, forKey: favoriteBoutsKey) }
    }
    func remove(at offsets: IndexSet) {
        list.remove(atOffsets: offsets)
        if let d = try? JSONEncoder().encode(list) { UserDefaults.standard.set(d, forKey: favoriteBoutsKey) }
    }
}

/// 戰卡列與詳情頁共用的收藏單場星星
struct BoutStarButton: View {
    let bout: Bout
    var event: FightEvent? = nil
    @EnvironmentObject var favBouts: FavoriteBoutsStore
    @EnvironmentObject var history: HistoryStore
    @EnvironmentObject var store: EventStore

    var body: some View {
        let on = favBouts.contains(bout.id)
        Button {
            let ev = event ?? history.upcomingMerged(with: store.file).first { $0.bouts.contains { $0.id == bout.id } }
            favBouts.toggle(bout, in: ev)
            if !on { Task { _ = await NotificationScheduler.shared.requestPermission() } }
        } label: {
            Image(systemName: on ? "bell.fill" : "bell")
                .font(.subheadline)
                .foregroundStyle(on ? Color.octGold : Color.ink3)
                .frame(width: 32, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(on ? "取消收藏這場" : "收藏這場並提醒")
    }
}
