import SwiftUI

/// 對戰詳情：兩位選手、勝率與賠率、身體數據比較、近 5 場。點頭像進選手頁。
struct BoutDetailView: View {
    @AppStorage("showOdds") private var showOdds = true
    let bout: Bout
    @EnvironmentObject var store: EventStore
    @EnvironmentObject var history: HistoryStore
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var spoiler: SpoilerStore
    @State private var red: FighterProfile?
    @State private var blue: FighterProfile?
    @State private var loading = false

    /// 這場所屬的賽事（預測要記賽事名）
    private var event: FightEvent? {
        (store.file?.events ?? []).first { $0.bouts.contains { $0.id == bout.id } }
            ?? history.events.values.joined().first { $0.bouts.contains { $0.id == bout.id } }
    }

    /// 下一場的戰況會即時更新，所以優先用 events.json 裡的版本
    private var shown: Bout {
        for ev in store.file?.events ?? [] {
            if let b = ev.bouts.first(where: { $0.id == bout.id }) { return b }
        }
        return bout
    }

    var body: some View {
        let real = shown
        let b = spoiler.masked(real)
        ScrollView {
            VStack(alignment: .leading, spacing: Space.gap) {
                headerCard(b)
                PredictCard(bout: real, event: event)
                if real.status == "post" {
                    if spoiler.isHidden(real) {
                        SpoilerShield(title: "結果已隱藏", message: "防暴雷模式開啟中。看完回放再揭曉，賽後重點（勝方、勝法、回合、裁判分數、相關新聞）才會出現。",
                                      button: "揭曉這場結果") { spoiler.reveal(bout: real.id) }
                    } else {
                        PostFightCard(bout: real, event: event)
                    }
                }
                compare(b)
                if loading && (red == nil || blue == nil) {
                    ProgressView("載入選手資料…").frame(maxWidth: .infinity).padding(.vertical, 20)
                }
                Text("選手資料：ESPN。勝率是把各家賠率去掉莊家抽水後換算。")
                    .font(.caption).foregroundStyle(Color.ink3)
            }
            .padding(.horizontal, Space.screen)
            .padding(.bottom, Space.section)
        }
        .background(Color.octBG.ignoresSafeArea())
        .navigationTitle("對戰詳情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if b.status == "pre" { ToolbarItem(placement: .topBarTrailing) { BoutStarButton(bout: b) } }
        }
        .task(id: bout.id) { await load() }
    }

    // MARK: - 上方卡片

