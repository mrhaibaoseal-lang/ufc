import SwiftUI

struct RankingsFile: Codable {
    struct Division: Codable, Identifiable {
        let key: String
        let name: String
        let nameZh: String
        let women: Bool
        let p4p: Bool
        let source: String?
        let weightLimit: String?
        let released: String?
        let fighters: [Ranked]
        var id: String { key }
    }
    struct Ranked: Codable, Identifiable {
        struct Fight: Codable { let result: String?; let event: String?; let opponent: String? }
        let rank: String
        let name: String
        let id: String?
        let country: String?
        let flag: String?
        let note: String?
        let record: String?
        let move: Move?
        let streak: Int?
        let defenses: Int?
        let last: Fight?
        let next: Fight?

        var isChampion: Bool { rank == "C" || rank == "IC" }
        var fighter: Fighter? {
            id.map { Fighter(id: $0, name: name, record: record, country: country, headshotUrl: FighterBio.headshot($0)) }
        }
    }
    /// 名次變動：數字（正 = 上升）或 "new"
    enum Move: Codable {
        case change(Int), new
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let n = try? c.decode(Int.self) { self = .change(n) } else { self = .new }
        }
        func encode(to encoder: Encoder) throws {
            var c = encoder.singleValueContainer()
            switch self { case .change(let n): try c.encode(n); case .new: try c.encode("new") }
        }
    }

    let generatedAt: Date
    let source: String
    let sourceUrl: String?
    let released: String?
    let releasedAfter: String?
    let divisions: [Division]

    static func decode(_ data: Data) throws -> RankingsFile {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try d.decode(RankingsFile.self, from: data)
    }
}

/// UFC 排名：data 分支的 rankings.json（排程從維基百科整理），離線看上次的。
@MainActor
final class RankingsStore: ObservableObject {
    @Published private(set) var file: RankingsFile?
    @Published private(set) var loading = false
    @Published private(set) var offline = false
    private var fetchedAt: Date?
    static let url = URL(string: "https://raw.githubusercontent.com/mrhaibaoseal-lang/ufc/data/rankings.json")!

    init() {
        if let d = LocalStore.read("rankings.json"), let f = try? RankingsFile.decode(d) { file = f }
    }

    func refresh(force: Bool = false) async {
        if !force, let t = fetchedAt, Date().timeIntervalSince(t) < 3600 { return }
        guard !loading else { return }
        loading = true
        defer { loading = false }
        guard let data = await LocalStore.download(Self.url), let f = try? RankingsFile.decode(data),
              !f.divisions.isEmpty || file == nil else {   // 空檔不蓋掉舊排名
            offline = true
            return
        }
        file = f
        offline = false
        fetchedAt = Date()
        LocalStore.write(data, "rankings.json")
    }

    /// 某位選手在各量級的排名列（含名次變動），給選手頁、收藏頁用
    func entries(forFighter id: String) -> [(division: RankingsFile.Division, entry: RankingsFile.Ranked)] {
        (file?.divisions ?? []).compactMap { d in
            d.fighters.first { $0.id == id }.map { (d, $0) }
        }
    }

}

struct RankingsView: View {
    @EnvironmentObject var rankings: RankingsStore
    @AppStorage("rankings.division") private var selected = "m-lightweight"

