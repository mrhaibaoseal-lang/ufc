import Foundation

struct EventsFile: Codable {
    let schemaVersion: Int
    let generatedAt: Date
    let sources: [String]
    var events: [FightEvent]
}

struct FightEvent: Codable, Identifiable {
    let id: String
    let name: String?
    let shortName: String?
    let startAt: Date?
    let mainCardAt: Date?
    var status: String
    let venue: Venue?
    var bouts: [Bout]
    let posterUrl: String?
    let thumbUrl: String?

    var title: String { name ?? shortName ?? "UFC" }

    /// 正在打的那場（ESPN 狀態 in）
    var liveBout: Bout? { bouts.last { $0.status == "in" } ?? bouts.first { $0.status == "in" } }

    /// 開打前 15 分到主卡後 6 小時之間，或已經有場次在打
    func isInLiveWindow(_ now: Date = Date()) -> Bool {
        if status == "in" || bouts.contains(where: { $0.status == "in" }) { return true }
        guard status != "post", let start = startAt, let main = mainCardAt else { return false }
        return now >= start.addingTimeInterval(-900) && now <= main.addingTimeInterval(6 * 3600)
    }
    var mainEvent: Bout? { bouts.first }

    /// 依開打時間分組：主卡、副卡、早場
    var segments: [(key: String, bouts: [Bout])] {
        ["main", "prelims", "early_prelims"].compactMap { key in
            let list = bouts.filter { $0.segment == key }
            return list.isEmpty ? nil : (key, list)
        }
    }
}

struct Venue: Codable {
    let name: String?
    let city: String?
    let state: String?
    let country: String?

    var text: String {
        [name, city, country].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

struct Bout: Codable, Identifiable {
    let id: String
    let order: Int
    let segment: String
    let weightClass: String?
    let rounds: Int?
    let titleFight: Bool?
    let scheduledAt: Date?
    var status: String
    var statusText: String?
    let red: Fighter
    let blue: Fighter
    var winner: String?
    var round: Int?
    var clock: String?
    var result: BoutResult?
    let odds: Odds?
}

struct BoutResult: Codable, Equatable {
    var method: String?
    var round: Int?
    var time: String?
    var scores: [String]?

    var methodText: String? {
        switch method {
        case "KO/TKO": return "KO/TKO"
        case "Submission": return "降服"
        case "Decision": return "判定"
        case "DQ": return "取消資格"
        case "Draw": return "平手"
        case "No Contest": return "無效比賽"
        default: return method
        }
    }

    /// 例：「KO/TKO · 第 2 回合 4:58」「判定 · 30-27, 29-28, 29-28」
    var summary: String {
        var parts: [String] = []
        if let m = methodText { parts.append(m) }
        if method == "Decision", let s = scores, !s.isEmpty {
            parts.append(s.map { sc in
                let n = sc.split(separator: "-").compactMap { Int($0) }
                return n.count == 2 && n[0] < n[1] ? "\(n[1])-\(n[0])" : sc
            }.joined(separator: ", "))
        } else if let r = round {
            parts.append("第 \(r) 回合" + (time.map { " \($0)" } ?? ""))
        }
        return parts.joined(separator: " · ")
    }
}

struct Fighter: Codable, Hashable {
    let id: String
    let name: String
    let record: String?
    let country: String?
    let headshotUrl: String?
}

struct Odds: Codable {
    let red: Int
    let blue: Int
    let books: Int?

    /// 去掉莊家抽水後的隱含勝率（紅角）
    var redProbability: Double {
        let r = Self.implied(red), b = Self.implied(blue)
        return r + b > 0 ? r / (r + b) : 0.5
    }

    /// 美式賠率 → 隱含機率。-100～+100 之間不是合法賠率（0 會除以零），當 0.5
    static func implied(_ american: Int) -> Double {
        if american <= -100 { return Double(-american) / Double(-american + 100) }
        if american >= 100 { return 100 / Double(american + 100) }
        return 0.5
    }
}

enum SegmentName {
    static func text(_ key: String) -> String {
        switch key {
        case "main": return "主卡"
        case "prelims": return "副卡"
        default: return "早場"
        }
    }
}

/// 量級中文：ESPN 給英文（女子量級前面有 "W "）
enum WeightClassName {
    static func zh(_ s: String?) -> String? {
        guard let s, !s.isEmpty else { return s }
        var name = s
        var women = false
        for p in ["W ", "Women's ", "Womens "] where name.hasPrefix(p) {
            name = String(name.dropFirst(p.count)); women = true
        }
        let map: [String: String] = [
            "strawweight": "草量級", "flyweight": "蠅量級", "bantamweight": "雛量級",
            "featherweight": "羽量級", "lightweight": "輕量級", "welterweight": "次中量級",
            "middleweight": "中量級", "light heavyweight": "輕重量級", "heavyweight": "重量級",
            "catchweight": "協議體重", "catch weight": "協議體重", "open weight": "無差別級",
        ]
        guard let zh = map[name.lowercased().trimmingCharacters(in: .whitespaces)] else { return s }
        return (women ? "女子" : "") + zh
    }
}

// MARK: - 寬鬆解碼
// 資料來源（ESPN 經 pipeline）改版、少欄位或型別變了時：能補預設值的補預設值，
// 單一賽事／場次壞掉只略過那一筆，不讓整份 events.json 解不開而整頁空白。
// 寫在 extension 裡，保留自動產生的成員初始化器。

extension EventsFile {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = c.soft(Int.self, .schemaVersion) ?? 1
        generatedAt = c.soft(Date.self, .generatedAt) ?? Date(timeIntervalSince1970: 0)
        sources = c.soft([String].self, .sources) ?? []
        events = c.lossy(FightEvent.self, .events)
    }
}

extension FightEvent {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = c.soft(String.self, .name)
        shortName = c.soft(String.self, .shortName)
        startAt = c.soft(Date.self, .startAt)
        mainCardAt = c.soft(Date.self, .mainCardAt)
        status = c.soft(String.self, .status) ?? "pre"
        venue = c.soft(Venue.self, .venue)
        bouts = c.lossy(Bout.self, .bouts)
        posterUrl = c.soft(String.self, .posterUrl)
        thumbUrl = c.soft(String.self, .thumbUrl)
    }
}

extension Bout {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        red = try c.decode(Fighter.self, forKey: .red)
        blue = try c.decode(Fighter.self, forKey: .blue)
        order = c.soft(Int.self, .order) ?? 99
        segment = c.soft(String.self, .segment) ?? "main"
        weightClass = c.soft(String.self, .weightClass)
        rounds = c.soft(Int.self, .rounds)
        titleFight = c.soft(Bool.self, .titleFight)
        scheduledAt = c.soft(Date.self, .scheduledAt)
        status = c.soft(String.self, .status) ?? "pre"
        statusText = c.soft(String.self, .statusText)
        winner = c.soft(String.self, .winner)
        round = c.soft(Int.self, .round)
        clock = c.soft(String.self, .clock)
        result = c.soft(BoutResult.self, .result)
        odds = c.soft(Odds.self, .odds)
    }
}

extension Fighter {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = c.soft(String.self, .name) ?? "TBA"
        record = c.soft(String.self, .record)
        country = c.soft(String.self, .country)
        headshotUrl = c.soft(String.self, .headshotUrl)
    }
}

extension BoutResult {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        method = c.soft(String.self, .method)
        round = c.soft(Int.self, .round)
        time = c.soft(String.self, .time)
        scores = c.soft([String].self, .scores)
    }
}
