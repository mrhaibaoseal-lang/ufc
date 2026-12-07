import SwiftUI

// 預言家回顧：每週／每年的命中率、最佳一週、冷門神預測、徽章進度，可轉成圖卡分享。
// 全部由本機預測紀錄（Pick）算出來，不另外存資料。

/// 以台灣時間、週一為一週起點的曆法
enum RecapCalendar {
    static let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TW.zone
        c.firstWeekday = 2
        c.minimumDaysInFirstWeek = 4
        return c
    }()

    static func weekStart(_ d: Date) -> Date {
        cal.dateInterval(of: .weekOfYear, for: d)?.start ?? d
    }
    static func year(_ d: Date) -> Int { cal.component(.year, from: d) }
    static func weekEnd(_ start: Date) -> Date { cal.date(byAdding: .day, value: 6, to: start) ?? start }
    static func weekLabel(_ start: Date) -> String { "\(TW.monthDay(start)) – \(TW.monthDay(weekEnd(start)))" }
}

extension Pick {
    /// 回顧用的日期：開打時間，沒有就用下注時間
    var recapDate: Date { scheduledAt ?? madeAt }
    var isSettled: Bool { outcome == .won || outcome == .lost }
}

/// 一段期間（一週或一年）的回顧數字
struct RecapSummary {
    var title: String
    var subtitle: String
    var settled = 0, won = 0, points = 0
    var underdogWins = 0, methodHits = 0, roundHits = 0
    var bestStreak = 0
    var events = 0
    var bookSample = 0, bookHits = 0, bookYouHits = 0
    var bestDivision: DivisionStat?
    /// 冷門神預測：押中且賠率最高的一場
    var bestUpset: Pick?
    /// 最佳一週（年度回顧才有）
    var bestWeek: WeekLine?
    /// 年度每月積分（1…12），週回顧是週一到週日每天
    var bars: [Bar] = []
    var badges: [Badge] = []

    struct WeekLine { var start: Date; var points: Int; var won: Int; var settled: Int }
    struct Bar: Identifiable { let id: Int; let label: String; let value: Int }

    var hitRate: Double? { settled > 0 ? Double(won) / Double(settled) : nil }
    var hitRateText: String { hitRate.map { "\(Int(($0 * 100).rounded()))%" } ?? "—" }
    var isEmpty: Bool { settled == 0 }

    /// 一句話總評
    var verdict: String {
        guard let r = hitRate else { return "" }
        if settled < 3 { return "樣本還少，多預測幾場才準。" }
        if bookSample >= 3, bookYouHits > bookHits { return "你比莊家準 🎯" }
        switch r {
        case 0.8...: return "神準，簡直是預言家 🔮"
        case 0.65..<0.8: return "命中率相當漂亮"
        case 0.5..<0.65: return "穩穩過半"
        default: return "還在磨練眼光"
        }
    }

    init(title: String, subtitle: String, picks: [Pick]) {
        self.title = title
        self.subtitle = subtitle
        let done = picks.filter(\.isSettled).sorted { $0.recapDate < $1.recapDate }
        events = Set(done.map(\.eventId).filter { !$0.isEmpty }).count
        var run = 0
        var divs: [String: DivisionStat] = [:]
        for p in done {
            let dn = WeightClassName.zh(p.weightClass) ?? "其他"
            var d = divs[dn] ?? DivisionStat(name: dn)
            d.total += 1
            if p.outcome == .won { d.won += 1 }
            divs[dn] = d
            settled += 1
            points += p.points
            if let fav = p.favSide, let w = p.winnerSide {
                bookSample += 1
                if fav == w { bookHits += 1 }
                if p.outcome == .won { bookYouHits += 1 }
            }
            if p.outcome == .won {
                won += 1; run += 1
                bestStreak = max(bestStreak, run)
                if p.isUnderdog { underdogWins += 1 }
                if p.methodHit { methodHits += 1 }
                if p.roundHit { roundHits += 1 }
                if p.isUnderdog, (p.odds ?? 0) > (bestUpset?.odds ?? 0) { bestUpset = p }
            } else {
                run = 0
            }
        }
        // 樣本至少 2 場才排最佳量級，免得 1/1 = 100% 搶第一
        bestDivision = divs.values.filter { $0.total >= 2 }
            .max { $0.rate != $1.rate ? $0.rate < $1.rate : $0.total < $1.total }
    }

    // MARK: 建構

