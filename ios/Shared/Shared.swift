import Foundation

enum AppConfig {
    static let dataURL = URL(string: "https://raw.githubusercontent.com/mrhaibaoseal-lang/ufc/data/events.json")!
}

enum EventsDecoder {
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

enum TW {
    static let zone = TimeZone(identifier: "Asia/Taipei")!

    static func time(_ d: Date) -> String { fmt("M/d（EEE）HH:mm").string(from: d) }
    static func short(_ d: Date) -> String { fmt("HH:mm").string(from: d) }
    static func date(_ d: Date) -> String { fmt("yyyy/M/d").string(from: d) }
    static func monthDay(_ d: Date) -> String { fmt("M/d").string(from: d) }
    static func weekday(_ d: Date) -> String { fmt("EEE").string(from: d) }
    static func day(_ d: Date) -> String { fmt("d").string(from: d) }
    static func seconds(_ d: Date) -> String { fmt("HH:mm:ss").string(from: d) }

    private static func fmt(_ pattern: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_Hant_TW")
        f.timeZone = zone
        f.dateFormat = pattern
        return f
    }
}

extension EventsFile {
    /// 下一場（或正在打的）賽事
    var nextEvent: FightEvent? {
        let now = Date()
        return events
            .filter { $0.status != "post" && ($0.mainCardAt ?? now) > now.addingTimeInterval(-8 * 3600) }
            .sorted { ($0.startAt ?? .distantFuture) < ($1.startAt ?? .distantFuture) }
            .first ?? events.first
    }
}
