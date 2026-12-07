import Foundation
import WidgetKit

@MainActor
final class EventStore: ObservableObject {
    @Published private(set) var file: EventsFile?
    @Published private(set) var errorText: String?
    @Published private(set) var loading = false
    @Published private(set) var liveUpdatedAt: Date?
    /// 緯來 Twitch 直播狀態與影片（twitch.json）
    @Published private(set) var twitch: TwitchStatus?

    private var liveTask: Task<Void, Never>?
    /// 「場次-回合」第一次看到的時間，ESPN 沒給時鐘時拿來估回合開始
    private var roundSeen: [String: Date] = [:]

    private var cacheURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("events.json")
    }
    private var twitchCacheURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("twitch.json")
    }

    var nextEvent: FightEvent? { file?.nextEvent }

    init() {
        if let data = try? Data(contentsOf: cacheURL), let f = try? EventsDecoder.decode(data) {
            file = f
        }
        if let data = try? Data(contentsOf: twitchCacheURL), let t = try? TwitchStatus.decode(data) {
            twitch = t
        }
    }

    /// 讀 twitch.json；失敗就沿用上次的（排程還沒設金鑰時檔案不存在，按鈕照樣能用）
    func refreshTwitch() async {
        var req = URLRequest(url: Videoland.twitchDataURL)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let t = try? TwitchStatus.decode(data) else { return }
        twitch = t
        try? data.write(to: twitchCacheURL, options: .atomic)
    }

    func refresh() async {
        loading = true
        defer { loading = false }
        do {
            var req = URLRequest(url: AppConfig.dataURL)
            req.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
                throw URLError(.badServerResponse)
            }
            let f = try EventsDecoder.decode(data)
            file = f
            errorText = nil
            try? data.write(to: cacheURL, options: .atomic)
            WidgetCenter.shared.reloadAllTimelines()
            if let ev = nextEvent {
                await NotificationScheduler.shared.scheduleReminders(for: ev)
            }
            await NotificationScheduler.shared.scheduleFavoriteAlerts(file: f, favorites: FavoritesStore.saved())
        } catch {
            errorText = file == nil ? "載入失敗：\(error.localizedDescription)" : "離線中，顯示上次的資料"
        }
        await refreshTwitch()
        // 每次開 App 都直接問 ESPN 一次，拿到最新的比賽狀態與結果
        await refreshLive()
    }

    /// 直接讀 ESPN，把各場狀態、回合、結果蓋到目前的資料上。
    func refreshLive() async {
        guard var f = file, let updates = try? await LiveService.fetch() else { return }
        var changed = false
        for i in f.events.indices {
            guard let entry = updates[f.events[i].id] else { continue }
            let (evStatus, bouts) = entry
            f.events[i].status = evStatus
            for j in f.events[i].bouts.indices {
                guard let u = bouts[f.events[i].bouts[j].id] else { continue }
                f.events[i].bouts[j].status = u.status
                f.events[i].bouts[j].statusText = u.statusText
                f.events[i].bouts[j].round = u.round
                f.events[i].bouts[j].clock = u.clock
                f.events[i].bouts[j].winner = u.winner
                f.events[i].bouts[j].result = u.result
            }
            changed = true
        }
        if changed {
            file = f
            liveUpdatedAt = Date()
        }
        if let ev = nextEvent {
            await LiveActivityManager.sync(event: ev, roundStart: roundStart(for: ev))
        }
    }

    /// 估這回合幾點開始：ESPN 的時鐘是本回合已打時間（如 3:12），有就用，沒有就用第一次看到這回合的時間。
    private func roundStart(for ev: FightEvent) -> Date? {
        guard let b = ev.liveBout, let r = b.round else { return nil }
        let key = "\(b.id)-\(r)"
        let now = Date()
        if let clock = b.clock {
            let parts = clock.split(separator: ":").compactMap { Int($0) }
            if parts.count == 2 {
                let elapsed = parts[0] * 60 + parts[1]
                if elapsed > 0 && elapsed < 300 {
                    let start = now.addingTimeInterval(-Double(elapsed))
                    roundSeen[key] = start
                    return start
                }
            }
        }
        if roundSeen[key] == nil { roundSeen[key] = now }
        return roundSeen[key]
    }

    /// App 在前景時呼叫：比賽時段內每 60 秒更新一次，其他時間每 10 分鐘看一下要不要開始。
    func startLiveLoop() {
        liveTask?.cancel()
        liveTask = Task { [weak self] in
            while !Task.isCancelled {
                let live = self?.nextEvent?.isInLiveWindow() ?? false
                try? await Task.sleep(for: .seconds(live ? 60 : 600))
                if Task.isCancelled { break }
                if live { await self?.refreshLive(); await self?.refreshTwitch() } else { await self?.refresh() }
            }
        }
    }

    func stopLiveLoop() {
        liveTask?.cancel()
        liveTask = nil
    }
}
