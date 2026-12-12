import SwiftUI

// 預言家：在即將開打的戰卡上預測勝方（可加勝法、回合），賽後依結果自動計分。
// 全部存在本機 UserDefaults（picks.v1），不需要帳號。

/// 預測的勝法：只分三類，DQ 算 KO/TKO 以外的「其他」不給勝法分
enum PickMethod: String, Codable, CaseIterable, Identifiable {
    case ko = "KO/TKO", sub = "Submission", dec = "Decision"
    var id: String { rawValue }
    var text: String {
        switch self { case .ko: return "KO/TKO"; case .sub: return "降服"; case .dec: return "判定" }
    }
}

struct Pick: Codable, Identifiable, Hashable {
    enum Outcome: String, Codable { case pending, won, lost, void }

    let id: String            // = boutId
    var eventId: String
    var eventTitle: String
    var scheduledAt: Date?
    var redName: String
    var blueName: String
    var side: String          // red / blue
    var method: PickMethod?
    var round: Int?
    var odds: Int?            // 下注時所選那方的美式賠率（快照）
    var madeAt: Date

    // 結算
    var outcome: Outcome = .pending
    var points: Int = 0
    var methodHit: Bool = false
    var roundHit: Bool = false
    var resultText: String?
    var gradedAt: Date?

    // v0.15：量級命中率、莊家（賠率熱門）比較用。舊預測缺的欄位在結算時補
    var weightClass: String?
    var favSide: String?      // 賠率熱門那方（賠率數字較小的）；沒賠率 nil
    var winnerSide: String?   // 實際勝方

    var pickedName: String { side == "red" ? redName : blueName }
    var isUnderdog: Bool { (odds ?? 0) > 0 }
}

extension Odds {
    /// 賠率熱門那方（美式賠率數字小的）；兩邊一樣或缺 → nil
    var favoriteSide: String? {
        if red == blue { return nil }
        return red < blue ? "red" : "blue"
    }
}

/// 計分規則（顯示在說明頁，改這裡就好）
enum PickScoring {
    static let winner = 10
    static let method = 5
    static let round = 5
    static let underdogCap = 30

    /// 押冷門加分：美式賠率 +250 → +25，最多 +30；熱門或沒有賠率 0
    static func underdogBonus(_ odds: Int?) -> Int {
        guard let o = odds, o > 0 else { return 0 }
        return min(underdogCap, Int((Double(o) / 10).rounded()))
    }

    /// 結算一場。nil = 還沒打完
    static func grade(_ p: Pick, bout b: Bout) -> Pick? {
        guard b.status == "post" else { return nil }
        var g = p
        g.gradedAt = Date()
        g.weightClass = g.weightClass ?? b.weightClass
        g.favSide = g.favSide ?? b.odds?.favoriteSide
        g.winnerSide = b.winner
        g.resultText = [b.winner.map { ($0 == "red" ? b.red.name : b.blue.name) + " 勝" }, b.result?.summary]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        guard let w = b.winner else {
            // 平手、無效比賽：不計。ESPN 剛轉 post 時可能還沒寫勝方，結果也沒寫就先等（開打 1 天後仍沒有才作廢）
            let settledDraw = ["Draw", "No Contest"].contains(b.result?.method ?? "")
            let old = (b.scheduledAt ?? p.scheduledAt).map { Date().timeIntervalSince($0) > 86400 } ?? true
            guard settledDraw || old else { return nil }
            g.outcome = .void; g.points = 0
            return g
        }
        guard w == p.side else {
            g.outcome = .lost; g.points = 0
            return g
        }
        g.outcome = .won
        var pts = winner + underdogBonus(p.odds)
        let actual: PickMethod? = {
            switch b.result?.method {
            case "KO/TKO": return .ko
            case "Submission": return .sub
            case "Decision": return .dec
            default: return nil
            }
        }()
        if let m = p.method, m == actual {
            g.methodHit = true; pts += method
            if m != .dec, let r = p.round, r == b.result?.round ?? b.round {
                g.roundHit = true; pts += round
            }
        }
        g.points = pts
        return g
    }
}

/// 某量級的命中情況
struct DivisionStat: Identifiable {
    let name: String
    var won = 0, total = 0
    var id: String { name }
    var rate: Double { total > 0 ? Double(won) / Double(total) : 0 }
}

struct PickStats {
    var divisions: [DivisionStat] = []
    /// 有賠率的已結算場次：你猜中幾場、賠率熱門（莊家）猜中幾場
    var bookSample = 0, bookHits = 0, bookYouHits = 0
    var bookRateText: String { bookSample > 0 ? "\(Int((Double(bookHits) / Double(bookSample) * 100).rounded()))%" : "—" }
    var bookYouRateText: String { bookSample > 0 ? "\(Int((Double(bookYouHits) / Double(bookSample) * 100).rounded()))%" : "—" }
    var settled = 0, won = 0, points = 0, streak = 0, bestStreak = 0, underdogWins = 0, methodHits = 0, pending = 0
    var hitRate: Double? { settled > 0 ? Double(won) / Double(settled) : nil }
    var hitRateText: String { hitRate.map { "\(Int(($0 * 100).rounded()))%" } ?? "—" }