    private var divisions: [RankingsFile.Division] { rankings.file?.divisions ?? [] }
    private var current: RankingsFile.Division? { divisions.first { $0.key == selected } ?? divisions.first }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if rankings.offline, let f = rankings.file {
                        OfflineBanner(updatedAt: f.generatedAt, retry: { await rankings.refresh(force: true) })
                    }
                    if divisions.isEmpty {
                        if rankings.loading {
                            SkeletonList(rows: 8, inCard: true)
                        } else {
                            ErrorStateView(title: "還沒有排名資料", message: "連不上排名資料，請確認網路後重試",
                                           retry: { await rankings.refresh(force: true) })
                                .padding(.top, 60)
                        }
                    } else {
                        picker
                        if let d = current { DivisionView(division: d) }
                        footer
                    }
                }
                .padding()
            }
            .octScreen()
            .navigationTitle("排名")
            .octDestinations()
            .refreshable { await rankings.refresh(force: true) }
            .task { await rankings.refresh() }
        }
    }

    private var picker: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(divisions) { d in
                        Button { selected = d.key } label: {
                            Text(d.nameZh).font(.subheadline.bold())
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(d.key == current?.key ? Color.white : Color.octCard)
                                .foregroundStyle(d.key == current?.key ? Color.black : .white)
                                .clipShape(Capsule())
                        }
                        .id(d.key)
                    }
                }
            }
            .onAppear { proxy.scrollTo(current?.key, anchor: .center) }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let f = rankings.file {
                if let r = f.released {
                    Text("官方排名公布日：\(r)" + (f.releasedAfter.map { "（\($0) 之後）" } ?? ""))
                }
                Text("來源：\(f.source)。更新於 \(TW.time(f.generatedAt))")
                Text("2026 年 6 月起 UFC 官方改用 Meta 數學模型排名（不再有 P4P）；P4P 是媒體評審版本。")
            }
        }
        .font(.caption).foregroundStyle(.secondary)
    }
}

struct DivisionView: View {
    let division: RankingsFile.Division
    @EnvironmentObject var favorites: FavoritesStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(division.nameZh).font(.octHeavy(26))
                Spacer()
                Text(division.source ?? "").font(.caption).foregroundStyle(.secondary)
            }
            if let w = division.weightLimit { Text(w).font(.caption).foregroundStyle(.secondary) }
            ForEach(division.fighters.filter(\.isChampion)) { champ in
                link(champ) { ChampionCard(f: champ, fav: champ.id.map(favorites.contains) ?? false) }
            }
            VStack(spacing: 0) {
                ForEach(division.fighters.filter { !$0.isChampion }) { f in
                    link(f) { RankRow(f: f, fav: f.id.map(favorites.contains) ?? false) }
                    Divider().overlay(Color.white.opacity(0.06))
                }
            }
            .background(Color.octCard)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
    }

    @ViewBuilder
    private func link<V: View>(_ f: RankingsFile.Ranked, @ViewBuilder _ content: () -> V) -> some View {
        if let fighter = f.fighter {
            NavigationLink(value: fighter) { content() }.buttonStyle(.plain)
        } else {
            content()
        }
    }
}

private struct ChampionCard: View {
    let f: RankingsFile.Ranked
    let fav: Bool
    @EnvironmentObject var spoiler: SpoilerStore

