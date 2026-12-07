import Foundation

/// 比賽進行中直接讀 ESPN 公開 scoreboard，更新各場狀態、回合與結果。
/// 只更新已在 events.json 裡的賽事與場次（用 ESPN 的 id 對應）。
enum LiveService {
    static let url = URL(string: "https://site.api.espn.com/apis/site/v2/sports/mma/ufc/scoreboard")!

    struct Update {
        var status: String
        var statusText: String?
        var round: Int?
        var clock: String?
        var winner: String?
        var result: BoutResult?
    }

    /// 回傳 [eventId: (eventStatus, [boutId: Update])]
    static func fetch() async throws -> [String: (String, [String: Update])] {
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 20
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let board = try JSONDecoder().decode(Board.self, from: data)
        var out: [String: (String, [String: Update])] = [:]
        for ev in board.events ?? [] {
            var bouts: [String: Update] = [:]
            for c in ev.competitions ?? [] {
                bouts[c.id] = update(from: c)
            }
            out[ev.id] = (ev.status?.type?.state ?? "pre", bouts)
        }
        return out
    }

    private static let methods: [(String, String)] = [
        ("decision", "Decision"), ("kotko", "KO/TKO"), ("tko", "KO/TKO"), ("ko", "KO/TKO"),
        ("submission", "Submission"), ("disqualif", "DQ"), ("dq", "DQ"), ("draw", "Draw"),
        ("no contest", "No Contest"),
    ]

    private static func update(from c: Competition) -> Update {
        let comps = (c.competitors ?? []).sorted { ($0.order ?? 9) < ($1.order ?? 9) }
        let state = c.status?.type?.state ?? "pre"
        var winner: String?
        if comps.first?.winner == true { winner = "red" } else if comps.count > 1, comps[1].winner == true { winner = "blue" }
        var result: BoutResult?
        if state == "post" {
            var method: String?
            for d in c.details ?? [] {
                let t = (d.type?.text ?? "").lowercased()
                guard t.hasPrefix("unofficial winner") || t.hasPrefix("official winner") || t.contains("draw") else { continue }
                method = methods.first { t.contains($0.0) }?.1
                if method != nil { break }
            }
            var scores: [String]?
            if comps.count == 2,
               let a = comps[0].linescores?.first?.linescores,
               let b = comps[1].linescores?.first?.linescores, !a.isEmpty {
                scores = zip(a, b).map { "\(Int($0.value ?? 0))-\(Int($1.value ?? 0))" }
            }
            result = BoutResult(method: method, round: c.status?.period, time: c.status?.displayClock, scores: scores)
        }
        return Update(status: state, statusText: c.status?.type?.shortDetail, round: c.status?.period,
                      clock: c.status?.displayClock, winner: winner, result: result)
    }

    // MARK: - ESPN 最小解碼結構

    private struct Board: Decodable { let events: [Event]? }
    private struct Event: Decodable {
        let id: String
        let status: Status?
        let competitions: [Competition]?
    }
    private struct Competition: Decodable {
        let id: String
        let status: Status?
        let competitors: [Competitor]?
        let details: [Detail]?
    }
    private struct Status: Decodable {
        let period: Int?
        let displayClock: String?
        let type: StatusType?
    }
    private struct StatusType: Decodable {
        let state: String?
        let shortDetail: String?
    }
    private struct Competitor: Decodable {
        let order: Int?
        let winner: Bool?
        let linescores: [Line]?
    }
    private struct Line: Decodable {
        let value: Double?
        let linescores: [Line]?
    }
    private struct Detail: Decodable {
        let type: DetailType?
    }
    private struct DetailType: Decodable { let text: String? }
}
