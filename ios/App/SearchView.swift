import SwiftUI

/// 搜尋索引：data 分支的 search.json（pipeline/build_search.py 從年份檔、events.json、排名整理），離線用上次的。
struct SearchIndex: Codable {
    struct FighterEntry: Codable, Identifiable, Hashable {
        let id: String
        let name: String
        let fights: Int
        let record: String?
        let country: String?
        let weightClass: String?
        let last: String?
        let rank: String?

        var fighter: Fighter { Fighter(id: id, name: name, record: record, country: country, headshotUrl: FighterBio.headshot(id)) }
    }
    struct EventEntry: Codable, Identifiable, Hashable {
        let id: String
        let name: String
        let year: Int?
        let date: String?
        let status: String?
        let main: [String]?
        let venue: String?

        var startDate: Date? { date.flatMap(EventsDecoder.parseDate) }
    }

    let generatedAt: String
    let fighters: [FighterEntry]
    let events: [EventEntry]
}

@MainActor
final class SearchStore: ObservableObject {
    @Published private(set) var index: SearchIndex?
    @Published private(set) var loading = false
    /// 任何分頁右上放大鏡打開的搜尋畫面
    @Published var presented = false
    private var fetchedAt: Date?

    static let url = URL(string: "https://raw.githubusercontent.com/mrhaibaoseal-lang/ufc/data/search.json")!

    init() {
        if let d = LocalStore.read("search.json"), let i = try? JSONDecoder().decode(SearchIndex.self, from: d) { index = i }
    }

    func refresh() async {
        if let t = fetchedAt, Date().timeIntervalSince(t) < 3600 { return }
        guard !loading else { return }
        loading = true
        defer { loading = false }
        guard let d = await LocalStore.download(Self.url), let i = try? JSONDecoder().decode(SearchIndex.self, from: d),
              !i.fighters.isEmpty || index == nil else { return }   // 空索引不蓋掉舊的
        index = i
        fetchedAt = Date()
        LocalStore.write(d, "search.json")
    }

    /// 不分大小寫、不分重音（Procházka = Prochazka）
    nonisolated static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .init(identifier: "en"))
    }

    func fighters(_ q: String, limit: Int = 40) -> [SearchIndex.FighterEntry] {
        let q = Self.fold(q.trimmingCharacters(in: .whitespaces))
        guard !q.isEmpty, let list = index?.fighters else { return [] }
        let words = q.split(separator: " ").map(String.init)
        var scored: [(Int, SearchIndex.FighterEntry)] = []
        for f in list {
            let n = Self.fold(f.name)
            guard words.allSatisfy({ n.contains($0) }) else { continue }
            let parts = n.split(separator: " ")
            var score = f.fights
            if n.hasPrefix(q) { score += 1000 }
            if parts.contains(where: { $0.hasPrefix(words[0]) }) { score += 500 }
            if f.rank != nil { score += 300 }
            scored.append((score, f))
        }
        return scored.sorted { $0.0 > $1.0 }.prefix(limit).map(\.1)
    }

    func events(_ q: String, limit: Int = 40) -> [SearchIndex.EventEntry] {
        let q = Self.fold(q.trimmingCharacters(in: .whitespaces))
        guard !q.isEmpty, let list = index?.events else { return [] }
        let words = q.split(separator: " ").map(String.init)
        return list.filter { e in
            let hay = Self.fold(([e.name, e.venue ?? "", e.year.map(String.init) ?? ""] + (e.main ?? [])).joined(separator: " "))
            return words.allSatisfy { hay.contains($0) }
        }
        .prefix(limit).map { $0 }
    }

    var upcomingEvents: [SearchIndex.EventEntry] {
        (index?.events ?? []).filter { $0.status != "post" }.sorted { ($0.date ?? "") < ($1.date ?? "") }
    }
}

