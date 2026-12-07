import SwiftUI

/// 賽事列表資料：data 分支的 years/YYYY.json（每年全部賽事、完整戰卡與結果），快取在 Caches/years，離線可看。
@MainActor
final class HistoryStore: ObservableObject {
    struct YearInfo: Codable, Identifiable { let year: Int; let events: Int; let finished: Int; var id: Int { year } }
    private struct Index: Codable { let years: [YearInfo] }

    @Published private(set) var years: [YearInfo] = []
    @Published private(set) var events: [Int: [FightEvent]] = [:]
    @Published private(set) var loadingYears: Set<Int> = []
    @Published private(set) var errorText: String?

    private static let base = "https://raw.githubusercontent.com/mrhaibaoseal-lang/ufc/data/years/"
    private var dir: URL {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("years")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    private var fetched: [Int: Date] = [:]

    init() {
        if let data = try? Data(contentsOf: dir.appendingPathComponent("index.json")),
           let idx = try? JSONDecoder().decode(Index.self, from: data) {
            years = idx.years
        }
        for y in years.map(\.year) {
            if let data = try? Data(contentsOf: dir.appendingPathComponent("\(y).json")), let f = try? EventsDecoder.decode(data) {
                events[y] = f.events
            }
        }
    }

    static var thisYear: Int { Calendar(identifier: .gregorian).dateComponents(in: TW.zone, from: Date()).year ?? 2026 }

    /// 即將到來：今年＋明年還沒打完的
    var upcoming: [FightEvent] {
        let y = Self.thisYear
        return ((events[y] ?? []) + (events[y + 1] ?? []))
            .filter { $0.status != "post" }
            .sorted { ($0.startAt ?? .distantFuture) < ($1.startAt ?? .distantFuture) }
    }

    /// 即將到來的賽事，下一場用 events.json 的版本（較新、有即時戰況）
    func upcomingMerged(with file: EventsFile?) -> [FightEvent] {
        let fresh = file?.events ?? []
        let ids = Set(fresh.map(\.id))
        return (fresh.filter { $0.status != "post" } + upcoming.filter { !ids.contains($0.id) })
            .sorted { ($0.startAt ?? .distantFuture) < ($1.startAt ?? .distantFuture) }
    }

    func past(in year: Int) -> [FightEvent] {
        (events[year] ?? []).filter { $0.status == "post" }
            .sorted { ($0.startAt ?? .distantPast) > ($1.startAt ?? .distantPast) }
    }

    func refreshIndex() async {
        guard let data = await get("index.json"), let idx = try? JSONDecoder().decode(Index.self, from: data) else { return }
        years = idx.years
        try? data.write(to: dir.appendingPathComponent("index.json"), options: .atomic)
    }

    /// 今年、明年每 30 分鐘最多重抓一次；更早的年份有快取就不重抓（結果不會再變）
    func load(_ year: Int, force: Bool = false) async {
        let recent = year >= Self.thisYear - 1
        if !force, events[year] != nil {
            if !recent { return }
            if let t = fetched[year], Date().timeIntervalSince(t) < 1800 { return }
        }
        guard !loadingYears.contains(year) else { return }
        loadingYears.insert(year)
        defer { loadingYears.remove(year) }
        if let data = await get("\(year).json"), let f = try? EventsDecoder.decode(data) {
            events[year] = f.events
            fetched[year] = Date()
            errorText = nil
            try? data.write(to: dir.appendingPathComponent("\(year).json"), options: .atomic)
        } else if events[year] == nil {
            errorText = "載入 \(year) 年賽事失敗，請下拉重試"
        }
    }

    private func get(_ name: String) async -> Data? {
        guard let url = URL(string: Self.base + name) else { return nil }
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 30
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}

/// 賽事分頁：即將到來／過去賽事（依年份），點進去看完整戰卡與結果。
struct EventListView: View {
    @EnvironmentObject var history: HistoryStore
    @EnvironmentObject var store: EventStore
    @State private var mode = 0
    @State private var year = HistoryStore.thisYear

    var body: some View {
        NavigationStack {
            List {
                Picker("", selection: $mode) {
                    Text("即將到來").tag(0)
                    Text("過去賽事").tag(1)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)

                if mode == 0 { upcomingSection } else { pastSection }

                if let err = history.errorText {
                    Text(err).font(.caption).foregroundStyle(Color.octRed).listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.octBG.ignoresSafeArea())
            .navigationTitle("賽事")
            .navigationDestination(for: FightEvent.self) { EventDetailView(event: $0) }
            .navigationDestination(for: Fighter.self) { FighterView(fighter: $0) }
            .toolbar {
                if mode == 1 {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Picker("年份", selection: $year) {
                                ForEach(yearOptions, id: \.self) { Text(String($0)).tag($0) }
                            }
                        } label: {
                            HStack(spacing: 4) { Text(String(year)); Image(systemName: "chevron.down") }.font(.subheadline.bold())
                        }
                    }
                }
            }
            .refreshable {
                await history.refreshIndex()
                if mode == 0 {
                    await history.load(HistoryStore.thisYear, force: true)
                    await history.load(HistoryStore.thisYear + 1, force: true)
                } else {
                    await history.load(year, force: true)
                }
            }
            .task {
                await history.refreshIndex()
                await history.load(HistoryStore.thisYear)
                await history.load(HistoryStore.thisYear + 1)
            }
            .task(id: year) { await history.load(year) }
        }
    }

    private var yearOptions: [Int] {
        let ys = history.years.map(\.year).filter { $0 <= HistoryStore.thisYear }
        return ys.isEmpty ? Array((2010...HistoryStore.thisYear).reversed()) : ys
    }

    @ViewBuilder private var upcomingSection: some View {
        let list = history.upcoming
        if list.isEmpty {
            placeholder(history.loadingYears.isEmpty ? "還沒有已公布的賽事" : nil)
        } else {
            Section {
                ForEach(list) { ev in
                    NavigationLink(value: ev) { EventRow(event: ev) }.listRowBackground(Color.octCard)
                }
            } footer: {
                Text("共 \(list.count) 場已公布賽事，時間為台灣時間。資料來源：ESPN")
            }
        }
    }

    @ViewBuilder private var pastSection: some View {
        let list = history.past(in: year)
        if list.isEmpty {
            placeholder(history.loadingYears.contains(year) || history.events[year] == nil ? nil : "\(year) 年沒有已結束的賽事")
        } else {
            Section {
                ForEach(list) { ev in
                    NavigationLink(value: ev) { EventRow(event: ev) }.listRowBackground(Color.octCard)
                }
            } footer: {
                Text("\(year) 年共 \(list.count) 場賽事。資料來源：ESPN")
            }
        }
    }

    private func placeholder(_ text: String?) -> some View {
        Group {
            if let text { Text(text).foregroundStyle(.secondary) } else { ProgressView() }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 40).listRowBackground(Color.clear)
    }
}

/// 列表中的一場賽事：日期、名稱、主賽兩位選手、結果
struct EventRow: View {
    let event: FightEvent
    @EnvironmentObject var favorites: FavoritesStore