    var body: some View {
        HStack(spacing: 14) {
            face(size: 76)
            VStack(alignment: .leading, spacing: 4) {
                Text(f.rank == "IC" ? "暫定冠軍" : "冠軍").font(.caption.bold())
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Color.octGold).foregroundStyle(.black).clipShape(Capsule())
                HStack(spacing: 6) {
                    Text(f.name).font(.title3.bold()).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                    if fav { Image(systemName: "star.fill").foregroundStyle(Color.octGold).font(.caption) }
                }
                Text(spoiler.enabled ? "戰績與衛冕次數已隱藏（防暴雷）" : [f.record, f.defenses.map { "衛冕 \($0) 次" }].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                FightLine(f: f)
            }
            Spacer(minLength: 0)
        }
        .padding()
        .background(LinearGradient(colors: [Color.octGold.opacity(0.35), Color.octCard], startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func face(size: CGFloat) -> some View {
        Group {
            if let fighter = f.fighter {
                Headshot(fighter: fighter, color: .octGold, size: size)
            } else {
                Headshot(fighter: Fighter(id: "", name: f.name, record: nil, country: nil, headshotUrl: nil), color: .octGold, size: size)
            }
        }
    }
}

private struct RankRow: View {
    let f: RankingsFile.Ranked
    let fav: Bool
    @EnvironmentObject var spoiler: SpoilerStore

    var body: some View {
        HStack(spacing: 10) {
            Text(f.rank).font(.octHeavy(20)).monospacedDigit().frame(width: 34)
            Headshot(fighter: f.fighter ?? Fighter(id: "", name: f.name, record: nil, country: nil, headshotUrl: nil),
                     color: fav ? .octGold : .hairline, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if let flag = f.flag { Text(flag).font(.caption) }
                    Text(f.name).font(.subheadline.bold()).foregroundStyle(.white).lineLimit(1)
                    if fav { Image(systemName: "star.fill").foregroundStyle(Color.octGold).font(.caption2) }
                }
                FightLine(f: f)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                if !spoiler.enabled { MoveBadge(move: f.move) }
                if !spoiler.enabled, let r = f.record { Text(r).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
            }
            if f.fighter != nil {
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

/// 下一場（有排）或上一場結果
private struct FightLine: View {
    let f: RankingsFile.Ranked
    @EnvironmentObject var spoiler: SpoilerStore

    var body: some View {
        if let note = f.note {
            Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        } else if let n = f.next, let ev = n.event {
            Text("下一場 " + (n.opponent.map { "vs \($0) · " } ?? "") + ev)
                .font(.caption).foregroundStyle(Color.ink2).lineLimit(1)
        } else if !spoiler.enabled, let l = f.last, let opp = l.opponent {
            Text("上一場 \(resultZh(l.result)) vs \(opp)")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private func resultZh(_ r: String?) -> String {
        switch r?.lowercased() {
        case "win": return "勝"
        case "loss": return "敗"
        case "draw": return "和"
        case "nc": return "無效"
        default: return r ?? ""
        }
    }
}

private struct MoveBadge: View {
    let move: RankingsFile.Move?

    var body: some View {
        switch move {
        case .new:
            Text("NEW").font(.caption2.bold()).foregroundStyle(Color.octGold)
        case .change(let n) where n > 0:
            Label("\(n)", systemImage: "arrowtriangle.up.fill").font(.caption2.bold()).foregroundStyle(Color.octWin)
        case .change(let n) where n < 0:
            Label("\(-n)", systemImage: "arrowtriangle.down.fill").font(.caption2.bold()).foregroundStyle(Color.ink3)
        default:
            Text("–").font(.caption2).foregroundStyle(.tertiary)
        }
    }
}

// MARK: - 寬鬆解碼：維基改版時單一量級或選手壞掉只略過那筆

extension RankingsFile {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedAt = c.soft(Date.self, .generatedAt) ?? Date(timeIntervalSince1970: 0)
        source = c.soft(String.self, .source) ?? ""
        sourceUrl = c.soft(String.self, .sourceUrl)
        released = c.soft(String.self, .released)
        releasedAfter = c.soft(String.self, .releasedAfter)
        divisions = c.lossy(Division.self, .divisions).filter { !$0.fighters.isEmpty }
    }
}

extension RankingsFile.Division {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        name = c.soft(String.self, .name) ?? key
        nameZh = c.soft(String.self, .nameZh) ?? name
        women = c.soft(Bool.self, .women) ?? false
        p4p = c.soft(Bool.self, .p4p) ?? false
        source = c.soft(String.self, .source)
        weightLimit = c.soft(String.self, .weightLimit)
        released = c.soft(String.self, .released)
        fighters = c.lossy(RankingsFile.Ranked.self, .fighters)
    }
}

extension RankingsFile.Ranked {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rank = try c.decode(String.self, forKey: .rank)
        name = try c.decode(String.self, forKey: .name)
        id = c.soft(String.self, .id)
        country = c.soft(String.self, .country)
        flag = c.soft(String.self, .flag)
        note = c.soft(String.self, .note)
        record = c.soft(String.self, .record)
        move = c.soft(RankingsFile.Move.self, .move)
        streak = c.soft(Int.self, .streak)
        defenses = c.soft(Int.self, .defenses)
        last = c.soft(Fight.self, .last)
        next = c.soft(Fight.self, .next)
    }
}