    init(_ picks: [Pick]) {
        pending = picks.filter { $0.outcome == .pending }.count
        // 依開打時間由舊到新算連勝
        let done = picks.filter { $0.outcome == .won || $0.outcome == .lost }
            .sorted { ($0.scheduledAt ?? $0.madeAt) < ($1.scheduledAt ?? $1.madeAt) }
        var run = 0
        var divs: [String: DivisionStat] = [:]
        for p in done {
            let dn = WeightClassName.zh(p.weightClass) ?? "其他"
            var d = divs[dn] ?? DivisionStat(name: dn)
            d.total += 1
            if p.outcome == .won { d.won += 1 }
            divs[dn] = d
            if let fav = p.favSide, let w = p.winnerSide {
                bookSample += 1
                if fav == w { bookHits += 1 }
                if p.outcome == .won { bookYouHits += 1 }
            }
            settled += 1
            points += p.points
            if p.outcome == .won {
                won += 1; run += 1
                bestStreak = max(bestStreak, run)
                if p.isUnderdog { underdogWins += 1 }
                if p.methodHit { methodHits += 1 }
            } else {
                run = 0
            }
        }
        streak = run
        divisions = divs.values.sorted { $0.total != $1.total ? $0.total > $1.total : $0.name < $1.name }
    }
}

private let picksKey = "picks.v1"
private let picksRemindKey = "picks.remind"

@MainActor
final class PicksStore: ObservableObject {
    @Published private(set) var picks: [String: Pick] = [:]
    /// 最近一次結算新出爐的場數（「我的」頁顯示，看過就清掉）
    @Published var newlyGraded = 0
    @Published var remind: Bool = UserDefaults.standard.object(forKey: picksRemindKey) as? Bool ?? true {
        didSet { UserDefaults.standard.set(remind, forKey: picksRemindKey) }
    }

    init() { picks = Self.saved() }