    private var favCount: Int {
        event.bouts.reduce(0) { $0 + (favorites.contains($1.red.id) ? 1 : 0) + (favorites.contains($1.blue.id) ? 1 : 0) }
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 0) {
                if let d = event.mainCardAt ?? event.startAt {
                    Text(TW.monthDay(d)).font(.caption.bold()).foregroundStyle(Color.octRed)
                    Text(TW.weekday(d)).font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(width: 44)
            if let m = event.mainEvent {
                ZStack(alignment: .bottomTrailing) {
                    Headshot(fighter: m.red, color: m.winner == "red" ? .octGold : .octRed, size: 40)
                    Headshot(fighter: m.blue, color: m.winner == "blue" ? .octGold : .octBlue, size: 40)
                        .offset(x: 22, y: 0)
                }
                .padding(.trailing, 22)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(event.title).font(.subheadline.bold()).foregroundStyle(.white).lineLimit(2)
                if let m = event.mainEvent {
                    if event.status == "post", let w = m.winner {
                        let winner = w == "red" ? m.red.name : m.blue.name
                        Text("\(winner) 勝" + (m.result.map { r in r.summary.isEmpty ? "" : " · \(r.summary)" } ?? ""))
                            .font(.caption).foregroundStyle(Color.octGold).lineLimit(1)
                    } else if event.status == "post" {
                        Text(m.result?.summary ?? m.statusText ?? "已結束").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    } else if let t = event.mainCardAt {
                        Text("主卡 \(TW.short(t)) · \(event.bouts.count) 場").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if favCount > 0 {
                    Label("\(favCount) 位收藏選手", systemImage: "star.fill").font(.caption2).foregroundStyle(Color.octGold)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// 單一賽事完整戰卡：下一場用 events.json（有賠率與即時戰況），其他用年份檔
struct EventDetailView: View {
    let event: FightEvent
    @EnvironmentObject var store: EventStore

    private var shown: FightEvent {
        if let live = store.file?.events.first(where: { $0.id == event.id }) { return live }
        return event
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                CountdownCard(event: shown)
                if shown.status == "post" || shown.id == store.nextEvent?.id {
                    WatchCard(event: shown, twitch: store.twitch)
                }
                ForEach(shown.segments, id: \.key) { seg in
                    SegmentSection(key: seg.key, bouts: seg.bouts)
                }
                Text("時間為台灣時間。資料來源：ESPN").font(.caption).foregroundStyle(.secondary)
            }
            .padding()
        }
        .background(Color.octBG.ignoresSafeArea())
        .navigationTitle(shown.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 導覽用：同一場賽事（id）視為同一頁
extension FightEvent: Hashable {
    static func == (a: FightEvent, b: FightEvent) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}