    private func headerCard(_ b: Bout) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 6) {
                if b.order == 1 { StatusPill(text: "主賽") }
                if b.titleFight == true { StatusPill(text: "冠軍戰", kind: .title) }
                Text(b.metaText).font(.footnote).foregroundStyle(Color.ink2)
            }
            HStack(alignment: .top) {
                corner(b.red, color: .cornerRed, won: b.winner == "red", lost: b.winner == "blue")
                Text("VS").font(.octHeavy(20)).foregroundStyle(Color.ink3).padding(.top, 30)
                corner(b.blue, color: .cornerBlue, won: b.winner == "blue", lost: b.winner == "red")
            }
            status(b)
            if showOdds, let o = b.odds {
                VStack(spacing: 4) {
                    WinProbabilityBar(odds: o)
                    Text("去抽水勝率 · 賠率 \(american(o.red)) / \(american(o.blue))" + (o.books.map { " · \($0) 家平均" } ?? ""))
                        .font(.caption.monospacedDigit()).foregroundStyle(Color.ink3)
                }
            }
        }
        .octCard()
    }

    private func corner(_ f: Fighter, color: Color, won: Bool, lost: Bool) -> some View {
        NavigationLink(value: f) {
            VStack(spacing: 6) {
                Headshot(fighter: f, color: won || favorites.contains(f.id) ? .octGold : color, size: 80)
                HStack(spacing: 3) {
                    Text(f.name).font(.headline).foregroundStyle(lost ? Color.ink3 : .white)
                        .lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.7)
                    if favorites.contains(f.id) { Image(systemName: "star.fill").font(.caption2).foregroundStyle(Color.octGold) }
                }
                if let r = f.record { Text(r).font(.footnote.monospacedDigit()).foregroundStyle(Color.ink2) }
                Text("選手頁 ›").font(.caption).foregroundStyle(Color.ink3)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func status(_ b: Bout) -> some View {
        if b.status == "in" {
            StatusPill(text: "直播中 · " + b.liveText, kind: .live)
        } else if b.status == "post" {
            VStack(spacing: 3) {
                if let w = b.winner {
                    Text("\(w == "red" ? b.red.name : b.blue.name) 勝").font(.headline).foregroundStyle(Color.octGold)
                }
                if let s = b.result?.summary, !s.isEmpty {
                    Text(s).font(.footnote).foregroundStyle(Color.ink2).multilineTextAlignment(.center)
                } else {
                    Text(b.statusText ?? "已結束").font(.footnote).foregroundStyle(Color.ink2)
                }
            }
        } else if let t = b.scheduledAt {
            Text("\(SegmentName.text(b.segment)) · \(TW.time(t)) 開打").font(.subheadline.weight(.semibold))
        }
    }

    // MARK: - 比較

    @ViewBuilder private func compare(_ b: Bout) -> some View {
        let rb = red?.bio, bb = blue?.bio
        // 防暴雷：最近一場還沒揭曉的選手，戰績與 KO／降服勝都會洩漏結果
        let hr = red?.played.contains { spoiler.isHidden(entry: $0) } ?? false
        let hb = blue?.played.contains { spoiler.isHidden(entry: $0) } ?? false
        let rows: [(String, String?, String?)] = [
            ("戰績", guarded(rb?.record ?? b.red.record, hr), guarded(bb?.record ?? b.blue.record, hb)),
            ("年齡", rb?.age.map { "\($0) 歲" }, bb?.age.map { "\($0) 歲" }),
            ("身高", Units.cm(fromHeight: rb?.height), Units.cm(fromHeight: bb?.height)),
            ("臂展", Units.cm(fromInches: rb?.reach), Units.cm(fromInches: bb?.reach)),
            ("架式", rb?.stance, bb?.stance),
            ("KO 勝", guarded(wins(rb?.koRecord), hr), guarded(wins(bb?.koRecord), hb)),
            ("降服勝", guarded(wins(rb?.subRecord), hr), guarded(wins(bb?.subRecord), hb)),
            ("國家", rb?.country ?? b.red.country, bb?.country ?? b.blue.country),
        ]
        let shownRows = rows.filter { $0.1 != nil || $0.2 != nil }
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "選手比較")
            NavigationLink(value: CompareRoute(a: b.red, b: b.blue)) {
                HStack {
                    Image(systemName: "chart.bar.xaxis")
                    Text("完整對比（勝法分布、勝率、近況）")
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption)
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                .octCard(radius: Space.rowRadius, padding: 12)
            }
            .buttonStyle(.plain)
            VStack(spacing: 0) {
                ForEach(Array(shownRows.enumerated()), id: \.offset) { i, row in
                    tape(row.0, row.1, row.2)
                    if i < shownRows.count - 1 { Divider().overlay(Color.hairline) }
                }
                if red != nil || blue != nil {
                    Divider().overlay(Color.hairline)
                    HStack {
                        FormDots(profile: red).frame(maxWidth: .infinity, alignment: .leading)
                        Text("近 5 場").font(.caption).foregroundStyle(Color.ink3).frame(width: 64)
                        FormDots(profile: blue).frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .padding(.vertical, 10)
                }
            }
            .octCard(radius: Space.rowRadius, padding: 12)
        }
        .padding(.top, 8)
    }

    private func tape(_ label: String, _ l: String?, _ r: String?) -> some View {
        HStack {
            Text(l ?? "—").frame(maxWidth: .infinity, alignment: .leading)
            Text(label).font(.caption).foregroundStyle(Color.ink3).frame(width: 64)
            Text(r ?? "—").frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.subheadline.monospacedDigit())
        .lineLimit(1).minimumScaleFactor(0.7)
        .padding(.vertical, 10)
    }

    private func guarded(_ v: String?, _ hide: Bool) -> String? { hide && v != nil ? "?" : v }

    private func wins(_ wl: String?) -> String? {
        wl?.split(separator: "-").first.map(String.init)
    }

    private func american(_ n: Int) -> String { n > 0 ? "+\(n)" : "\(n)" }

    private func load() async {
        let b = shown
        red = AthleteService.cached(b.red.id)
        blue = AthleteService.cached(b.blue.id)
        loading = true
        defer { loading = false }
        async let r = fresh(b.red.id, red)
        async let l = fresh(b.blue.id, blue)
        let (nr, nl) = await (r, l)
        if let nr { red = nr }
        if let nl { blue = nl }
    }

    /// 快取 6 小時內直接用，否則重抓並存起來
    private func fresh(_ id: String, _ cached: FighterProfile?) async -> FighterProfile? {
        guard !id.isEmpty else { return nil }
        if let c = cached, Date().timeIntervalSince(c.fetchedAt) < 6 * 3600 { return c }
        guard let p = try? await AthleteService.load(id, previous: cached) else { return nil }
        AthleteService.save(p)
        return p
    }
}

/// 近 5 場勝負小方塊：勝綠、敗灰
struct FormDots: View {
    let profile: FighterProfile?

    @EnvironmentObject var spoiler: SpoilerStore

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array((profile?.played.prefix(5) ?? []).enumerated()), id: \.offset) { _, f in
                OutcomeBadge(outcome: f.outcome, size: 20, hidden: spoiler.isHidden(entry: f))
            }
        }
    }
}

/// 勝／敗／和／無效 小方塊
struct OutcomeBadge: View {
    let outcome: String?
    var size: CGFloat = 24
    /// 防暴雷：只顯示「？」
    var hidden = false

    var body: some View {
        Text(hidden ? "?" : letter).font(.system(size: size * 0.5, weight: .bold))
            .foregroundStyle(outcome == "W" && !hidden ? Color.black : Color.ink2)
            .frame(width: size, height: size)
            .background(outcome == "W" && !hidden ? Color.octWin : Color.octCard2, in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
            .accessibilityLabel(hidden ? "結果已隱藏" : letter)
    }

    private var letter: String {
        switch outcome { case "W": return "勝"; case "L": return "敗"; case "NC": return "無"; default: return "和" }
    }
}
