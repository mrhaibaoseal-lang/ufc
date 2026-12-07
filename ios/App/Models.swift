import Foundation

struct EventsFile: Codable {
    let schemaVersion: Int
    let generatedAt: Date
    let sources: [String]
    let events: [FightEvent]
}

struct FightEvent: Codable, Identifiable {
    let id: String
    let name: String?
    let shortName: String?
    let startAt: Date?
    let mainCardAt: Date?
    let status: String
    let venue: Venue?
    let bouts: [Bout]

    var title: String { name ?? shortName ?? "UFC" }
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
    let status: String
    let statusText: String?
    let red: Fighter
    let blue: Fighter
    let winner: String?
    let odds: Odds?
}

struct Fighter: Codable {
    let id: String
    let name: String
    let record: String?
    let country: String?
}

struct Odds: Codable {
    let red: Int
    let blue: Int
    let books: Int?

    /// 去掉莊家抽水後的隱含勝率（紅角）
    var redProbability: Double {
        let r = Self.implied(red), b = Self.implied(blue)
        return r / (r + b)
    }

    static func implied(_ american: Int) -> Double {
        american < 0 ? Double(-american) / Double(-american + 100) : 100 / Double(american + 100)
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