    nonisolated static func saved() -> [String: Pick] {
        guard let d = UserDefaults.standard.data(forKey: picksKey),
              let l = try? JSONDecoder().decode([Pick].self, from: d) else { return [:] }
        return Dictionary(l.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    private func save() {
        if let d = try? JSONEncoder().encode(Array(picks.values)) { UserDefaults.standard.set(d, forKey: picksKey) }
    }

    var all: [Pick] { picks.values.sorted { ($0.scheduledAt ?? $0.madeAt) > ($1.scheduledAt ?? $1.madeAt) } }
    var stats: PickStats { PickStats(Array(picks.values)) }
    func pick(for boutId: String) -> Pick? { picks[boutId] }

    /// 開打前才能下注或改
    nonisolated static func isOpen(_ b: Bout) -> Bool {
        b.status == "pre" && (b.scheduledAt.map { $0 > Date() } ?? true)
    }

    func set(side: String, bout b: Bout, event: FightEvent?) {
        guard Self.isOpen(b) else { return }
        var p = picks[b.id] ?? Pick(id: b.id, eventId: event?.id ?? "", eventTitle: event?.title ?? "",
                                    scheduledAt: b.scheduledAt ?? event?.startAt, redName: b.red.name, blueName: b.blue.name,
                                    side: side, method: nil, round: nil, odds: nil, madeAt: Date())
        if p.side != side { p.side = side }
        p.odds = b.odds.map { side == "red" ? $0.red : $0.blue }
        p.weightClass = b.weightClass ?? p.weightClass
        p.favSide = b.odds?.favoriteSide ?? p.favSide
        p.scheduledAt = b.scheduledAt ?? p.scheduledAt
        if let event { p.eventId = event.id; p.eventTitle = event.title }
        p.madeAt = Date()
        picks[b.id] = p
        save()
    }

    func set(method: PickMethod?, round: Int?, bout b: Bout) {
        guard Self.isOpen(b), var p = picks[b.id] else { return }
        p.method = method
        p.round = method == .dec ? nil : round
        picks[b.id] = p
        save()
    }

    /// 匯入備份用：整批換掉並存檔
    func replaceAll(_ next: [String: Pick]) {
        picks = next
        save()
    }

    func remove(_ boutId: String) {
        guard let p = picks[boutId], p.outcome == .pending else { return }
        picks[boutId] = nil
        save()
    }

    /// 用手上所有戰卡結算還沒結算的預測。賽事已過 3 天仍找不到該場（取消或換對手）→ 作廢。
    func grade(events: [FightEvent]) {
        var byId: [String: Bout] = [:]
        for ev in events { for b in ev.bouts { byId[b.id] = b } }
        var changed = 0, dirty = false
        for (id, p) in picks where p.outcome == .pending {
            if let b = byId[id] {
                if p.weightClass == nil, let w = b.weightClass { picks[id]?.weightClass = w; dirty = true }
                if p.favSide == nil, let f = b.odds?.favoriteSide { picks[id]?.favSide = f; dirty = true }
                if let g = PickScoring.grade(p, bout: b) { picks[id] = g; changed += 1 }
                else if b.scheduledAt != nil, b.scheduledAt != p.scheduledAt {
                    picks[id]?.scheduledAt = b.scheduledAt   // 改期
                    dirty = true
                }
            } else if let t = p.scheduledAt, Date().timeIntervalSince(t) > 3 * 86400,
                      events.contains(where: { $0.id == p.eventId }) {
                var v = p
                v.outcome = .void; v.resultText = "這場取消或換人，不計分"; v.gradedAt = Date()
                picks[id] = v; changed += 1
            }
        }
        if changed > 0 { newlyGraded += changed }
        if changed > 0 || dirty { save() }
    }

    /// 還沒結算的預測分布在哪幾年（跨年要載入去年的年份檔才結算得到）
    var pendingYears: Set<Int> {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TW.zone
        return Set(picks.values.filter { $0.outcome == .pending }.compactMap { $0.scheduledAt.map { cal.component(.year, from: $0) } })
    }
}

// MARK: - 對戰詳情的下注卡

/// 對戰詳情的預言卡：紅藍角卡面押勝方 → 勝法磚 → 八角回合 → 積分階梯；開打後變成預言票根與結果印章
struct PredictCard: View {
    let bout: Bout
    var event: FightEvent?
    @EnvironmentObject var picks: PicksStore
    @EnvironmentObject var spoiler: SpoilerStore

    var body: some View {
        let p = picks.pick(for: bout.id)
        let open = PicksStore.isOpen(bout)
        VStack(alignment: .leading, spacing: 14) {
            header(p, open)
            if open {
                openBody(p)
            } else if let p {
                ticket(p)
            } else {
                Text("這場已開打，沒有預測。").font(.subheadline).foregroundStyle(Color.ink3)
            }
        }
        .padding(Space.cardPad)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
        .sensoryFeedback(.impact(weight: .medium), trigger: p?.side)
        .sensoryFeedback(.selection, trigger: p?.method)
        .sensoryFeedback(.selection, trigger: p?.round)
    }

    private var cardBackground: some View {
        let shape = RoundedRectangle(cornerRadius: Space.bigRadius, style: .continuous)
        return shape.fill(Color.octCard)
            .overlay(shape.fill(LinearGradient(colors: [Color.octGold.opacity(0.12), .clear], startPoint: .top, endPoint: .center)))
            .overlay(shape.strokeBorder(Color.octGold.opacity(0.25), lineWidth: 1))
    }

    private func header(_ p: Pick?, _ open: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "wand.and.stars").font(.headline).foregroundStyle(Color.octGold)
                .symbolEffect(.pulse, options: .repeating, isActive: open && p == nil)
            VStack(alignment: .leading, spacing: 0) {
                Text("預言家").font(.headline).foregroundStyle(Color.octGold)
                Text(open ? (p == nil ? "點選手押勝方" : "開打前都能改") : "已鎖定")
                    .font(.caption).foregroundStyle(Color.ink3)
            }
            Spacer()
            if !open, let p, !spoiler.hidesPick(p) { ResultStamp(outcome: p.outcome, points: p.points) }
            else if open, p == nil, let o = bout.odds {
                let best = max(PickScoring.underdogBonus(o.red), PickScoring.underdogBonus(o.blue))
                Text("最高 \(PickScoring.winner + best + PickScoring.method + PickScoring.round) 分")
                    .font(.caption.bold().monospacedDigit()).foregroundStyle(Color.octGold)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color.octGold.opacity(0.15), in: Capsule())
            }
        }
    }

    // 開打前：選勝方、勝法、回合
    @ViewBuilder private func openBody(_ p: Pick?) -> some View {
        faceOff(p)
        if let p {
            VStack(alignment: .leading, spacing: 8) {
                label("怎麼贏？", "+\(PickScoring.method)")
                MethodTiles(selected: p.method) { m in
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                        picks.set(method: m, round: m == .dec ? nil : p.round, bout: bout)
                    }
                }
            }
            .transition(.move(edge: .top).combined(with: .opacity))
            if let m = p.method, m != .dec {
                VStack(alignment: .leading, spacing: 8) {
                    label("第幾回合結束？", "+\(PickScoring.round)")
                    RoundPips(rounds: bout.rounds ?? 3, selected: p.round) { r in
                        picks.set(method: m, round: r, bout: bout)
                    }
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            PointsLadder(steps: steps(p, graded: false), total: p.maxPoints)
            HStack {
                Text("勝法、回合可不選").font(.caption).foregroundStyle(Color.ink3)
                Spacer()
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { picks.remove(bout.id) }
                } label: {
                    Label("取消預測", systemImage: "arrow.uturn.backward").font(.caption)
                }
                .foregroundStyle(Color.ink3)
            }
        } else {
            Text("猜中勝方 +\(PickScoring.winner)，押冷門依賠率再加分（最多 +\(PickScoring.underdogCap)）；押完還能加碼勝法與回合。")
                .font(.caption).foregroundStyle(Color.ink3)
        }
    }

    private func label(_ title: String, _ pts: String) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold))
            Text(pts).font(.caption.bold().monospacedDigit()).foregroundStyle(Color.octGold)
        }
    }

    private func faceOff(_ p: Pick?) -> some View {
        let probRed = bout.odds?.redProbability
        return HStack(alignment: .center, spacing: -6) {
            panel("red", p, probRed)
            VSBadge(size: 38).zIndex(1)
            panel("blue", p, probRed.map { 1 - $0 })
        }
        .padding(.top, p == nil ? 0 : 8)
    }

    private func panel(_ side: String, _ p: Pick?, _ prob: Double?) -> some View {
        let f = side == "red" ? bout.red : bout.blue
        let odds = bout.odds.map { side == "red" ? $0.red : $0.blue }
        let state: CornerState = p == nil ? .idle : (p?.side == side ? .picked : .faded)
        return CornerPickPanel(fighter: f, side: side, probability: prob, bonus: PickScoring.underdogBonus(odds), state: state) {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                picks.set(side: side, bout: bout, event: event)
            }
        }
    }

    /// 積分階梯的四格。graded = 開打後看命中
    private func steps(_ p: Pick, graded: Bool) -> [PointsLadder.Step] {
        let won = p.outcome == .won
        let settled = p.outcome == .won || p.outcome == .lost
        func mark(_ chosen: Bool, _ hit: Bool) -> PointsLadder.Mark {
            guard chosen else { return .available }
            guard graded, settled else { return .chosen }
            return hit ? .hit : .miss
        }
        var s = [PointsLadder.Step(label: "勝方", points: PickScoring.winner, state: mark(true, won))]
        let u = PickScoring.underdogBonus(p.odds)
        if u > 0 { s.append(.init(label: "冷門", points: u, state: mark(true, won))) }
        s.append(.init(label: "勝法", points: PickScoring.method, state: mark(p.method != nil, p.methodHit)))
        if p.method != .dec {
            s.append(.init(label: "回合", points: PickScoring.round, state: mark(p.round != nil, p.roundHit)))
        }
        return s
    }

    // 開打後：預言票根
    private func ticket(_ p: Pick) -> some View {
        let f = p.side == "red" ? bout.red : bout.blue
        let color: Color = p.side == "red" ? .cornerRed : .cornerBlue
        let hide = spoiler.hidesPick(p)   // 防暴雷：結算結果先藏起來
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Headshot(fighter: f, color: p.outcome == .won && !hide ? .octGold : color, size: 56, showFlag: true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("你押").font(.caption).foregroundStyle(Color.ink3)
                    Text(p.pickedName).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                    HStack(spacing: 6) {
                        if let m = p.method { tag(m.text, icon: m.icon) }
                        if let r = p.round { tag("R\(r)", icon: "octagon") }
                        if p.isUnderdog { tag("冷門", icon: "flame.fill") }
                    }
                }
                Spacer(minLength: 0)
            }
            if hide {
                Text("結果已隱藏（防暴雷）。到下方「揭曉這場結果」後會顯示命中與得分。").font(.footnote).foregroundStyle(Color.ink3)
            } else if let r = p.resultText, !r.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "flag.checkered").foregroundStyle(Color.ink3)
                    Text(r).font(.footnote).foregroundStyle(Color.ink2)
                }
            }
            if hide {
                PointsLadder(steps: steps(p, graded: false), total: p.maxPoints, totalLabel: "最高可得")
            } else if p.outcome == .void {
                Text("平手、無效比賽或取消，這場不計分。").font(.footnote).foregroundStyle(Color.ink3)
            } else {
                PointsLadder(steps: steps(p, graded: true),
                             total: p.outcome == .pending ? p.maxPoints : p.points,
                             totalLabel: p.outcome == .pending ? "比賽結束、資料更新後自動結算 · 最高" : "這場得分")
            }
        }
    }

    private func tag(_ text: String, icon: String) -> some View {
        Label(text, systemImage: icon).labelStyle(.titleAndIcon)
            .font(.caption2.bold()).foregroundStyle(Color.ink2)
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(Color.octCard2, in: Capsule())
    }
}

