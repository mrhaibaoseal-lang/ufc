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
    /// 抓過但失敗、手上也沒快取的年份（畫面顯示重試，而不是一直轉圈）
    @Published private(set) var failedYears: Set<Int> = []

    private static let base = "https://raw.githubusercontent.com/mrhaibaoseal-lang/ufc/data/years/"
    private var fetched: [Int: Date] = [:]

    init() {
        if let data = LocalStore.read("years/index.json"),
           let idx = try? JSONDecoder().decode(Index.self, from: data) {
            years = idx.years
        }
        for y in years.map(\.year) {
            if let data = LocalStore.read("years/\(y).json"), let f = try? EventsDecoder.decode(data) {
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
        LocalStore.write(data, "years/index.json")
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
        if let data = await get("\(year).json"), let f = try? EventsDecoder.decode(data),
           !(f.events.isEmpty && !(events[year] ?? []).isEmpty) {   // 空檔不蓋掉手上有資料的年份
            events[year] = f.events
            fetched[year] = Date()
            errorText = nil
            failedYears.remove(year)
            LocalStore.write(data, "years/\(year).json")
        } else if events[year] == nil {
            errorText = "載入 \(year) 年賽事失敗，請下拉重試"
            failedYears.insert(year)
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

                if let err = history.errorText, !hasErrorState {
                    Text(err).font(.caption).foregroundStyle(Color.ink2).listRowBackground(Color.clear)
                }
            }
            .octScreen()
            .navigationTitle("賽程")
            .octDestinations()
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

    /// 已經顯示整塊錯誤狀態時，底部不再重複一行錯誤字
    private var hasErrorState: Bool {
        mode == 0 ? (history.upcomingMerged(with: store.file).isEmpty && history.failedYears.contains(HistoryStore.thisYear) && store.file == nil)
                  : history.failedYears.contains(year)
    }

    private var yearOptions: [Int] {
        let ys = history.years.map(\.year).filter { $0 <= HistoryStore.thisYear }
        return ys.isEmpty ? Array((2010...HistoryStore.thisYear).reversed()) : ys
    }

    @ViewBuilder private var upcomingSection: some View {
        let list = history.upcomingMerged(with: store.file)
        if list.isEmpty {
            if !history.loadingYears.isEmpty {
                placeholder(nil)
            } else if history.failedYears.contains(HistoryStore.thisYear) && store.file == nil {
                failed { await history.load(HistoryStore.thisYear, force: true); await history.load(HistoryStore.thisYear + 1, force: true) }
            } else {
                placeholder("還沒有已公布的賽事")
            }
        } else {
            monthSections(list, upcoming: true)
            Section {} footer: {
                Text("共 \(list.count) 場已公布賽事，時間為台灣時間。左滑可開啟提醒。資料來源：ESPN")
            }
        }
    }

    @ViewBuilder private var pastSection: some View {
        let list = history.past(in: year)
        if list.isEmpty {
            if history.loadingYears.contains(year) || (history.events[year] == nil && !history.failedYears.contains(year)) {
                placeholder(nil)
            } else if history.failedYears.contains(year) {
                failed { await history.load(year, force: true) }
            } else {
                placeholder("\(String(year)) 年沒有已結束的賽事")
            }
        } else {
            monthSections(list, upcoming: false)
            Section {} footer: {
                Text("\(String(year)) 年共 \(list.count) 場賽事。資料來源：ESPN")
            }
        }
    }

    /// 依月份分組（台灣時間）
    @ViewBuilder private func monthSections(_ list: [FightEvent], upcoming: Bool) -> some View {
        let groups = Self.byMonth(list)
        ForEach(groups, id: \.title) { g in
            Section {
                ForEach(g.events) { ev in
                    NavigationLink(value: ev) { EventRow(event: ev) }
                        .listRowBackground(Color.octCard)
                        .swipeActions(edge: .trailing) {
                            if upcoming && ev.status == "pre" {
                                Button {
                                    Task {
                                        if await NotificationScheduler.shared.requestPermission() {
                                            await NotificationScheduler.shared.scheduleReminders(for: ev)
                                        }
                                    }
                                } label: { Label("提醒我", systemImage: "bell") }
                                .tint(Color.octRed)
                            }
                        }
                }
            } header: {
                Text(g.title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink2)
            }
        }
    }

    static func byMonth(_ list: [FightEvent]) -> [(title: String, events: [FightEvent])] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TW.zone
        var out: [(title: String, events: [FightEvent])] = []
        for ev in list {
            let d = ev.mainCardAt ?? ev.startAt ?? .distantFuture
            let c = cal.dateComponents([.year, .month], from: d)
            let title = "\(String(c.year ?? 0)) 年 \(c.month ?? 0) 月"
            if out.last?.title == title { out[out.count - 1].events.append(ev) } else { out.append((title, [ev])) }
        }
        return out
    }

    /// 抓不到也沒有快取：說明＋重試，不要一直轉圈
    private func failed(_ retry: @escaping () async -> Void) -> some View {
        ErrorStateView(title: "載入失敗", message: "連不上賽程資料，請確認網路後重試", retry: retry)
            .frame(maxWidth: .infinity).listRowBackground(Color.clear)
    }

    private func placeholder(_ text: String?) -> some View {
        Group {
            if let text { Text(text).foregroundStyle(Color.ink2).frame(maxWidth: .infinity).padding(.vertical, 40) } else { SkeletonList(rows: 6) }
        }
        .listRowBackground(Color.clear)
    }
}

/// 列表中的一場賽事：左邊大日期，右邊賽事名＋主賽（賽後是結果），右側倒數天數
struct EventRow: View {
    let event: FightEvent
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var spoiler: SpoilerStore

    /// 防暴雷：主賽結果沒揭曉前，名字旁的勾、灰字、結果摘要都不顯示
    private var main: Bout? { event.mainEvent.map { spoiler.masked($0) } }

    private var favCount: Int {
        event.bouts.reduce(0) { $0 + (favorites.contains($1.red.id) ? 1 : 0) + (favorites.contains($1.blue.id) ? 1 : 0) }
    }
    private var date: Date? { event.mainCardAt ?? event.startAt }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                if let d = date {
                    Text(TW.day(d)).font(.octHeavy(28)).monospacedDigit().foregroundStyle(.white)
                    Text(TW.weekday(d)).font(.caption2).foregroundStyle(Color.ink3)
                }
            }
            .frame(width: 40)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(event.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(2)
                    Spacer(minLength: 4)
                    if let pill = pillText {
                        StatusPill(text: pill, kind: event.isInLiveWindow() && event.status != "post" ? .live : .neutral)
                    }
                }
                HStack(spacing: 12) {
                    MainEventAvatars(bout: event.mainEvent, finished: event.status == "post", size: 52, sideBySide: true)
                    VStack(alignment: .leading, spacing: 3) {
                        if let m = main {
                            nameLine(m.red, won: finished && m.winner == "red")
                            nameLine(m.blue, won: finished && m.winner == "blue")
                        } else {
                            Text("戰卡未公布").font(.footnote).foregroundStyle(Color.ink2)
                        }
                    }
                }
                if let sub = subline {
                    Text(sub).font(.caption).foregroundStyle(Color.ink2).lineLimit(1)
                }
                if favCount > 0 {
                    Label("\(favCount) 位收藏選手出賽", systemImage: "star.fill").font(.caption2).foregroundStyle(Color.octGold)
                }
            }
        }
        .padding(.vertical, 6)
    }

    private var finished: Bool { event.status == "post" }

    private func nameLine(_ f: Fighter, won: Bool) -> some View {
        HStack(spacing: 4) {
            Text(f.name).font(.subheadline.weight(.semibold))
                .foregroundStyle(finished && !won && main?.winner != nil ? Color.ink3 : .white)
                .lineLimit(1).minimumScaleFactor(0.75)
            if won { Image(systemName: "checkmark.circle.fill").font(.caption).foregroundStyle(Color.octGold) }
        }
    }

    /// 賽後：勝負方式；賽前：主卡開打時間
    private var subline: String? {
        guard let m = main else { return nil }
        if finished {
            if spoiler.isHidden(m) { return "結果已隱藏" }
            if m.winner != nil, let r = m.result, !r.summary.isEmpty { return r.summary }
            return m.result?.summary ?? m.statusText
        }
        return event.mainCardAt.map { "主卡 \(TW.short($0))" }
    }

    private var pillText: String? {
        guard event.status != "post", let d = date else { return nil }
        if event.isInLiveWindow() { return "直播中" }
        let days = Int(ceil(d.timeIntervalSinceNow / 86_400))
        return days <= 0 ? "今天" : days == 1 ? "明天" : "\(days) 天"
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
            VStack(alignment: .leading, spacing: Space.gap) {
                EventPage(event: shown)
                Text("時間為台灣時間。資料來源：ESPN").font(.caption).foregroundStyle(Color.ink3)
            }
            .padding(.horizontal, Space.screen)
            .padding(.bottom, Space.section)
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
