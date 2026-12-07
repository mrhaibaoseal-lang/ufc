import Foundation

/// 選手個人資料（ESPN common/v3 athletes/{id}）
struct FighterBio: Codable, Equatable {
    var id: String
    var name: String
    var nickname: String?
    var headshotUrl: String?
    var record: String?          // 37-11-0
    var koRecord: String?        // (T)KO 勝-敗，例 10-5
    var subRecord: String?       // 降服 勝-敗，例 22-4
    var height: String?          // 5' 10"
    var weight: String?          // 156 lbs
    var reach: String?           // 74"
    var age: Int?
    var dob: String?
    var country: String?
    var flagUrl: String?
    var association: String?
    var weightClass: String?
    var stance: String?
    var style: String?
    var active: Bool?

    var fighter: Fighter {
        Fighter(id: id, name: name, record: record, country: country, headshotUrl: headshotUrl ?? FighterBio.headshot(id))
    }

    static func headshot(_ id: String) -> String { "https://a.espncdn.com/i/headshots/mma/players/full/\(id).png" }
}

/// 戰史中的一場（ESPN core eventlog → competition / status / 對手 / 賽事）
struct FightEntry: Codable, Identifiable, Equatable {
    let id: String               // competition id
    var eventId: String
    var eventName: String?
    var date: Date?
    var opponentId: String?
    var opponentName: String?
    var played: Bool
    var outcome: String?         // W / L / D / NC，未打為 nil
    var methodRaw: String?       // ESPN 原文，例 "Decision - Unanimous"
    var round: Int?
    var clock: String?
    var weightClass: String?
    var format: String?          // "5 Rnd (5-5-5-5-5)"

    /// 方式（中文）：KO/TKO、降服、判定（一致）…
    var methodText: String? {
        guard let m = methodRaw?.lowercased(), !m.isEmpty else { return nil }
        if m.contains("decision") {
            if m.contains("split") { return "判定（分歧）" }
            if m.contains("majority") { return "判定（多數）" }
            if m.contains("unanimous") { return "判定（一致）" }
            return "判定"
        }
        if m.contains("submission") { return "降服" }
        if m.contains("ko") { return "KO/TKO" }
        if m.contains("dq") || m.contains("disqualif") { return "取消資格" }
        if m.contains("draw") { return "平手" }
        if m.contains("no contest") || m == "nc" { return "無效比賽" }
        return methodRaw
    }

    /// 近況點點裡的短標記
    var methodShort: String {
        guard let m = methodRaw?.lowercased() else { return "" }
        if m.contains("decision") { return "判" }
        if m.contains("submission") { return "降" }
        if m.contains("ko") { return "KO" }
        return ""
    }

    var summary: String {
        var parts: [String] = []
        if let m = methodText { parts.append(m) }
        if let r = round, methodRaw?.lowercased().contains("decision") != true {
            parts.append("第 \(r) 回合" + (clock.map { " \($0)" } ?? ""))
        }
        return parts.joined(separator: " · ")
    }
}

/// 一個選手頁需要的全部資料，存到 Caches/athletes/{id}.json，離線可看。
struct FighterProfile: Codable {
    var bio: FighterBio
    var fights: [FightEntry]          // 已載入的戰史（新到舊，含未打的下一場）
    var logRefs: [String]             // eventlog 全部 competition $ref（新到舊）
    var playedFlags: [Bool]
    var fetchedAt: Date

    var played: [FightEntry] { fights.filter(\.played) }
    var upcoming: FightEntry? { fights.first { !$0.played } }
    var hasMore: Bool { fights.count < logRefs.count }

    /// 目前連勝／連敗：例「3 連勝」
    var streakText: String? {
        let list = played.compactMap(\.outcome).filter { $0 == "W" || $0 == "L" }
        guard let first = list.first else { return nil }
        let n = list.prefix { $0 == first }.count
        return n >= 2 ? "\(n) 連\(first == "W" ? "勝" : "敗")" : nil
    }
}

enum AthleteService {
    private static let bioBase = "https://site.web.api.espn.com/apis/common/v3/sports/mma/athletes/"
    private static let coreBase = "https://sports.core.api.espn.com/v2/sports/mma/athletes/"
    static let firstBatch = 6
    static let pageSize = 10

    private static var dir: URL {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("athletes")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static func cached(_ id: String) -> FighterProfile? {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("\(id).json")) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(FighterProfile.self, from: data)
    }