    /// 某一週（weekStart = 週一 0 點，台灣時間）
    static func week(_ start: Date, picks: [Pick], badges: [String: Date]) -> RecapSummary {
        let end = RecapCalendar.cal.date(byAdding: .day, value: 7, to: start) ?? start
        let list = picks.filter { $0.isSettled && $0.recapDate >= start && $0.recapDate < end }
        var s = RecapSummary(title: "本週回顧", subtitle: RecapCalendar.weekLabel(start), picks: list)
        let names = ["一", "二", "三", "四", "五", "六", "日"]
        s.bars = (0..<7).map { i in
            let day = RecapCalendar.cal.date(byAdding: .day, value: i, to: start) ?? start
            let next = RecapCalendar.cal.date(byAdding: .day, value: 1, to: day) ?? day
            return Bar(id: i, label: names[i], value: list.filter { $0.recapDate >= day && $0.recapDate < next }.reduce(0) { $0 + $1.points })
        }
        s.badges = unlockedBadges(badges, from: start, to: end)
        return s
    }

    /// 某一年（台灣時間）
    static func year(_ y: Int, picks: [Pick], badges: [String: Date]) -> RecapSummary {
        let list = picks.filter { $0.isSettled && RecapCalendar.year($0.recapDate) == y }
        var s = RecapSummary(title: "\(y) 年度回顧", subtitle: "預言家", picks: list)
        s.bestWeek = bestWeek(of: list)
        s.bars = (1...12).map { m in
            Bar(id: m, label: "\(m)", value: list.filter { RecapCalendar.cal.component(.month, from: $0.recapDate) == m }.reduce(0) { $0 + $1.points })
        }
        let cal = RecapCalendar.cal
        let from = cal.date(from: DateComponents(year: y, month: 1, day: 1)) ?? .distantPast
        let to = cal.date(from: DateComponents(year: y + 1, month: 1, day: 1)) ?? .distantFuture
        s.badges = unlockedBadges(badges, from: from, to: to)
        return s
    }

    static func bestWeek(of list: [Pick]) -> WeekLine? {
        let groups = Dictionary(grouping: list.filter(\.isSettled)) { RecapCalendar.weekStart($0.recapDate) }
        let lines = groups.map { start, ps in
            WeekLine(start: start, points: ps.reduce(0) { $0 + $1.points }, won: ps.filter { $0.outcome == .won }.count, settled: ps.count)
        }
        return lines.max {
            if $0.points != $1.points { return $0.points < $1.points }
            if $0.won != $1.won { return $0.won < $1.won }
            return $0.start > $1.start   // 同分取較早的一週
        }
    }

    private static func unlockedBadges(_ m: [String: Date], from: Date, to: Date) -> [Badge] {
        BadgeCatalog.all.filter { b in m[b.id].map { $0 >= from && $0 < to } ?? false }
    }
}

// MARK: - 圖卡（畫面上與分享共用）

