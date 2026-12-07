import Foundation
import UserNotifications

final class NotificationScheduler {
    static let shared = NotificationScheduler()
    private let center = UNUserNotificationCenter.current()

    @discardableResult
    func requestPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// 賽前 1 天、主卡開始前 30 分各一則。每次重新排，賽程改期會自動跟著改。
    func scheduleReminders(for event: FightEvent) async {
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized else { return }
        let prefix = "event-\(event.id)-"
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)

        let headline = event.mainEvent.map { "\($0.red.name) vs \($0.blue.name)" } ?? event.title
        var items: [(String, Date, String)] = []
        if let start = event.startAt {
            items.append(("1d", start.addingTimeInterval(-86_400), "明天開打：\(headline)，早場 \(TW.time(start))"))
        }
        if let main = event.mainCardAt {
            items.append(("main30", main.addingTimeInterval(-1_800), "主卡 30 分鐘後開始：\(headline)"))
        }
        for (key, date, body) in items where date > Date() {
            await add(id: prefix + key, title: event.title, body: body, at: date)
        }
    }

    func scheduleTest(after seconds: TimeInterval = 10) async {
        await add(id: "test-\(UUID().uuidString)", title: "Octagon Alert", body: "測試通知：提醒功能正常 🥊",
                  at: Date().addingTimeInterval(seconds))
    }

    func pendingCount() async -> Int {
        await center.pendingNotificationRequests().count
    }

    private func add(id: String, title: String, body: String, at date: Date) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}

enum TW {
    static let zone = TimeZone(identifier: "Asia/Taipei")!

    static func time(_ d: Date) -> String { fmt("M/d（EEE）HH:mm").string(from: d) }
    static func short(_ d: Date) -> String { fmt("HH:mm").string(from: d) }
    static func seconds(_ d: Date) -> String { fmt("HH:mm:ss").string(from: d) }

    private static func fmt(_ pattern: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_Hant_TW")
        f.timeZone = zone
        f.dateFormat = pattern
        return f
    }
}
