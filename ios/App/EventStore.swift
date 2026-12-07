import Foundation

@MainActor
final class EventStore: ObservableObject {
    static let dataURL = URL(string: "https://raw.githubusercontent.com/mrhaibaoseal-lang/ufc/data/events.json")!

    @Published private(set) var file: EventsFile?
    @Published private(set) var errorText: String?
    @Published private(set) var loading = false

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