func scoreBreakdown(_ p: Pick) -> String {
    var s = ["勝方 +\(PickScoring.winner)"]
    let u = PickScoring.underdogBonus(p.odds)
    if u > 0 { s.append("冷門 +\(u)") }
    if p.methodHit { s.append("勝法 +\(PickScoring.method)") }
    if p.roundHit { s.append("回合 +\(PickScoring.round)") }
    return s.joined(separator: "、") + " = \(p.points) 分"
}

// MARK: - 戰卡列的小標記

/// 戰卡列右上：已預測顯示魔杖（金），結算後顯示 +分 / ✗
struct PickBadge: View {
    let bout: Bout
    @EnvironmentObject var picks: PicksStore
    @EnvironmentObject var spoiler: SpoilerStore

    var body: some View {
        if let p = picks.pick(for: bout.id) {
            switch spoiler.hidesPick(p) ? Pick.Outcome.pending : p.outcome {
            case .won:
                Text("+\(p.points)").font(.caption.bold().monospacedDigit()).foregroundStyle(Color.octGold)
            case .lost:
                Image(systemName: "xmark").font(.caption2.bold()).foregroundStyle(Color.ink3)
            case .void:
                EmptyView()
            case .pending:
                HStack(spacing: 2) {
                    Image(systemName: "wand.and.stars")
                    Text(p.side == "red" ? "紅" : "藍")
                }
                .font(.caption2.bold())
                .foregroundStyle(p.side == "red" ? Color.cornerRed : Color.cornerBlue)
                .accessibilityLabel("已預測 \(p.pickedName)")
            }
        }
    }
}

// MARK: - 整張戰卡快速預測

struct PredictCardRoute: Hashable { let event: FightEvent }

/// 戰卡上方「預言家」入口：進度圓環、每場一格的預測進度、最高可得分數
struct PredictEntry: View {
    let event: FightEvent
    @EnvironmentObject var picks: PicksStore
    @EnvironmentObject var spoiler: SpoilerStore

