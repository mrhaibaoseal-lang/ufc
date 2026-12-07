import Foundation

@MainActor
final class EventStore: ObservableObject {
    static let dataURL = URL(string: "https://raw.githubusercontent.com/mrhaibaoseal-lang/ufc/data/events.json")!

    @Published private(set) var file: EventsFile?
    @Published private(set) var errorText: String?
    @Published private(set) var loading = false
    @Published private(set) var liveUpdatedAt: Date?

    private var liveTask: Task<Void, Never>?

    private var cacheURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("events.json")
    }

    var nextEvent: FightEvent? {
        let now = Date()
        return file?.events
            .filter { $0.status != "post" && ($0.mainCardAt ?? now) > now.addingTimeInterval(-8 * 3600) }
            .sorted { ($0.startAt ?? .distantFuture) < ($1.startAt ?? .distantFuture) }
            .first ?? file?.events.first
    }

    init() {
        if let data = try? Data(contentsOf: cacheURL), let f = try? Self.decode(data) {
            file = f
        }
    }

    func refresh() async {
        loading = true
        defer { loading = false }
        do {
            var req = URLRequest(url: Self.dataURL)
            req.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
                throw URLError(.badServerResponse)
            }
            let f = try Self.decode(data)
            file = f
            errorText = nil
            try? data.write(to: cacheURL, options: .atomic)
            if let ev = nextEvent {
                await NotificationScheduler.shared.scheduleReminders(for: ev)
            }
        } catch {
            errorText = file == nil ? "載入失敗：\(error.localizedDescription)" : "離線中，顯示上次的資料"
        }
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
    }

    /// App 在前景時呼叫：比賽時段內每 60 秒更新一次，其他時間每 10 分鐘看一下要不要開始。
    func startLiveLoop() {
        liveTask?.cancel()
        liveTask = Task { [weak self] in
            while !Task.isCancelled {
                let live = self?.nextEvent?.isInLiveWindow() ?? false
                try? await Task.sleep(for: .seconds(live ? 60 : 600))
                if Task.isCancelled { break }
                if live { await self?.refreshLive() } else { await self?.refresh() }
            }
        }
    }

    func stopLiveLoop() {
        liveTask?.cancel()
        liveTask = nil
    }

    static func decode(_ data: Data) throws -> EventsFile {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .custom { d in
            let s = try d.singleValueContainer().decode(String.self)
            if let date = parseDate(s) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: d.codingPath, debugDescription: "bad date \(s)"))
        }
        return try dec.decode(EventsFile.self, from: data)
    }

    /// ESPN 有時給 "2026-12-13T02:00Z"（沒有秒），ISO8601DateFormatter 預設不收，所以自己補。
    static func parseDate(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        if let d = f.date(from: s) { return d }
        if s.hasSuffix("Z"), s.count == 17 { return f.date(from: String(s.dropLast()) + ":00Z") }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s)
    }
}
