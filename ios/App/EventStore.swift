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

    /// 這次更新沒連上（顯示離線提示，資料用上次下載的）
    @Published private(set) var offline = false

    var nextEvent: FightEvent? { file?.nextEvent }

    init() {
        // 離線快取：最後一份 events.json，沒網路也能看戰卡與倒數
        if let data = LocalStore.read("events.json"), let f = try? EventsDecoder.decode(data) {
            file = f
        }
        if let data = LocalStore.read("twitch.json"), let t = try? TwitchStatus.decode(data) {
            twitch = t
        }
    }

    /// 讀 twitch.json；失敗就沿用上次的（排程還沒設金鑰時檔案不存在，按鈕照樣能用）
    func refreshTwitch() async {
        guard let data = await LocalStore.download(Videoland.twitchDataURL),
              let t = try? TwitchStatus.decode(data) else { return }
        twitch = t
        LocalStore.write(data, "twitch.json")
    }

    /// 連得上但資料格式壞掉或是空的（顯示「資料暫時有問題」而不是「離線中」）
    @Published private(set) var badData = false
    private var refreshing = false

    func refresh() async {
        // 回到前景、下拉、排程迴圈可能同時觸發，同一時間只跑一次
        guard !refreshing else { return }
        refreshing = true
        loading = true
        defer { loading = false; refreshing = false }

        guard let data = await LocalStore.download(AppConfig.dataURL) else {
            offline = true
            badData = false
            errorText = file == nil ? "連不上資料伺服器，請確認網路後重試" : nil
            return  // 沒網路就不必再打 Twitch／ESPN
        }
        // 格式壞掉或沒有任何戰卡：不蓋掉手上的舊資料
        guard let f = try? EventsDecoder.decode(data), f.events.contains(where: { !$0.bouts.isEmpty }) else {
            offline = true
            badData = true
            errorText = file == nil ? "賽事資料暫時有問題，稍後再試" : nil
            return
        }
        file = f
        errorText = nil
        offline = false
        badData = false
        LocalStore.write(data, "events.json")
        WidgetCenter.shared.reloadAllTimelines()
        if let ev = nextEvent {
            await NotificationScheduler.shared.scheduleReminders(for: ev)
        }
        await refreshTwitch()
        // 每次開 App 都直接問 ESPN 一次，拿到最新的比賽狀態與結果
        await refreshLive()
    }

    /// 直接讀 ESPN，把各場狀態、回合、結果蓋到目前的資料上。
    func refreshLive() async {
        guard file != nil, let updates = try? await LiveService.fetch(), var f = file else { return }
        // 上面 await 期間 refresh() 可能已換上新的 events.json：用最新的 file 再套即時資料，不把新資料蓋回舊的
        var changed = false
        for i in f.events.indices {
            guard let entry = updates[f.events[i].id] else { continue }
            let (evStatus, bouts) = entry
            if !(f.events[i].status == "post" && evStatus == "pre") { f.events[i].status = evStatus }
            for j in f.events[i].bouts.indices {
                guard let u = bouts[f.events[i].bouts[j].id] else { continue }
                // 已經有結果的場次，不被 ESPN 暫時回的 pre／空資料蓋掉
                if f.events[i].bouts[j].status == "post", u.status != "post" { continue }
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

    /// App 在前景時呼叫：有場次在打每 15 秒更新、比賽時段其他時間每 30 秒，其他時間每 10 分鐘看一下要不要開始。
    /// Twitch 狀態維持約每 60 秒查一次。
    func startLiveLoop() {
        liveTask?.cancel()
        liveTask = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                let ev = self?.nextEvent
                let inWindow = ev?.isInLiveWindow() ?? false
                let fighting = ev?.liveBout != nil
                try? await Task.sleep(for: .seconds(fighting ? 15 : (inWindow ? 30 : 600)))
                if Task.isCancelled { break }
                if inWindow {
                    tick += 1
                    await self?.refreshLive()
                    if tick % (fighting ? 4 : 2) == 0 { await self?.refreshTwitch() }
                } else {
                    tick = 0
                    await self?.refresh()
                }
            }
        }
    }

    func stopLiveLoop() {
        liveTask?.cancel()
        liveTask = nil
    }
}