    var body: some View {
        let open = event.bouts.filter(PicksStore.isOpen)
        let mine = event.bouts.compactMap { picks.pick(for: $0.id) }
        let made = mine.count
        let total = max(1, event.bouts.count)
        if !open.isEmpty || made > 0 {
            NavigationLink(value: PredictCardRoute(event: event)) {
                HStack(spacing: 12) {
                    ProgressRing(value: Double(made) / Double(total), size: 52, line: 5) {
                        VStack(spacing: -2) {
                            Text("\(made)").font(.octHeavy(18).monospacedDigit())
                            Text("/\(event.bouts.count)").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.ink3)
                        }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text("預言家").font(.subheadline.weight(.bold)).foregroundStyle(.white)
                            Text(open.isEmpty ? "已截止" : "開放中")
                                .font(.system(size: 10, weight: .heavy))
                                .foregroundStyle(open.isEmpty ? Color.ink2 : .black)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(open.isEmpty ? Color.octCard2 : Color.octGold, in: Capsule())
                        }
                        CardProgressStrip(bouts: event.bouts)
                        Text(subtitle(open: !open.isEmpty, mine: mine))
                            .font(.caption.monospacedDigit()).foregroundStyle(Color.ink2).lineLimit(1)
                    }
                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Color.octGold)
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: Space.rowRadius, style: .continuous)
                        .fill(LinearGradient(colors: [Color.octGold.opacity(0.16), Color.octCard], startPoint: .leading, endPoint: .trailing))
                )
                .overlay(RoundedRectangle(cornerRadius: Space.rowRadius, style: .continuous).strokeBorder(Color.octGold.opacity(0.35), lineWidth: 1))
            }
            .buttonStyle(PressScaleStyle())
        }
    }

    private func subtitle(open: Bool, mine: [Pick]) -> String {
        let pending = mine.filter { $0.outcome == .pending }
        if open {
            let maxPts = pending.reduce(0) { $0 + $1.maxPoints }
            return mine.isEmpty ? "點進來一次押完整張戰卡" : "最高可得 \(maxPts) 分 · 開打前都能改"
        }
        if mine.contains(where: spoiler.hidesPick) { return "結果已隱藏（防暴雷）" }
        let pts = mine.reduce(0) { $0 + $1.points }
        let won = mine.filter { $0.outcome == .won }.count
        let done = mine.filter { $0.outcome == .won || $0.outcome == .lost }.count
        return done > 0 ? "命中 \(won)/\(done) · 得 \(pts) 分" : "等待結算"
    }
}

/// 整張戰卡一頁押完：每場一張紅藍對戰卡面，點哪邊押哪邊；勝法回合到對戰詳情加碼
struct PredictCardView: View {
    let event: FightEvent
    @EnvironmentObject var picks: PicksStore
    @EnvironmentObject var spoiler: SpoilerStore
    @EnvironmentObject var store: EventStore

    /// 下一場用 events.json 的版本（賠率、狀態較新）
    private var shown: FightEvent { store.file?.events.first { $0.id == event.id } ?? event }

    var body: some View {
        let ev = shown
        let mine = ev.bouts.compactMap { picks.pick(for: $0.id) }
        ScrollView {
            VStack(alignment: .leading, spacing: Space.gap) {
                hero(ev, mine)
                ForEach(ev.segments, id: \.key) { seg in
                    HStack(spacing: 6) {
                        Rectangle().fill(Color.octGold).frame(width: 3, height: 14)
                        Text(SegmentName.text(seg.key)).font(.footnote.weight(.heavy))
                        if let t = seg.bouts.compactMap(\.scheduledAt).min() {
                            Text(TW.time(t)).font(.footnote.monospacedDigit()).foregroundStyle(Color.ink3)
                        }
                    }
                    .padding(.top, 8)
                    ForEach(seg.bouts) { b in quickRow(b, ev) }
                }
            }
            .padding(.horizontal, Space.screen)
            .padding(.bottom, 80)
        }
        .background(Color.octBG.ignoresSafeArea())
        .navigationTitle("預言家")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.impact(weight: .medium), trigger: mine.map(\.side))
        .safeAreaInset(edge: .bottom) { bottomBar(ev, mine) }
    }

    private func hero(_ ev: FightEvent, _ mine: [Pick]) -> some View {
        HStack(spacing: 14) {
            ProgressRing(value: Double(mine.count) / Double(max(1, ev.bouts.count)), size: 64, line: 6) {
                Image(systemName: "wand.and.stars").font(.title3).foregroundStyle(Color.octGold)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(ev.title).font(.octHeavy(24)).lineLimit(2).minimumScaleFactor(0.7)
                CardProgressStrip(bouts: ev.bouts)
                Text("點選手押勝方，押冷門依賠率加分；「加碼」猜勝法與回合。")
                    .font(.caption).foregroundStyle(Color.ink2)
            }
        }
        .padding(Space.cardPad)
        .background(
            RoundedRectangle(cornerRadius: Space.bigRadius, style: .continuous)
                .fill(LinearGradient(colors: [Color.cornerRed.opacity(0.18), Color.octCard, Color.cornerBlue.opacity(0.18)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
    }

    private func bottomBar(_ ev: FightEvent, _ mine: [Pick]) -> some View {
        let pending = mine.filter { $0.outcome == .pending }
        let maxPts = pending.reduce(0) { $0 + $1.maxPoints }
        let earned = mine.reduce(0) { $0 + $1.points }
        return HStack(spacing: 10) {
            Image(systemName: "wand.and.stars").foregroundStyle(Color.octGold)
            Text("已預測 \(mine.count)/\(ev.bouts.count)").font(.footnote.weight(.semibold).monospacedDigit())
            Spacer()
            if !pending.isEmpty {
                Text("最高 \(maxPts) 分").font(.footnote.bold().monospacedDigit()).foregroundStyle(Color.octGold)
                    .contentTransition(.numericText(value: Double(maxPts)))
            } else if earned > 0 {
                Text("得 \(earned) 分").font(.footnote.bold().monospacedDigit()).foregroundStyle(Color.octGold)
            }
        }
        .padding(.horizontal, 16).frame(height: 48)
        .glassEffect(.regular, in: Capsule())
        .padding(.horizontal, Space.screen).padding(.bottom, 6)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: maxPts)
    }

    private func quickRow(_ b: Bout, _ ev: FightEvent) -> some View {
        let p = picks.pick(for: b.id)
        let open = PicksStore.isOpen(b)
        let probRed = b.odds?.redProbability
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if b.order == 1 { StatusPill(text: "主賽") }
                if b.titleFight == true { StatusPill(text: "冠軍戰", kind: .title) }
                Text(b.metaText).font(.caption).foregroundStyle(Color.ink3).lineLimit(1)
                Spacer()
                NavigationLink(value: b) {
                    Text(p != nil && open ? "加碼 ›" : "詳情 ›").font(.caption.weight(.bold))
                        .foregroundStyle(p != nil && open ? Color.octGold : Color.ink2)
                }
            }
            HStack(spacing: -4) {
                chip("red", b, ev, p, open, probRed)
                VSBadge(size: 28).zIndex(1)
                chip("blue", b, ev, p, open, probRed.map { 1 - $0 })
            }
            footer(b, p, open)
        }
        .padding(12)
        .background(Color.octCard, in: RoundedRectangle(cornerRadius: Space.rowRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Space.rowRadius, style: .continuous)
            .strokeBorder(p?.outcome == .won && !(p.map(spoiler.hidesPick) ?? false) ? Color.octGold.opacity(0.6) : Color.clear, lineWidth: 1))
    }

    @ViewBuilder private func footer(_ b: Bout, _ p: Pick?, _ open: Bool) -> some View {
        if let p, p.outcome != .pending, !spoiler.hidesPick(p) {
            HStack(spacing: 6) {
                Text(b.status == "post" ? b.resultShort : "").font(.caption).foregroundStyle(Color.ink3)
                Spacer()
                Text(p.outcome == .won ? "命中 +\(p.points)" : p.outcome == .lost ? "沒中" : "不計分")
                    .font(.caption.bold().monospacedDigit())
                    .foregroundStyle(p.outcome == .won ? Color.octGold : Color.ink3)
            }
        } else if let p, p.method != nil || p.round != nil {
            HStack(spacing: 6) {
                if let m = p.method { Label(m.text, systemImage: m.icon) }
                if let r = p.round { Text("R\(r)") }
                Spacer()
                Text("最高 \(p.maxPoints) 分").monospacedDigit()
            }
            .font(.caption.bold()).foregroundStyle(Color.octGold)
        } else if !open {
            Text(b.status == "post" ? spoiler.masked(b).resultShort : "已鎖定").font(.caption).foregroundStyle(Color.ink3)
        }
    }

    private func chip(_ side: String, _ b: Bout, _ ev: FightEvent, _ p: Pick?, _ open: Bool, _ prob: Double?) -> some View {
        let f = side == "red" ? b.red : b.blue
        let bonus = PickScoring.underdogBonus(b.odds.map { side == "red" ? $0.red : $0.blue })
        let state: CornerState = {
            if let w = spoiler.masked(b).winner { return w == side ? (p?.side == side ? .picked : .winner) : .loser }
            if let p { return p.side == side ? .picked : .faded }
            return .idle
        }()
        return CornerPickPanel(fighter: f, side: side, probability: prob, bonus: bonus, state: state, compact: true, enabled: open) {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                picks.set(side: side, bout: b, event: ev)
            }
        }
    }
}

