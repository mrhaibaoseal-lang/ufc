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

/// 陣列裡有一筆格式壞掉就只略過那一筆，不讓整份檔案解不開（資料來源改版時 App 不會整頁空白）。
struct Lossy<Element: Decodable>: Decodable {
    let items: [Element]
    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        var out: [Element] = []
        while !c.isAtEnd {
            if let e = try? c.decode(Element.self) { out.append(e) } else { _ = try? c.decode(Skip.self) }
        }
        items = out
    }
    /// 吃掉一筆任何型別的值，讓游標往下走
    private struct Skip: Decodable { init(from decoder: Decoder) throws { _ = try? decoder.singleValueContainer() } }
}

extension KeyedDecodingContainer {
    /// 欄位不見、是 null 或型別不對都回 nil，不丟錯
    func soft<T: Decodable>(_ type: T.Type, _ key: Key) -> T? {
        do { return try decodeIfPresent(type, forKey: key) } catch { return nil }
    }
    /// 陣列欄位：壞掉的元素略過；整個欄位不見或不是陣列回空陣列
    func lossy<T: Decodable>(_ type: T.Type, _ key: Key) -> [T] {
        soft(Lossy<T>.self, key)?.items ?? []
    }
}

enum TW {
    static let zone = TimeZone(identifier: "Asia/Taipei") ?? TimeZone(secondsFromGMT: 8 * 3600) ?? .current

    static func time(_ d: Date) -> String { fmt("M/d（EEE）HH:mm").string(from: d) }
    static func short(_ d: Date) -> String { fmt("HH:mm").string(from: d) }
    static func date(_ d: Date) -> String { fmt("yyyy/M/d").string(from: d) }
    static func monthDay(_ d: Date) -> String { fmt("M/d").string(from: d) }
    static func weekday(_ d: Date) -> String { fmt("EEE").string(from: d) }
    static func day(_ d: Date) -> String { fmt("d").string(from: d) }
    static func seconds(_ d: Date) -> String { fmt("HH:mm:ss").string(from: d) }

    /// DateFormatter 建立很貴，同一個格式只建一次（只在主執行緒或小工具單一執行緒用，加鎖保險）
    private static let lock = NSLock()
    private static var cache: [String: DateFormatter] = [:]

    private static func fmt(_ pattern: String) -> DateFormatter {
        lock.lock(); defer { lock.unlock() }
        if let f = cache[pattern] { return f }
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_Hant_TW")
        f.timeZone = zone
        f.dateFormat = pattern
        cache[pattern] = f
        return f
    }
}

extension EventsFile {
    /// 下一場（或正在打的）賽事；全部打完時退回最近打完的那場（賽後回顧），沒有賽事回 nil
    var nextEvent: FightEvent? {
        let now = Date()
        return events
            .filter { !$0.bouts.isEmpty && $0.status != "post" && ($0.mainCardAt ?? now) > now.addingTimeInterval(-8 * 3600) }
            .sorted { ($0.startAt ?? .distantFuture) < ($1.startAt ?? .distantFuture) }
            .first ?? events.filter { !$0.bouts.isEmpty }.max { ($0.startAt ?? .distantPast) < ($1.startAt ?? .distantPast) }
    }
}
