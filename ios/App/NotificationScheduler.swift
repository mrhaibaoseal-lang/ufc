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
        let prefs = ReminderPrefs.load()
        var items: [(String, Date, String, Bool)] = []
        if let start = event.startAt, prefs.dayBefore > 0 {
            let lead = ReminderPrefs.label(prefs.dayBefore)
            items.append(("1d", start.addingTimeInterval(-Double(prefs.dayBefore) * 60), "\(lead)開打：\(headline)，早場 \(TW.time(start))", false))
        }
        if let main = event.mainCardAt, prefs.mainBefore > 0 {
            items.append(("main30", main.addingTimeInterval(-Double(prefs.mainBefore) * 60), "主卡 \(prefs.mainBefore) 分鐘後開始：\(headline)。\(watch)", true))
        }
        if let start = event.startAt, start != event.mainCardAt, prefs.startAlert {
            items.append(("start", start, "早場開打了！\(watch)", true))
        }
        if let main = event.mainCardAt, prefs.mainAlert {
            items.append(("main", main, "主卡開打：\(headline)！\(watch)", true))
        }
        for (key, date, body, opensTwitch) in items where date > Date() {
            await add(id: prefix + key, title: event.title, body: body, at: date,
                      openURL: opensTwitch ? Videoland.liveAppURL.absoluteString : nil)
        }
    }

    /// 收藏選手出賽：他所在卡別（主卡／副卡／早場）開打前 15 分鐘提醒，點了開 Twitch 看緯來。
    /// 收藏有變動或戰卡更新時整批重排，換對手、改期、取消收藏都會跟著變。
    func scheduleFavoriteAlerts(events: [FightEvent], favorites: [FavoriteFighter]) async {
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized else { return }
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("fav-") }
        center.removePendingNotificationRequests(withIdentifiers: old)
        guard !favorites.isEmpty else { return }
        let starred = Set(FavoriteBoutsStore.saved().map(\.id))
        let favIDs = Set(favorites.map(\.id))
        var count = 0
        for ev in events where ev.status != "post" {
            for b in ev.bouts where b.status == "pre" {
                let mine = [b.red, b.blue].filter { favIDs.contains($0.id) }
                guard !mine.isEmpty, let start = b.scheduledAt ?? ev.startAt else { continue }
                let prefs = ReminderPrefs.load()
                guard prefs.favFighterBefore > 0, !starred.contains(b.id) else { continue }
                let at = start.addingTimeInterval(-Double(prefs.favFighterBefore) * 60)
                guard at > Date(), count < 20 else { continue }
                let names = mine.map(\.name).joined(separator: "、")
                let seg = SegmentName.text(b.segment)
                let body = "⭐ 你收藏的 \(names) 今天出賽：\(b.red.name) vs \(b.blue.name)。\(seg) \(TW.short(start)) 開打，點這裡在 Twitch 看緯來"
                await add(id: "fav-\(b.id)", title: ev.title, body: body, at: at,
                          openURL: Videoland.liveAppURL.absoluteString)
                count += 1
            }
        }
    }

    /// 收藏單場：該場開打前 N 分鐘提醒。
    func scheduleBoutAlerts(events: [FightEvent], bouts: [FavoriteBout]) async {
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized else { return }
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("bout-") }
        center.removePendingNotificationRequests(withIdentifiers: old)
        let prefs = ReminderPrefs.load()
        guard prefs.boutBefore > 0 else { return }
        let ids = Set(bouts.map(\.id))
        var count = 0
        for ev in events where ev.status != "post" {
            for b in ev.bouts where b.status == "pre" && ids.contains(b.id) {
                guard let start = b.scheduledAt ?? ev.startAt, count < 20 else { continue }
                let at = start.addingTimeInterval(-Double(prefs.boutBefore) * 60)
                guard at > Date() else { continue }
                let body = "🔔 你收藏的這場 \(prefs.boutBefore) 分鐘後開打：\(b.red.name) vs \(b.blue.name)（\(SegmentName.text(b.segment)) \(TW.short(start))），點這裡在 Twitch 看緯來"
                await add(id: "bout-\(b.id)", title: ev.title, body: body, at: at,
                          openURL: Videoland.liveAppURL.absoluteString)
                count += 1
            }
        }
    }

    /// 籠邊預言家：最近 3 場賽事早場前 2 小時提醒下注（寫出已預測幾場），
    /// 有預測的賽事主卡後 5 小時提醒回來看結算。側載沒有推播，全部是本機通知。
    func schedulePickAlerts(events: [FightEvent], picks: [Pick], enabled: Bool) async {
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized else { return }
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("pick-") }
        center.removePendingNotificationRequests(withIdentifiers: old)
        guard enabled else { return }
        let byEvent = Dictionary(grouping: picks, by: \.eventId)
        let now = Date()
        for ev in events.filter({ $0.status == "pre" && ($0.startAt ?? .distantPast) > now }).prefix(3) {
            guard let start = ev.startAt, !ev.bouts.isEmpty else { continue }
            let made = ev.bouts.filter { b in picks.contains { $0.id == b.id } }.count
            let at = start.addingTimeInterval(-2 * 3600)
            if at > now, made < ev.bouts.count {
                let body = made == 0
                    ? "🔮 籠邊預言家：戰卡 2 小時後開打，還沒預測。押冷門猜中有加分！"
                    : "🔮 籠邊預言家：戰卡 2 小時後開打，你已預測 \(made)/\(ev.bouts.count) 場，開打前都能改。"
                await add(id: "pick-open-\(ev.id)", title: ev.title, body: body, at: at)
            }
        }
        for ev in events where ev.status != "post" {
            guard let mine = byEvent[ev.id], !mine.isEmpty, let main = ev.mainCardAt ?? ev.startAt else { continue }
            let at = main.addingTimeInterval(5 * 3600)
            guard at > now else { continue }
            await add(id: "pick-result-\(ev.id)", title: ev.title,
                      body: "🔮 比賽打完了！打開 App 結算你預測的 \(mine.count) 場，看看命中率和連勝。", at: at)
        }
    }

    /// 解鎖成就徽章：2 秒後發本機通知（App 在前景也會跳）
    func notifyBadges(_ items: [(id: String, name: String, desc: String)]) async {
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized else { return }
        for it in items.prefix(5) {
            await add(id: "badge-\(it.id)", title: "🏅 解鎖徽章：\(it.name)", body: it.desc, at: Date().addingTimeInterval(2))
        }
    }

    /// 排名有變：馬上發一則本機通知（側載沒有推播，只能在 App 開著讀到新排名時發）
    func notifyRankChanges(_ lines: [(id: String, name: String, text: String)]) async {
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized else { return }
        for l in lines.prefix(10) {
            let content = UNMutableNotificationContent()
            content.title = "📈 \(l.name) 排名變動"
            content.body = l.text
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: "rank-\(l.id)-\(Int(Date().timeIntervalSince1970))", content: content, trigger: trigger))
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