// MARK: - 戰績頁

struct PicksRoute: Hashable {}

/// 「我的」頁與戰績頁的生涯摘要：命中率圓環、積分大字、連勝火焰
struct PickStatsGrid: View {
    let stats: PickStats

    var body: some View {
        HStack(spacing: 16) {
            ProgressRing(value: stats.hitRate ?? 0, size: 72, line: 7) {
                VStack(spacing: -1) {
                    Text(stats.hitRateText).font(.octHeavy(20).monospacedDigit())
                    Text("命中率").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.ink3)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(stats.points)").font(.octHeavy(38).monospacedDigit()).foregroundStyle(Color.octGold)
                    Text("積分").font(.caption.bold()).foregroundStyle(Color.ink2)
                }
                HStack(spacing: 10) {
                    Label("\(stats.streak) 連勝", systemImage: "flame.fill")
                        .foregroundStyle(stats.streak >= 3 ? Color.octRed : Color.ink2)
                    Text("最佳 \(stats.bestStreak)").foregroundStyle(Color.ink3)
                    Text("\(stats.won)/\(stats.settled) 中").foregroundStyle(Color.ink3)
                }
                .font(.caption.weight(.semibold).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
    }
}

struct PicksHistoryView: View {
    @EnvironmentObject var picks: PicksStore
    @EnvironmentObject var badges: BadgeStore
    @EnvironmentObject var spoiler: SpoilerStore
    @State private var shareImage: UIImage?

    var body: some View {
        let s = picks.stats
        let all = picks.all
        List {
            Section {
                PickStatsGrid(stats: s).padding(.vertical, 6)
                HStack {
                    Text("押中冷門 \(s.underdogWins) 場 · 勝法命中 \(s.methodHits) 場")
                    Spacer()
                    if s.pending > 0 { Text("待結算 \(s.pending)") }
                }
                .font(.footnote).foregroundStyle(Color.ink2)
            }
            .listRowBackground(Color.octCard)

            Section {
                NavigationLink { PicksRecapView() } label: {
                    Label("每週與年度回顧", systemImage: "chart.bar.doc.horizontal").foregroundStyle(Color.octGold)
                }
            } footer: { Text("命中率、最佳一週、冷門神預測，可以分享。") }
            .listRowBackground(Color.octCard)

            BadgeWallSection()

            if !s.divisions.isEmpty {
                Section {
                    ForEach(s.divisions) { d in
                        HStack {
                            Text(d.name).font(.subheadline)
                            Spacer()
                            Text("\(d.won)/\(d.total)").font(.footnote.monospacedDigit()).foregroundStyle(Color.ink3)
                            Text("\(Int((d.rate * 100).rounded()))%")
                                .font(.subheadline.bold().monospacedDigit())
                                .foregroundStyle(d.rate >= 0.5 ? Color.octGold : Color.ink2)
                                .frame(width: 48, alignment: .trailing)
                        }
                    }
                } header: { Text("各量級命中率") }
                .listRowBackground(Color.octCard)
            }

            if s.bookSample > 0 {
                Section {
                    HStack {
                        bookCell("你", s.bookYouRateText, "\(s.bookYouHits)/\(s.bookSample)", you: true)
                        bookCell("莊家（賠率熱門）", s.bookRateText, "\(s.bookHits)/\(s.bookSample)", you: false)
                    }
                    .padding(.vertical, 4)
                } header: { Text("你 vs 莊家") } footer: {
                    Text("只算有賠率的已結算場次：賠率數字較小的一方當作莊家的預測。\(s.bookYouHits > s.bookHits ? "你比莊家準 🎯" : s.bookYouHits == s.bookHits ? "跟莊家打平" : "莊家目前領先")")
                }
                .listRowBackground(Color.octCard)
            }

            let groups = Dictionary(grouping: all, by: \.eventId)
            let order = all.map(\.eventId).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            ForEach(order, id: \.self) { eid in
                let list = groups[eid] ?? []
                Section {
                    ForEach(list) { p in row(p).listRowBackground(Color.octCard) }
                        .onDelete { idx in idx.map { list[$0] }.forEach { picks.remove($0.id) } }
                } header: {
                    HStack {
                        Text(list.first?.eventTitle ?? "賽事")
                        Spacer()
                        let pts = list.reduce(0) { $0 + $1.points }
                        let won = list.filter { $0.outcome == .won }.count
                        let done = list.filter { $0.outcome == .won || $0.outcome == .lost }.count
                        if done > 0 { Text("\(won)/\(done) · \(pts) 分") }
                    }
                }
            }

            PicksBackupSection()

            Section {
                rule("猜中勝方", "+\(PickScoring.winner)")
                rule("押冷門（賠率 +250 → +25）", "最多 +\(PickScoring.underdogCap)")
                rule("勝法也猜中", "+\(PickScoring.method)")
                rule("KO／降服回合也猜中", "+\(PickScoring.round)")
                rule("平手、無效比賽、取消", "不計")
            } header: {
                Text("計分方式")
            } footer: {
                Text("開打前都能改，開打後鎖定。賠率以你最後一次選擇時的為準。比賽結束、App 讀到結果後自動結算；全部存在這支手機。待結算的預測可左滑刪除。")
            }
            .listRowBackground(Color.octCard)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.octBG.ignoresSafeArea())
        .navigationTitle("我的預言戰績")
        .onAppear { picks.newlyGraded = 0; renderShare() }
        .onChange(of: s.points) { _, _ in renderShare() }
        .onChange(of: s.settled) { _, _ in renderShare() }
        .onChange(of: badges.unlocked.count) { _, _ in renderShare() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let img = shareImage, s.settled > 0 {
                    ShareLink(item: Image(uiImage: img),
                              preview: SharePreview("預言家戰績", image: Image(uiImage: img))) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
        }
        .overlay {
            if all.isEmpty {
                ContentUnavailableView("還沒有預測", systemImage: "wand.and.stars",
                                       description: Text("到焦點或賽程打開戰卡，點「預言家」開始預測。"))
            }
        }
    }

    private func bookCell(_ title: String, _ rate: String, _ frac: String, you: Bool) -> some View {
        VStack(spacing: 2) {
            Text(rate).font(.octHeavy(28).monospacedDigit()).foregroundStyle(you ? Color.octGold : .white)
            Text(title).font(.caption).foregroundStyle(Color.ink2).lineLimit(1).minimumScaleFactor(0.7)
            Text(frac).font(.caption2.monospacedDigit()).foregroundStyle(Color.ink3)
        }
        .frame(maxWidth: .infinity)
    }

    @MainActor private func renderShare() {
        let r = ImageRenderer(content: PicksShareCard(stats: picks.stats, badges: badges.unlockedBadges).environment(\.colorScheme, .dark))
        r.scale = 3
        shareImage = r.uiImage
    }

    private func row(_ p: Pick) -> some View {
        let hide = spoiler.hidesPick(p)
        return HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(p.side == "red" ? Color.cornerRed : Color.cornerBlue)
                .frame(width: 4, height: 34)
            Image(systemName: hide ? "eye.slash" : icon(p)).foregroundStyle(p.outcome == .won && !hide ? Color.octGold : Color.ink3).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(p.redName) vs \(p.blueName)").font(.subheadline).foregroundStyle(.white).lineLimit(1)
                Text("押 \(p.pickedName)" + [p.method?.text, p.round.map { "R\($0)" }].compactMap { $0 }.map { " · \($0)" }.joined()
                     + (p.isUnderdog ? "（冷門）" : ""))
                    .font(.caption).foregroundStyle(Color.ink2).lineLimit(1)
                if hide {
                    Text("結果已隱藏").font(.caption).foregroundStyle(Color.ink3)
                } else if let r = p.resultText, !r.isEmpty, p.outcome != .pending {
                    Text(r).font(.caption).foregroundStyle(Color.ink3).lineLimit(1)
                } else if p.outcome == .pending, let t = p.scheduledAt {
                    Text("\(TW.time(t)) 開打").font(.caption).foregroundStyle(Color.ink3)
                }
            }
            Spacer(minLength: 4)
            Text(hide ? "" : p.outcome == .won ? "+\(p.points)" : p.outcome == .lost ? "0" : p.outcome == .void ? "—" : "")
                .font(.subheadline.bold().monospacedDigit())
                .foregroundStyle(p.outcome == .won ? Color.octGold : Color.ink3)
        }
        .padding(.vertical, 2)
    }

    private func icon(_ p: Pick) -> String {
        switch p.outcome {
        case .won: return "checkmark.circle.fill"
        case .lost: return "xmark.circle"
        case .void: return "minus.circle"
        case .pending: return "hourglass"
        }
    }

    private func rule(_ a: String, _ b: String) -> some View {
        HStack { Text(a); Spacer(); Text(b).foregroundStyle(Color.octGold) }.font(.subheadline)
    }
}

// MARK: - 自動結算與提醒（掛在 App 根畫面）

/// 預言家：戰卡或即時戰況有變就結算；預測有變就重排提醒
struct PicksGrading: ViewModifier {
    @EnvironmentObject var store: EventStore
    @EnvironmentObject var history: HistoryStore
    @EnvironmentObject var picks: PicksStore
    @EnvironmentObject var badges: BadgeStore