    static func save(_ p: FighterProfile) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(p) {
            try? data.write(to: dir.appendingPathComponent("\(p.bio.id).json"), options: .atomic)
        }
    }

    /// 抓個人資料與最近幾場（下一場＋近 5 場）
    static func load(_ id: String, previous: FighterProfile?) async throws -> FighterProfile {
        async let bioJSON = json(bioBase + id)
        async let logJSON = json(coreBase + id + "/eventlog?limit=200")
        let bio = parseBio(try await bioJSON, id: id)
        let items = (((try? await logJSON)?["events"] as? [String: Any])?["items"] as? [[String: Any]]) ?? []
        // ref 與 played 一起取，缺 ref 的項目整筆略過，兩個陣列才會對齊
        let pairs = items.compactMap { item -> (String, Bool)? in
            guard let ref = (item["competition"] as? [String: Any])?["$ref"] as? String else { return nil }
            return (ref, (item["played"] as? Bool) ?? true)
        }
        let refs = pairs.map(\.0)
        let flags = pairs.map(\.1)
        // 已打完的場次不會變，沿用快取；未打的每次重抓
        let known = Dictionary((previous?.fights ?? []).filter(\.played).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let want = max(firstBatch, min(previous?.fights.count ?? 0, refs.count))
        let fights = await entries(refs: Array(refs.prefix(want)), flags: Array(flags.prefix(want)), athleteId: id, known: known)
        return FighterProfile(bio: bio, fights: fights, logRefs: refs, playedFlags: flags, fetchedAt: Date())
    }

    /// 「載入更多戰史」
    static func loadMore(_ p: FighterProfile) async -> FighterProfile {
        var p = p
        let start = p.fights.count
        let end = min(start + pageSize, p.logRefs.count)
        guard start < end else { return p }
        let flags = (start..<end).map { $0 < p.playedFlags.count ? p.playedFlags[$0] : true }
        let more = await entries(refs: Array(p.logRefs[start..<end]), flags: flags,
                                 athleteId: p.bio.id, known: [:])
        // 前一批有場次抓失敗時 start 會往回對到已有的場次：用 id 去重，不重複顯示
        let have = Set(p.fights.map(\.id))
        p.fights += more.filter { !have.contains($0.id) }
        return p
    }

    // MARK: - 解析

    private static func entries(refs: [String], flags: [Bool], athleteId: String, known: [String: FightEntry]) async -> [FightEntry] {
        await withTaskGroup(of: (Int, FightEntry?).self) { group in
            for (i, ref) in refs.enumerated() {
                let compId = compID(ref)
                if let k = known[compId] { group.addTask { (i, k) }; continue }
                let played = i < flags.count ? flags[i] : true
                group.addTask { (i, try? await entry(ref: ref, played: played, athleteId: athleteId)) }
            }
            var out: [(Int, FightEntry)] = []
            for await (i, e) in group { if let e { out.append((i, e)) } }
            return out.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    private static func entry(ref: String, played: Bool, athleteId: String) async throws -> FightEntry {
        let comp = try await json(https(ref))
        let competitors = comp["competitors"] as? [[String: Any]] ?? []
        let me = competitors.first { "\($0["id"] ?? "")" == athleteId }
        let opp = competitors.first { "\($0["id"] ?? "")" != athleteId }
        let eventRef = ref.components(separatedBy: "/competitions/").first ?? ""
        let eventId = eventRef.components(separatedBy: "/").last?.components(separatedBy: "?").first ?? ""

        let oppRef = (opp?["athlete"] as? [String: Any])?["$ref"] as? String
        let inlineStatus = (comp["status"] as? [String: Any]).flatMap { $0["type"] != nil ? $0 : nil }
        let statusRef = (comp["status"] as? [String: Any])?["$ref"] as? String
        async let eventJSON = optionalJSON(eventRef)
        async let oppJSON = optionalJSON(oppRef)
        async let statusJSON = optionalJSON(played && inlineStatus == nil ? statusRef : nil)

        let fetchedStatus = await statusJSON
        let status = inlineStatus ?? fetchedStatus
        let result = status?["result"] as? [String: Any]
        let methodRaw = (result?["displayName"] as? String) ?? (result?["name"] as? String)
        var outcome: String? = nil
        if played {
            let m = methodRaw?.lowercased() ?? ""
            if m.contains("no contest") { outcome = "NC" }
            else if (me?["winner"] as? Bool) == true { outcome = "W" }
            else if (opp?["winner"] as? Bool) == true { outcome = "L" }
            else if m.contains("draw") { outcome = "D" }
            else { outcome = "D" }
        }
        let ev = await eventJSON
        let op = await oppJSON
        return FightEntry(
            id: compID(ref),
            eventId: eventId,
            eventName: (ev?["name"] as? String) ?? (ev?["shortName"] as? String),
            date: (comp["date"] as? String).flatMap(EventsDecoder.parseDate),
            opponentId: opp.map { "\($0["id"] ?? "")" }.flatMap { $0.isEmpty ? nil : $0 },
            opponentName: (op?["displayName"] as? String) ?? (op?["fullName"] as? String),
            played: played,
            outcome: outcome,
            methodRaw: methodRaw,
            round: status?["period"] as? Int,
            clock: status?["displayClock"] as? String,
            weightClass: (comp["type"] as? [String: Any])?["text"] as? String,
            format: comp["description"] as? String
        )
    }

    private static func parseBio(_ root: [String: Any], id: String) -> FighterBio {
        let a = root["athlete"] as? [String: Any] ?? [:]
        let stats = ((a["statsSummary"] as? [String: Any])?["statistics"] as? [[String: Any]]) ?? []
        func stat(_ name: String) -> String? { stats.first { ($0["name"] as? String) == name }?["displayValue"] as? String }
        return FighterBio(
            id: id,
            name: (a["displayName"] as? String) ?? (a["fullName"] as? String) ?? "",
            nickname: a["nickname"] as? String,
            headshotUrl: ((a["headshot"] as? [String: Any])?["href"] as? String) ?? FighterBio.headshot(id),
            record: stat("wins-losses-draws"),
            koRecord: stat("tkos-tkoLosses"),
            subRecord: stat("submissions-submissionLosses"),
            height: a["displayHeight"] as? String,
            weight: a["displayWeight"] as? String,
            reach: a["displayReach"] as? String,
            age: a["age"] as? Int,
            dob: a["displayDOB"] as? String,
            country: a["citizenship"] as? String,
            flagUrl: (a["flag"] as? [String: Any])?["href"] as? String,
            association: (a["association"] as? [String: Any])?["name"] as? String,
            weightClass: (a["weightClass"] as? [String: Any])?["text"] as? String,
            stance: (a["stance"] as? [String: Any])?["text"] as? String,
            style: a["displayFightingStyle"] as? String,
            active: a["active"] as? Bool
        )
    }

    private static func compID(_ ref: String) -> String {
        ref.components(separatedBy: "/competitions/").last?.components(separatedBy: CharacterSet(charactersIn: "/?")).first ?? ref
    }

    /// ESPN core 給的 $ref 是 http://，iOS ATS 不允許，改成 https
    private static func https(_ s: String) -> String {
        s.hasPrefix("http://") ? "https://" + s.dropFirst(7) : s
    }

    private static func optionalJSON(_ s: String?) async -> [String: Any]? {
        guard let s, !s.isEmpty else { return nil }
        return try? await json(https(s))
    }

    private static func json(_ s: String) async throws -> [String: Any] {
        guard let url = URL(string: s) else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw URLError(.cannotParseResponse) }
        return obj
    }
}

/// 英制轉公制
enum Units {
    /// 5' 10" → 178 cm
    static func cm(fromHeight s: String?) -> String? {
        guard let s else { return nil }
        let n = s.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap { Int($0) }
        guard n.count >= 1 else { return nil }
        let inches = n.count >= 2 ? n[0] * 12 + n[1] : n[0] * 12
        return "\(Int((Double(inches) * 2.54).rounded())) cm"
    }
    /// 74" → 188 cm
    static func cm(fromInches s: String?) -> String? {
        guard let s, let v = Double(s.filter { $0.isNumber || $0 == "." }) else { return nil }
        return "\(Int((v * 2.54).rounded())) cm"
    }
    /// 156 lbs → 70.8 kg
    static func kg(fromLbs s: String?) -> String? {
        guard let s, let v = Double(s.filter { $0.isNumber || $0 == "." }) else { return nil }
        return String(format: "%.1f kg", v * 0.45359237)
    }
}
