import Foundation
import UserNotifications

final class NotificationScheduler {
    static let shared = NotificationScheduler()
    private let center = UNUserNotificationCenter.current()

    @discardableResult
    func requestPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// 賽前 1 天、主卡前 30 分、早場開打、主卡開打。後三則點了直接開 Twitch 看緯來。每次重新排，賽程改期會自動跟著改。
    func scheduleReminders(for event: FightEvent) async {
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized else { return }
        let prefix = "event-\(event.id)-"
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)

        let headline = event.mainEvent.map { "\($0.red.name) vs \($0.blue.name)" } ?? event.title
        // 第 4 欄 true = 點通知直接開 Twitch 看緯來
        let watch = "點這裡在 Twitch 看緯來"
        var items: [(String, Date, String, Bool)] = []
        if let start = event.startAt {
            items.append(("1d", start.addingTimeInterval(-86_400), "明天開打：\(headline)，早場 \(TW.time(start))", false))
        }
        if let main = event.mainCardAt {
            items.append(("main30", main.addingTimeInterval(-1_800), "主卡 30 分鐘後開始：\(headline)。\(watch)", true))
        }
        if let start = event.startAt, start != event.mainCardAt {
            items.append(("start", start, "早場開打了！\(watch)", true))
        }
        if let main = event.mainCardAt {
            items.append(("main", main, "主卡開打：\(headline)！\(watch)", true))
        }
        for (key, date, body, opensTwitch) in items where date > Date() {
            await add(id: prefix + key, title: event.title, body: body, at: date,
                      openURL: opensTwitch ? Videoland.liveAppURL.absoluteString : nil)
        }
    }

    func scheduleTest(after seconds: TimeInterval = 10) async {
        await add(id: "test-\(UUID().uuidString)", title: "Octagon Alert", body: "測試通知：提醒功能正常 🥊",
                  at: Date().addingTimeInterval(seconds))
    }

    func pendingCount() async -> Int {
        await center.pendingNotificationRequests().count
    }

    private func add(id: String, title: String, body: String, at date: Date, openURL: String? = nil) async {
        let content = UNMutableNotificationContent()
        if let openURL { content.userInfo = ["openURL": openURL] }
        content.title = title
        content.body = body
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}