/// 搜尋畫面：選手與賽事，打字即時篩選。空白時顯示最近搜尋、收藏選手、即將到來的賽事。
struct SearchView: View {
    @EnvironmentObject var search: SearchStore
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var spoiler: SpoilerStore
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var scope = Scope.all
    @State private var active = true
    @AppStorage("search.recent") private var recentRaw = ""

    enum Scope: String, CaseIterable { case all = "全部", fighters = "選手", events = "賽事" }

    private var recent: [String] { recentRaw.split(separator: "\n").map(String.init) }

    var body: some View {
        NavigationStack {
            List {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    idle
                } else {
                    results
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.octBG.ignoresSafeArea())
            .navigationTitle("搜尋")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, isPresented: $active, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "選手英文名、賽事（例：Oliveira、UFC 335）")
            .searchScopes($scope) {
                ForEach(Scope.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .onSubmit(of: .search) { remember(query) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("關閉")
                }
            }
            .octDestinations()
            .task { await search.refresh() }
        }
    }

    // MARK: - 沒打字時

    @ViewBuilder private var idle: some View {
        if !recent.isEmpty {
            Section {
                ForEach(recent, id: \.self) { r in
                    Button { query = r } label: {
                        Label(r, systemImage: "clock.arrow.circlepath").foregroundStyle(.white)
                    }
                    .listRowBackground(Color.octCard)
                }
            } header: {
                HStack {
                    Text("最近搜尋")
                    Spacer()
                    Button("清除") { recentRaw = "" }.font(.footnote)
                }
            }
        }
        if !favorites.list.isEmpty {
            Section("收藏選手") {
                ForEach(favorites.list) { fav in
                    NavigationLink(value: fav.fighter) {
                        FighterResultRow(name: fav.name, detail: spoiler.enabled ? nil : fav.record, fighter: fav.fighter, gold: true)
                    }
                    .listRowBackground(Color.octCard)
                }
            }
        }
        let up = search.upcomingEvents.prefix(5)
        if !up.isEmpty {
            Section("即將到來") {
                ForEach(Array(up)) { e in
                    NavigationLink(value: e) { EventResultRow(entry: e) }.listRowBackground(Color.octCard)
                }
            }
        }
        if search.index == nil {
            Section {
                HStack {
                    Spacer()
                    if search.loading { ProgressView() } else {
                        VStack(spacing: 8) {
                            Text("搜尋資料下載失敗，連上網路再試").foregroundStyle(Color.ink2)
                            Button("重試") { Task { await search.refresh() } }.font(.subheadline.bold())
                        }
                    }
                    Spacer()
                }
                .listRowBackground(Color.clear)
            }
        }
    }

    // MARK: - 結果

    @ViewBuilder private var results: some View {
        let fs = scope == .events ? [] : search.fighters(query, limit: scope == .all ? 8 : 60)
        let es = scope == .fighters ? [] : search.events(query, limit: scope == .all ? 8 : 60)
        if fs.isEmpty && es.isEmpty {
            ContentUnavailableView.search(text: query).listRowBackground(Color.clear)
        }
        if !fs.isEmpty {
            Section {
                ForEach(fs) { f in
                    NavigationLink(value: f.fighter) {
                        FighterResultRow(name: f.name, detail: detail(f), fighter: f.fighter, gold: favorites.contains(f.id))
                    }
                    .simultaneousGesture(TapGesture().onEnded { remember(query) })
                    .listRowBackground(Color.octCard)
                }
            } header: {
                header("選手", count: fs.count, more: scope == .all && fs.count == 8) { scope = .fighters }
            }
        }
        if !es.isEmpty {
            Section {
                ForEach(es) { e in
                    NavigationLink(value: e) { EventResultRow(entry: e) }
                        .simultaneousGesture(TapGesture().onEnded { remember(query) })
                        .listRowBackground(Color.octCard)
                }
            } header: {
                header("賽事", count: es.count, more: scope == .all && es.count == 8) { scope = .events }
            }
        }
    }

