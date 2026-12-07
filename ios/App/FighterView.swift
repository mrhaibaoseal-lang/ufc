import SwiftUI

/// 選手頁：大頭照＋英文全名＋戰績三層；「概覽」放數據格、近 5 場、下一場、選手資料，「戰史」放完整列表。右上星星＝收藏。
struct FighterView: View {
    let fighter: Fighter
    @EnvironmentObject var store: EventStore
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var history: HistoryStore
    @EnvironmentObject var rankings: RankingsStore
    @EnvironmentObject var news: NewsStore
    @EnvironmentObject var spoiler: SpoilerStore
    @AppStorage("news.chinese") private var chineseNews = true
    @State private var readingNews: NewsItem?
    @State private var profile: FighterProfile?
    @State private var loading = false
    @State private var loadingMore = false
    @State private var errorText: String?
    @State private var tab = 0
    @State private var pickingCompare = false
    @State private var compareTo: CompareRoute?

    private var bio: FighterBio? { profile?.bio }
    private var isFavorite: Bool { favorites.contains(fighter.id) }

    /// 防暴雷：這位選手還沒揭曉的已打場次（戰績、KO／降服勝、連勝、圖表都會洩漏最近一場）
    private var hiddenEntries: [FightEntry] { (profile?.played ?? []).filter { spoiler.isHidden(entry: $0) } }
    private func revealRecent() {
        for e in hiddenEntries { spoiler.reveal(bout: e.id) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.gap) {
                header
                Picker("", selection: $tab) {
                    Text("概覽").tag(0)
                    Text("戰史").tag(1)
                    Text("圖表").tag(2)
                }
                .pickerStyle(.segmented)
                .padding(.vertical, 4)
                if let p = profile {
                    if tab == 0 {
                        statsGrid(p)
                        form(p)
                        nextFight(p)
                        relatedNews
                        details
                    } else if tab == 1 {
                        fightHistory(p)
                    } else {
                        if hiddenEntries.isEmpty {
                            FighterChartsView(profile: p, loadingAll: loadingMore) { Task { await loadAll() } }
                        } else {
                            SpoilerShield(title: "圖表已隱藏", message: "勝敗趨勢與勝法比例會洩漏最近 \(hiddenEntries.count) 場的結果。",
                                          button: "揭曉最近 \(hiddenEntries.count) 場") { revealRecent() }
                        }
                    }
                } else if loading {
                    ProgressView("載入選手資料…").frame(maxWidth: .infinity).padding(.top, 40)
                } else if let errorText {
                    ErrorStateView(title: "載入失敗", message: errorText, retry: { await load(force: true) })
                        .padding(.top, 20)
                }
                if profile != nil, let errorText {
                    Text(errorText).font(.footnote).foregroundStyle(Color.ink2)
                }
                if let p = profile {
                    Text("資料來源：ESPN · 更新於 \(TW.time(p.fetchedAt))")
                        .font(.caption).foregroundStyle(Color.ink3)
                }
            }
            .padding(.horizontal, Space.screen)
            .padding(.bottom, Space.section)
        }
        .background(Color.octBG.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { pickingCompare = true } label: { Image(systemName: "person.2.fill") }
                    .accessibilityLabel("和其他選手比較")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    favorites.toggle(bio?.fighter ?? fighter)
                } label: {
                    Image(systemName: isFavorite ? "star.fill" : "star")
                        .foregroundStyle(isFavorite ? Color.octGold : .white)
                }
                .accessibilityLabel(isFavorite ? "取消收藏" : "收藏")
            }
        }
        .sheet(isPresented: $pickingCompare) {
            ComparePicker(me: bio?.fighter ?? fighter) { compareTo = CompareRoute(a: bio?.fighter ?? fighter, b: $0) }
        }
        .navigationDestination(item: $compareTo) { FighterCompareView(route: $0) }
        .task(id: fighter.id) { await load() }
        .task { await news.refresh() }
        .sheet(item: $readingNews) { item in
            if let u = URL(string: item.url) { SafariView(url: u).ignoresSafeArea() }
        }
        .refreshable { await load(force: true) }
    }

    // MARK: - 頭部

    private var header: some View {
        VStack(spacing: 6) {
            Headshot(fighter: bio?.fighter ?? fighter, color: isFavorite ? .octGold : .hairline, size: 112)
            Text((bio?.name ?? fighter.name).uppercased())
                .font(.octHeavy(30)).foregroundStyle(.white)
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                .padding(.top, 4)
            Text(subtitle).font(.footnote).foregroundStyle(Color.ink2).multilineTextAlignment(.center)
            if !hiddenEntries.isEmpty {
                Button { withAnimation(.snappy) { revealRecent() } } label: {
                    Label("戰績已隱藏 · 點一下揭曉", systemImage: "eye.slash.fill")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.octGold)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Color.octGold.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
            } else {
                Text(bio?.record ?? fighter.record ?? "—")
                    .font(.octHeavy(44)).monospacedDigit().foregroundStyle(.white)
            }
            HStack(spacing: 6) {
                ForEach(rankText, id: \.self) { StatusPill(text: $0, kind: $0.contains("冠軍") ? .gold : .neutral) }
                if hiddenEntries.isEmpty, let s = profile?.streakText {
                    StatusPill(text: s, kind: s.contains("勝") ? .gold : .neutral)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    /// 「Do Bronx」· 巴西 · 輕量級
    private var subtitle: String {
        var parts: [String] = []
        if let n = bio?.nickname, !n.isEmpty { parts.append("「\(n)」") }
        if let c = bio?.country ?? fighter.country { parts.append(c) }
        if let w = WeightClassName.zh(bio?.weightClass) { parts.append(w) }
        return parts.joined(separator: " · ")
    }

    /// 排名，例「輕量級 #3 ▲2」
    private var rankText: [String] {
        rankings.entries(forFighter: fighter.id).prefix(2).map { e in
            RankText.label(division: e.division.nameZh, rank: e.entry.rank)
                + (spoiler.enabled ? "" : (RankText.moveText(e.entry.move).map { " \($0)" } ?? ""))
        }
    }

    // MARK: - 概覽

    @ViewBuilder private func statsGrid(_ p: FighterProfile) -> some View {
        let b = p.bio
        let totalWins = b.record.flatMap { $0.split(separator: "-").first.flatMap { Int($0) } }
        let ko = b.koRecord.flatMap { $0.split(separator: "-").first.flatMap { Int($0) } }
        let sub = b.subRecord.flatMap { $0.split(separator: "-").first.flatMap { Int($0) } }
        let dec: Int? = { if let t = totalWins, let k = ko, let s = sub, t - k - s >= 0 { return t - k - s }; return nil }()
        let hide = !hiddenEntries.isEmpty
        let items: [(String, String?)] = [
            ("KO 勝", hide ? "?" : ko.map(String.init)), ("降服勝", hide ? "?" : sub.map(String.init)), ("判定勝", hide ? "?" : dec.map(String.init)),
            ("身高 cm", Units.cm(fromHeight: b.height).map { $0.replacingOccurrences(of: " cm", with: "") }),
            ("臂展 cm", Units.cm(fromInches: b.reach).map { $0.replacingOccurrences(of: " cm", with: "") }),
            ("年齡", b.age.map(String.init)),
        ]
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 14) {
            ForEach(items, id: \.0) { item in
                VStack(spacing: 2) {
                    Text(item.1 ?? "—").font(.octHeavy(26)).monospacedDigit().foregroundStyle(.white)
                    Text(item.0).font(.caption).foregroundStyle(Color.ink3)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .octCard()
    }

    /// 近 5 場：勝綠、敗灰，下面小字方式
    @ViewBuilder private func form(_ p: FighterProfile) -> some View {
        let last5 = Array(p.played.prefix(5))
        if !last5.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "近 5 場", trailing: "新 → 舊")
                HStack(spacing: 10) {
                    ForEach(last5) { f in
                        VStack(spacing: 4) {
                            OutcomeBadge(outcome: f.outcome, size: 36, hidden: spoiler.isHidden(entry: f))
                            Text(spoiler.isHidden(entry: f) || f.methodShort.isEmpty ? " " : f.methodShort).font(.caption2).foregroundStyle(Color.ink3)
                        }
                    }
                    Spacer()
                }
                .octCard(radius: Space.rowRadius, padding: 12)
            }
            .padding(.top, 8)
        }
    }

    /// 下一場：先找已公布的戰卡（點了進對戰詳情），沒有就用 ESPN 戰史裡未打的那場
    @ViewBuilder private func nextFight(_ p: FighterProfile) -> some View {
        if let fb = history.upcomingMerged(with: store.file).upcomingBout(for: fighter.id) {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "下一場")
                NavigationLink(value: fb.bout) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(fb.event.title).font(.headline).foregroundStyle(.white).lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Color.ink3)
                        }
                        HStack(spacing: 10) {
                            Text("vs").foregroundStyle(Color.ink3)
                            Headshot(fighter: fb.opponent, color: .hairline, size: 36)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(fb.opponent.name).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                if let r = fb.opponent.record { Text(r).font(.caption.monospacedDigit()).foregroundStyle(Color.ink3) }
                            }
                        }
                        Text(([SegmentName.text(fb.bout.segment)] + [fb.bout.metaText]).joined(separator: " · ")
                             + ((fb.bout.scheduledAt ?? fb.event.startAt).map { " · \(TW.time($0))" } ?? ""))
                            .font(.footnote).foregroundStyle(Color.ink2)
                        if isFavorite {
                            Label("已收藏，開打前 15 分鐘會提醒你", systemImage: "bell.fill")
                                .font(.caption).foregroundStyle(Color.octGold)
                        }
                    }
                    .octCard(radius: Space.rowRadius, padding: 12)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 8)
        } else if let u = p.upcoming {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "下一場")
                VStack(alignment: .leading, spacing: 4) {
                    if let e = u.eventName { Text(e).font(.headline) }
                    if let o = u.opponentName { Text("vs \(o)").font(.subheadline) }
                    if let d = u.date { Text(TW.time(d)).font(.footnote).foregroundStyle(Color.ink2) }
                }
                .octCard(radius: Space.rowRadius, padding: 12)
            }
            .padding(.top, 8)
        }
    }

    /// 相關新聞：標題或摘要提到這位選手（全名，或 4 字以上的姓），最多 5 則
    private var relatedItems: [NewsItem] {
        let name = bio?.name ?? fighter.name
        guard !name.isEmpty else { return [] }
        return (news.file?.items ?? []).filter { NameMatch.mentions($0.title + " " + ($0.summary ?? ""), name: name) }
    }

    @ViewBuilder private var relatedNews: some View {
        let items = relatedItems
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "相關新聞", trailing: "最近 7 天")
                VStack(spacing: 0) {
                    ForEach(Array(items.prefix(5).enumerated()), id: \.element.id) { i, item in
                        Button { if spoiler.hides(item) { spoiler.reveal(news: item.id) } else { readingNews = item } } label: {
                            NewsRow(item: item, zh: chineseNews ? news.zh[item.id] : nil, fans: [])
                        }
                        .buttonStyle(.plain)
                        if i < min(items.count, 5) - 1 { Divider().overlay(Color.hairline) }
                    }
                }
                .octCard(radius: Space.rowRadius, padding: 12)
            }
            .padding(.top, 8)
        }
    }

    @ViewBuilder private var details: some View {
        if let b = bio {
            let items: [(String, String?)] = [
                ("體重", b.weight.map { w in Units.kg(fromLbs: w).map { "\($0)（\(w)）" } ?? w }),
                ("架式", b.stance),
                ("風格", b.style),
                ("團隊", b.association),
                ("出生", b.dob),
            ]
            let shown: [(String, String)] = items.compactMap { item in item.1.map { (item.0, $0) } }
            if !shown.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "選手資料")
                    VStack(spacing: 0) {
                        ForEach(Array(shown.enumerated()), id: \.offset) { i, item in
                            HStack(alignment: .firstTextBaseline) {
                                Text(item.0).foregroundStyle(Color.ink2)
                                Spacer()
                                Text(item.1).foregroundStyle(.white).multilineTextAlignment(.trailing)
                            }
                            .font(.subheadline)
                            .padding(.vertical, 10)
                            if i < shown.count - 1 { Divider().overlay(Color.hairline) }
                        }
                    }
                    .octCard(radius: Space.rowRadius, padding: 12)
                }
                .padding(.top, 8)
            }
        }
    }

    // MARK: - 戰史

    @ViewBuilder private func fightHistory(_ p: FighterProfile) -> some View {
        if p.played.isEmpty {
            Text("沒有戰史資料").foregroundStyle(Color.ink2).frame(maxWidth: .infinity).padding(.top, 30)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(p.played.enumerated()), id: \.element.id) { i, f in
                    historyRow(f)
                    if i < p.played.count - 1 { Divider().overlay(Color.hairline) }
                }
                if p.hasMore {
                    Divider().overlay(Color.hairline)
                    Button {
                        Task { await loadMore() }
                    } label: {
                        HStack {
                            if loadingMore { ProgressView() }
                            Text(loadingMore ? "載入中…" : "載入更多（共 \(p.playedFlags.filter { $0 }.count) 場）")
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .disabled(loadingMore)
                }
            }
            .octCard(radius: Space.rowRadius, padding: 12)
        }
    }

    private func historyRow(_ f: FightEntry) -> some View {
        let opp = Fighter(id: f.opponentId ?? "", name: f.opponentName ?? "對手", record: nil, country: nil,
                          headshotUrl: f.opponentId.map(FighterBio.headshot))
        return NavigationLink(value: opp) {
            HStack(alignment: .center, spacing: 12) {
                OutcomeBadge(outcome: f.outcome, size: 30, hidden: spoiler.isHidden(entry: f))
                VStack(alignment: .leading, spacing: 2) {
                    Text("vs \(f.opponentName ?? "—")").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    if !f.summary.isEmpty && !spoiler.isHidden(entry: f) { Text(f.summary).font(.caption).foregroundStyle(f.outcome == "W" ? Color.octGold : Color.ink2) }
                    Text([f.eventName, f.date.map(TW.date)].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption2).foregroundStyle(Color.ink3).lineLimit(1)
                }
                Spacer()
                if spoiler.isHidden(entry: f) {
                    RevealChip(boutId: f.id)
                }
                if f.opponentId != nil { Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.ink3) }
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(f.opponentId == nil)
    }

    // MARK: - 載入

    private func load(force: Bool = false) async {
        if profile == nil { profile = AthleteService.cached(fighter.id) }
        // 快取 6 小時內就不重抓（下拉可強制更新）
        if !force, let p = profile, Date().timeIntervalSince(p.fetchedAt) < 6 * 3600 { return }
        loading = true
        defer { loading = false }
        do {
            let p = try await AthleteService.load(fighter.id, previous: profile)
            profile = p
            errorText = nil
            AthleteService.save(p)
            favorites.refresh(from: p.bio.fighter)
        } catch {
            errorText = profile == nil ? "連不上 ESPN 選手資料，請確認網路後重試" : "離線中，顯示上次的資料"
        }
    }

    /// 圖表要完整戰史：一直載入更多直到載完（沒進展就停，避免卡在抓不到的場次）
    private func loadAll() async {
        guard !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        var guardCount = 0
        while let p = profile, p.hasMore, guardCount < 40 {
            let before = p.fights.count
            let more = await AthleteService.loadMore(p)
            profile = more
            AthleteService.save(more)
            guardCount += 1
            if more.fights.count == before { break }
        }
    }

    private func loadMore() async {
        guard let p = profile else { return }
        loadingMore = true
        defer { loadingMore = false }
        let more = await AthleteService.loadMore(p)
        profile = more
        AthleteService.save(more)
    }
}