struct RecapCard: View {
    let s: RecapSummary
    /// 徽章進度（還沒解鎖的、離目標最近的一個）
    var nextBadge: (Badge, Int)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "wand.and.stars").foregroundStyle(Color.octGold)
                Text(s.title).font(.octHeavy(22)).foregroundStyle(.white)
                Spacer()
                Text(s.subtitle).font(.caption.bold()).foregroundStyle(Color.ink3)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(s.hitRateText).font(.octHeavy(60).monospacedDigit()).foregroundStyle(Color.octGold)
                Text("命中率").font(.title3.bold()).foregroundStyle(Color.ink2)
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(s.points)").font(.octHeavy(28).monospacedDigit()).foregroundStyle(.white)
                    Text("分").font(.caption).foregroundStyle(Color.ink3)
                }
            }
            Text("\(s.won)/\(s.settled) 場猜中 · \(s.events) 場賽事" + (s.verdict.isEmpty ? "" : " · \(s.verdict)"))
                .font(.footnote).foregroundStyle(Color.ink2).lineLimit(2)

            bars

            Divider().overlay(Color.hairline)

            VStack(alignment: .leading, spacing: 8) {
                if let u = s.bestUpset {
                    line("冷門神預測", "\(u.pickedName)（\(oddsText(u.odds))）+\(u.points)", gold: true)
                }
                if let w = s.bestWeek {
                    line("最佳一週", "\(RecapCalendar.weekLabel(w.start)) · \(w.won)/\(w.settled) · \(w.points) 分")
                }
                if let d = s.bestDivision {
                    line("最準量級", "\(d.name) \(d.won)/\(d.total)")
                }
                if s.bookSample > 0 {
                    line("你 vs 莊家", "\(s.bookYouHits)/\(s.bookSample) vs \(s.bookHits)/\(s.bookSample)")
                }
                line("最長連勝", "\(s.bestStreak) 場 · 押中冷門 \(s.underdogWins) · 勝法 \(s.methodHits)")
            }
            Spacer(minLength: 0)
            footer
        }
        .padding(20)
        .frame(width: 360, height: 480)
        .background(LinearGradient(colors: [Color(red: 0.16, green: 0.13, blue: 0.05), Color.octBG], startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    private var bars: some View {
        let top = max(1, s.bars.map(\.value).max() ?? 1)
        return HStack(alignment: .bottom, spacing: 4) {
            ForEach(s.bars) { b in
                VStack(spacing: 3) {
                    Capsule().fill(b.value > 0 ? Color.octGold : Color.white.opacity(0.10))
                        .frame(height: max(4, 44 * CGFloat(b.value) / CGFloat(top)))
                    Text(b.label).font(.system(size: 9)).foregroundStyle(Color.ink3)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 62, alignment: .bottom)
    }

    @ViewBuilder private var footer: some View {
        if !s.badges.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("這段期間解鎖 \(s.badges.count) 個徽章").font(.caption).foregroundStyle(Color.ink3)
                HStack(spacing: 6) {
                    ForEach(s.badges.prefix(7)) { BadgeMedal(badge: $0, size: 32) }
                    if s.badges.count > 7 { Text("+\(s.badges.count - 7)").font(.caption.bold()).foregroundStyle(Color.ink2) }
                }
            }
        } else if let (b, n) = nextBadge {
            HStack(spacing: 8) {
                BadgeMedal(badge: b, unlocked: false, size: 32)
                Text("下一個徽章：\(b.name)（\(n)/\(b.target)）").font(.caption).foregroundStyle(Color.ink3)
            }
        }
        Text("UFC FightCard").font(.caption2.bold()).foregroundStyle(Color.ink3)
    }

    private func line(_ a: String, _ b: String, gold: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(a).font(.caption).foregroundStyle(Color.ink3)
            Spacer(minLength: 8)
            Text(b).font(.footnote.weight(.semibold)).foregroundStyle(gold ? Color.octGold : .white)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private func oddsText(_ o: Int?) -> String {
        guard let o else { return "冷門" }
        return o > 0 ? "+\(o)" : "\(o)"
    }
}

// MARK: - 回顧頁

struct PicksRecapView: View {
    @EnvironmentObject var picks: PicksStore
    @EnvironmentObject var badges: BadgeStore

    private enum Mode: String, CaseIterable, Identifiable {
        case week = "每週", year = "年度"
        var id: String { rawValue }
    }

    @State private var mode: Mode = .week
    @State private var weekStart = RecapCalendar.weekStart(Date())
    @State private var year = RecapCalendar.year(Date())
    @State private var started = false
    @State private var shareImage: UIImage?

    private var settled: [Pick] { picks.all.filter(\.isSettled) }

    private var summary: RecapSummary {
        let all = Array(picks.picks.values)
        return mode == .week
            ? .week(weekStart, picks: all, badges: badges.unlocked)
            : .year(year, picks: all, badges: badges.unlocked)
    }

    /// 還沒解鎖、進度最高的徽章（只有一次性成就沒進度的略過）
    private var nextBadge: (Badge, Int)? {
        BadgeCatalog.all
            .filter { !badges.isUnlocked($0) && $0.target > 1 }
            .map { ($0, badges.progress($0)) }
            .max { Double($0.1) / Double($0.0.target) < Double($1.1) / Double($1.0.target) }
    }

    private var years: [Int] {
        let ys = Set(settled.map { RecapCalendar.year($0.recapDate) })
        return ys.isEmpty ? [RecapCalendar.year(Date())] : ys.sorted()
    }

    var body: some View {
        let s = summary
        ScrollView {
            VStack(spacing: Space.gap) {
                Picker("期間", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                stepper

                if s.isEmpty {
                    ContentUnavailableView(mode == .week ? "這週還沒有結算的預測" : "這一年還沒有結算的預測",
                                           systemImage: "wand.and.stars",
                                           description: Text("預測的比賽打完、App 讀到結果後就會出現在這裡。"))
                        .frame(minHeight: 280)
                } else {
                    RecapCard(s: s, nextBadge: nextBadge)
                        .clipShape(RoundedRectangle(cornerRadius: Space.bigRadius, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Space.bigRadius, style: .continuous).stroke(Color.octGold.opacity(0.35), lineWidth: 1))
                        .frame(maxWidth: .infinity)
                    details(s)
                }
            }
            .padding(.horizontal, Space.screen)
            .padding(.bottom, Space.section)
        }
        .background(Color.octBG.ignoresSafeArea())
        .navigationTitle("預言家回顧")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { startOnLatest(); renderShare() }
        .onChange(of: mode) { _, _ in renderShare() }
        .onChange(of: weekStart) { _, _ in renderShare() }
        .onChange(of: year) { _, _ in renderShare() }
        .onChange(of: picks.picks) { _, _ in renderShare() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let img = shareImage, !s.isEmpty {
                    ShareLink(item: Image(uiImage: img),
                              preview: SharePreview(s.title, image: Image(uiImage: img))) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
        }
    }

    // 上一期／下一期
    @ViewBuilder private var stepper: some View {
        HStack {
            Button { step(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 36) }
                .disabled(!canStep(-1))
            Spacer()
            Text(mode == .week ? RecapCalendar.weekLabel(weekStart) + (weekStart == RecapCalendar.weekStart(Date()) ? "（本週）" : "")
                               : "\(year) 年")
                .font(.headline.monospacedDigit())
            Spacer()
            Button { step(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 36) }
                .disabled(!canStep(1))
        }
        .foregroundStyle(.white)
    }

    private func canStep(_ d: Int) -> Bool {
        switch mode {
        case .week:
            let cur = RecapCalendar.weekStart(Date())
            let next = RecapCalendar.cal.date(byAdding: .day, value: 7 * d, to: weekStart) ?? weekStart
            if d > 0 { return next <= cur }
            let first = settled.map { RecapCalendar.weekStart($0.recapDate) }.min() ?? cur
            return next >= first
        case .year:
            return d > 0 ? year < (years.last ?? year) : year > (years.first ?? year)
        }
    }

    private func step(_ d: Int) {
        guard canStep(d) else { return }
        if mode == .week {
            weekStart = RecapCalendar.cal.date(byAdding: .day, value: 7 * d, to: weekStart) ?? weekStart
        } else {
            year += d
        }
    }

    /// 第一次進來：停在最近一個有結算預測的那週／那年
    private func startOnLatest() {
        guard !started else { return }
        started = true
        if let last = settled.first?.recapDate {
            weekStart = RecapCalendar.weekStart(last)
            year = RecapCalendar.year(last)
        }
    }

    @MainActor private func renderShare() {
        let s = summary
        guard !s.isEmpty else { shareImage = nil; return }
        let r = ImageRenderer(content: RecapCard(s: s, nextBadge: nextBadge).environment(\.colorScheme, .dark))
        r.scale = 3
        shareImage = r.uiImage
    }

    // 圖卡下面：這段期間的每一場
    @ViewBuilder private func details(_ s: RecapSummary) -> some View {
        let list = settled.filter { p in
            mode == .week
                ? RecapCalendar.weekStart(p.recapDate) == weekStart
                : RecapCalendar.year(p.recapDate) == year
        }
        if mode == .week {
            VStack(alignment: .leading, spacing: 8) {
                Text("這週的預測").font(.footnote.weight(.semibold)).foregroundStyle(Color.ink3)
                ForEach(list) { p in
                    HStack(spacing: 10) {
                        Image(systemName: p.outcome == .won ? "checkmark.circle.fill" : "xmark.circle")
                            .foregroundStyle(p.outcome == .won ? Color.octGold : Color.ink3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(p.redName) vs \(p.blueName)").font(.subheadline).foregroundStyle(.white).lineLimit(1)
                            Text("押 \(p.pickedName)" + (p.isUnderdog ? "（冷門）" : "")).font(.caption).foregroundStyle(Color.ink2).lineLimit(1)
                        }
                        Spacer()
                        Text(p.outcome == .won ? "+\(p.points)" : "0").font(.subheadline.bold().monospacedDigit())
                            .foregroundStyle(p.outcome == .won ? Color.octGold : Color.ink3)
                    }
                    .padding(12)
                    .background(Color.octCard, in: RoundedRectangle(cornerRadius: Space.rowRadius, style: .continuous))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