    func body(content: Content) -> some View {
        content
            .overlay { BadgeUnlockOverlay() }
            .onChange(of: store.file?.generatedAt) { _, _ in grade() }
            .onChange(of: store.liveUpdatedAt) { _, _ in grade() }
            .onChange(of: yearSignature) { _, _ in grade() }
            .onChange(of: picks.picks.count) { _, _ in grade() }   // 匯入備份後也要結算（grade 會順便重排提醒）
            .onChange(of: picks.remind) { _, _ in reschedule() }
            .task {
                // 跨年的預測要載入那一年的年份檔才結算得到
                for y in picks.pendingYears where history.events[y] == nil { await history.load(y) }
                grade()
            }
    }

    private var yearSignature: [Int: Int] { history.events.mapValues { $0.count } }

    private func grade() {
        let fromYears: [FightEvent] = history.events.values.flatMap { $0 }
        let events: [FightEvent] = fromYears + (store.file?.events ?? [])
        picks.grade(events: events)
        badges.evaluate(picks: Array(picks.picks.values), events: events)
        reschedule()
    }

    private func reschedule() {
        let events = history.upcomingMerged(with: store.file)
        let list = Array(picks.picks.values)
        let on = picks.remind
        Task { await NotificationScheduler.shared.schedulePickAlerts(events: events, picks: list, enabled: on) }
    }
}


// MARK: - 分享戰績圖卡

/// 戰績圖卡（用 ImageRenderer 轉成圖片分享）：360×480 pt，渲染 3 倍
struct PicksShareCard: View {
    let stats: PickStats
    var badges: [Badge] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "wand.and.stars").foregroundStyle(Color.octGold)
                Text("預言家").font(.octHeavy(22)).foregroundStyle(.white)
                Spacer()
                Text("UFC FightCard").font(.caption.bold()).foregroundStyle(Color.ink3)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(stats.points)").font(.octHeavy(64).monospacedDigit()).foregroundStyle(Color.octGold)
                Text("分").font(.title3.bold()).foregroundStyle(Color.ink2)
            }
            HStack(spacing: 0) {
                cell(stats.hitRateText, "命中率 \(stats.won)/\(stats.settled)")
                cell("\(stats.streak)", "目前連勝")
                cell("\(stats.bestStreak)", "最佳連勝")
            }
            Divider().overlay(Color.hairline)
            if stats.bookSample > 0 {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("你 vs 莊家").font(.caption).foregroundStyle(Color.ink3)
                        Text("\(stats.bookYouRateText) vs \(stats.bookRateText)")
                            .font(.octHeavy(24).monospacedDigit()).foregroundStyle(.white)
                    }
                    Spacer()
                    Text(stats.bookYouHits > stats.bookHits ? "贏過賠率 🎯" : stats.bookYouHits == stats.bookHits ? "跟賠率打平" : "還在追")
                        .font(.footnote.bold()).foregroundStyle(stats.bookYouHits > stats.bookHits ? Color.octGold : Color.ink2)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(stats.divisions.prefix(badges.isEmpty ? 4 : 3)) { d in
                    HStack {
                        Text(d.name).font(.footnote).foregroundStyle(.white)
                        Spacer()
                        Text("\(d.won)/\(d.total)").font(.caption.monospacedDigit()).foregroundStyle(Color.ink3)
                        Text("\(Int((d.rate * 100).rounded()))%").font(.footnote.bold().monospacedDigit())
                            .foregroundStyle(d.rate >= 0.5 ? Color.octGold : Color.ink2).frame(width: 44, alignment: .trailing)
                    }
                }
            }
            Spacer(minLength: 0)
            if !badges.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("成就徽章 \(badges.count)/\(BadgeCatalog.all.count)").font(.caption).foregroundStyle(Color.ink3)
                    HStack(spacing: 6) {
                        ForEach(badges.prefix(7)) { BadgeMedal(badge: $0, size: 36) }
                        if badges.count > 7 { Text("+\(badges.count - 7)").font(.caption.bold()).foregroundStyle(Color.ink2) }
                    }
                }
            }
            Text("押冷門命中 \(stats.underdogWins) 場 · 勝法命中 \(stats.methodHits) 場")
                .font(.caption).foregroundStyle(Color.ink3)
        }
        .padding(20)
        .frame(width: 360, height: 480)
        .background(LinearGradient(colors: [Color(red: 0.16, green: 0.13, blue: 0.05), Color.octBG], startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    private func cell(_ v: String, _ l: String) -> some View {
        VStack(spacing: 2) {
            Text(v).font(.octHeavy(28).monospacedDigit()).foregroundStyle(.white)
            Text(l).font(.caption2).foregroundStyle(Color.ink3).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}