    private func header(_ title: String, count: Int, more: Bool, action: @escaping () -> Void) -> some View {
        HStack {
            Text(title)
            Spacer()
            if more { Button("看全部", action: action).font(.footnote) }
        }
    }

    private func detail(_ f: SearchIndex.FighterEntry) -> String {
        [f.rank, spoiler.enabled ? nil : f.record, WeightClassName.zh(f.weightClass), f.country].compactMap { $0 }.joined(separator: " · ")
    }

    private func remember(_ q: String) {
        let q = q.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        recentRaw = ([q] + recent.filter { $0.caseInsensitiveCompare(q) != .orderedSame }).prefix(8).joined(separator: "\n")
    }
}

struct FighterResultRow: View {
    let name: String
    let detail: String?
    let fighter: Fighter
    var gold = false

    var body: some View {
        HStack(spacing: 12) {
            Headshot(fighter: fighter, color: gold ? .octGold : .hairline, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(name).font(.headline).foregroundStyle(.white).lineLimit(1)
                    if gold { Image(systemName: "star.fill").font(.caption2).foregroundStyle(Color.octGold) }
                }
                if let detail, !detail.isEmpty {
                    Text(detail).font(.footnote.monospacedDigit()).foregroundStyle(Color.ink2).lineLimit(1)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

struct EventResultRow: View {
    let entry: SearchIndex.EventEntry

    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 0) {
                if let d = entry.startDate {
                    Text(TW.monthDay(d)).font(.octHeavy(18)).foregroundStyle(.white)
                    Text(entry.year.map(String.init) ?? "").font(.caption2).foregroundStyle(Color.ink3)
                }
            }
            .frame(width: 48)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.name).font(.headline).foregroundStyle(.white).lineLimit(1)
                    if entry.status == "pre" { StatusPill(text: "即將到來") }
                }
                if let m = entry.main, m.count == 2 {
                    Text("\(m[0]) vs \(m[1])").font(.footnote).foregroundStyle(Color.ink2).lineLimit(1)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

/// 從搜尋點進賽事：先找 events.json，沒有就載入那一年的年份檔
struct EventLoaderView: View {
    let entry: SearchIndex.EventEntry
    @EnvironmentObject var store: EventStore
    @EnvironmentObject var history: HistoryStore

    private var event: FightEvent? {
        if let e = store.file?.events.first(where: { $0.id == entry.id }) { return e }
        guard let y = entry.year else { return nil }
        // 年份用主卡時間（UTC）算，賽事可能落在前後一年的檔案
        for yr in [y, y - 1, y + 1] {
            if let e = history.events[yr]?.first(where: { $0.id == entry.id }) { return e }
        }
        return nil
    }

    var body: some View {
        Group {
            if let event {
                EventDetailView(event: event)
            } else if let y = entry.year, history.failedYears.contains(y), !history.loadingYears.contains(y) {
                ErrorStateView(title: "載入失敗", message: "連不上 \(String(y)) 年賽程資料", retry: { await history.load(y, force: true) })
            } else if let y = entry.year, history.loadingYears.contains(y) || history.events[y] == nil {
                ProgressView("載入 \(String(y)) 年賽事…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView("找不到這場賽事", systemImage: "calendar.badge.exclamationmark")
            }
        }
        .background(Color.octBG.ignoresSafeArea())
        .task {
            if let y = entry.year, event == nil { await history.load(y) }
        }
    }
}

// MARK: - 寬鬆解碼：單筆壞掉只略過那筆

extension SearchIndex {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedAt = c.soft(String.self, .generatedAt) ?? ""
        fighters = c.lossy(FighterEntry.self, .fighters)
        events = c.lossy(EventEntry.self, .events)
    }
}

extension SearchIndex.FighterEntry {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        fights = c.soft(Int.self, .fights) ?? 0
        record = c.soft(String.self, .record)
        country = c.soft(String.self, .country)
        weightClass = c.soft(String.self, .weightClass)
        last = c.soft(String.self, .last)
        rank = c.soft(String.self, .rank)
    }
}
