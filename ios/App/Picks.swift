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

struct PredictCard: View {
    let bout: Bout
    var event: FightEvent?
    @EnvironmentObject var picks: PicksStore

    var body: some View {
        let p = picks.pick(for: bout.id)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("預言家", systemImage: "wand.and.stars").font(.headline).foregroundStyle(Color.octGold)
                Spacer()
                if let p, p.outcome != .pending { outcomePill(p) }
                else if !PicksStore.isOpen(bout) && p != nil { StatusPill(text: "已鎖定") }
            }
            if PicksStore.isOpen(bout) {
                open(p)
            } else if let p {
                summary(p)
            } else {
                Text("這場已開打，沒有預測。").font(.subheadline).foregroundStyle(Color.ink3)
            }
        }
        .octCard()
    }

    // 開打前：選勝方、勝法、回合
    @ViewBuilder private func open(_ p: Pick?) -> some View {
        HStack(spacing: 10) {
            sideButton("red", bout.red, .cornerRed, p)
            sideButton("blue", bout.blue, .cornerBlue, p)
        }
        if let p {
            VStack(alignment: .leading, spacing: 8) {
                Text("加碼：勝法 +\(PickScoring.method)、回合 +\(PickScoring.round)（可不選）")
                    .font(.caption).foregroundStyle(Color.ink3)
                Picker("勝法", selection: Binding(get: { p.method }, set: { picks.set(method: $0, round: p.round, bout: bout) })) {
                    Text("不猜").tag(PickMethod?.none)
                    ForEach(PickMethod.allCases) { Text($0.text).tag(PickMethod?.some($0)) }
                }
                .pickerStyle(.segmented)
                if let m = p.method, m != .dec {
                    Picker("回合", selection: Binding(get: { p.round }, set: { picks.set(method: m, round: $0, bout: bout) })) {
                        Text("不猜").tag(Int?.none)
                        ForEach(1...max(1, bout.rounds ?? 3), id: \.self) { Text("R\($0)").tag(Int?.some($0)) }
                    }
                    .pickerStyle(.segmented)
                }
            }
            HStack {
                Text("最高可得 \(maxPoints(p)) 分 · 開打前都能改").font(.caption).foregroundStyle(Color.ink2)
                Spacer()
                Button("取消預測") { picks.remove(bout.id) }.font(.caption).foregroundStyle(Color.ink3)
            }
        } else {
            Text("猜中勝方 +\(PickScoring.winner)，押冷門依賠率再加分（最多 +\(PickScoring.underdogCap)）。")
                .font(.caption).foregroundStyle(Color.ink3)
        }
    }

    private func sideButton(_ side: String, _ f: Fighter, _ color: Color, _ p: Pick?) -> some View {
        let on = p?.side == side
        let odds = bout.odds.map { side == "red" ? $0.red : $0.blue }
        let bonus = PickScoring.underdogBonus(odds)
        return Button {
            picks.set(side: side, bout: bout, event: event)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } label: {
            VStack(spacing: 4) {
                Text(f.name).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                Text(bonus > 0 ? "冷門 +\(bonus)" : (odds != nil ? "熱門" : "勝"))
                    .font(.caption.monospacedDigit()).foregroundStyle(on ? Color.black.opacity(0.7) : (bonus > 0 ? Color.octGold : Color.ink3))
            }
            .foregroundStyle(on ? Color.black : .white)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(on ? Color.octGold : Color.octCard2, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(on ? Color.clear : color.opacity(0.6), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("預測 \(f.name) 勝" + (on ? "，已選" : ""))
    }

    private func maxPoints(_ p: Pick) -> Int {
        PickScoring.winner + PickScoring.underdogBonus(p.odds)
            + (p.method != nil ? PickScoring.method : 0) + (p.round != nil ? PickScoring.round : 0)
    }

    // 開打後：顯示你的預測與結果
    private func summary(_ p: Pick) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("你押 \(p.pickedName)" + [p.method?.text, p.round.map { "R\($0)" }].compactMap { $0 }.map { " · \($0)" }.joined())
                .font(.subheadline.weight(.semibold))
            if let r = p.resultText, !r.isEmpty { Text("結果：\(r)").font(.footnote).foregroundStyle(Color.ink2) }
            if p.outcome == .won {
                Text(scoreBreakdown(p)).font(.footnote).foregroundStyle(Color.octGold)
            } else if p.outcome == .pending {
                Text("比賽結束、資料更新後自動結算。").font(.footnote).foregroundStyle(Color.ink3)
            }
        }
    }

    private func outcomePill(_ p: Pick) -> some View {
        switch p.outcome {
        case .won: return StatusPill(text: "命中 +\(p.points)", kind: .gold)
        case .lost: return StatusPill(text: "沒中", kind: .finished)
        default: return StatusPill(text: "不計分", kind: .neutral)
        }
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

    var body: some View {
        if let p = picks.pick(for: bout.id) {
            switch p.outcome {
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

/// 戰卡上方「預言家」入口：已預測幾場，點進快速預測頁
struct PredictEntry: View {
    let event: FightEvent
    @EnvironmentObject var picks: PicksStore

    var body: some View {
        let open = event.bouts.filter(PicksStore.isOpen)
        let made = event.bouts.filter { picks.pick(for: $0.id) != nil }.count
        if !open.isEmpty || made > 0 {
            NavigationLink(value: PredictCardRoute(event: event)) {
                HStack(spacing: 10) {
                    Image(systemName: "wand.and.stars").font(.title3).foregroundStyle(Color.octGold)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("預言家").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        Text(open.isEmpty ? "已預測 \(made) 場 · 看結算" : "已預測 \(made)/\(event.bouts.count) 場 · 開打前都能改")
                            .font(.caption).foregroundStyle(Color.ink2)
                    }
                    Spacer()
                    Text(open.isEmpty ? "結果" : "預測").font(.subheadline.weight(.semibold)).foregroundStyle(.black)
                        .padding(.horizontal, 14).frame(height: 32)
                        .background(Color.octGold, in: Capsule())
                }
                .padding(12)
                .background(Color.octCard, in: RoundedRectangle(cornerRadius: Space.rowRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Space.rowRadius, style: .continuous).stroke(Color.octGold.opacity(0.35), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }
}

/// 整張戰卡一頁點完：每場兩個名字按鈕，點名字就是押他；勝法回合到對戰詳情加碼
struct PredictCardView: View {
    let event: FightEvent
    @EnvironmentObject var picks: PicksStore
    @EnvironmentObject var store: EventStore

    /// 下一場用 events.json 的版本（賠率、狀態較新）
    private var shown: FightEvent { store.file?.events.first { $0.id == event.id } ?? event }

    var body: some View {
        let ev = shown
        let made = ev.bouts.filter { picks.pick(for: $0.id) != nil }.count
        ScrollView {
            VStack(alignment: .leading, spacing: Space.gap) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(ev.title).font(.octHeavy(24))
                    Text("已預測 \(made)/\(ev.bouts.count) 場。點名字押勝方，點「加碼」猜勝法與回合。猜中 +\(PickScoring.winner)，押冷門依賠率加分。")
                        .font(.footnote).foregroundStyle(Color.ink2)
                }
                ForEach(ev.segments, id: \.key) { seg in
                    Text(SegmentName.text(seg.key) + (seg.bouts.compactMap(\.scheduledAt).min().map { " · \(TW.time($0))" } ?? ""))
                        .font(.footnote.weight(.semibold)).foregroundStyle(Color.ink3).padding(.top, 6)
                    ForEach(seg.bouts) { b in quickRow(b, ev) }
                }
            }
            .padding(.horizontal, Space.screen)
            .padding(.bottom, Space.section)
        }
        .background(Color.octBG.ignoresSafeArea())
        .navigationTitle("預言家")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func quickRow(_ b: Bout, _ ev: FightEvent) -> some View {
        let p = picks.pick(for: b.id)
        let open = PicksStore.isOpen(b)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if b.titleFight == true { StatusPill(text: "冠軍戰", kind: .title) }
                Text(b.metaText).font(.caption).foregroundStyle(Color.ink3).lineLimit(1)
                Spacer()
                if let p, p.outcome != .pending {
                    Text(p.outcome == .won ? "命中 +\(p.points)" : p.outcome == .lost ? "沒中" : "不計分")
                        .font(.caption.bold()).foregroundStyle(p.outcome == .won ? Color.octGold : Color.ink3)
                } else if !open {
                    Text(b.status == "post" ? b.resultShort : "已鎖定").font(.caption).foregroundStyle(Color.ink3)
                }
                NavigationLink(value: b) {
                    Text(p != nil && open ? "加碼 ›" : "詳情 ›").font(.caption.weight(.semibold)).foregroundStyle(Color.ink2)
                }
            }
            HStack(spacing: 8) {
                chip("red", b, ev, p, open)
                chip("blue", b, ev, p, open)
            }
        }
        .padding(12)
        .background(Color.octCard, in: RoundedRectangle(cornerRadius: Space.rowRadius, style: .continuous))
    }

    private func chip(_ side: String, _ b: Bout, _ ev: FightEvent, _ p: Pick?, _ open: Bool) -> some View {
        let f = side == "red" ? b.red : b.blue
        let on = p?.side == side
        let won = b.winner == side
        let bonus = PickScoring.underdogBonus(b.odds.map { side == "red" ? $0.red : $0.blue })
        let color: Color = side == "red" ? .cornerRed : .cornerBlue
        return Button {
            picks.set(side: side, bout: b, event: ev)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } label: {
            HStack(spacing: 6) {
                Headshot(fighter: f, color: on ? .octGold : color, size: 28)
                VStack(alignment: .leading, spacing: 0) {
                    Text(f.name).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    if bonus > 0 { Text("冷門 +\(bonus)").font(.caption2.monospacedDigit()).foregroundStyle(on ? Color.black.opacity(0.7) : Color.octGold) }
                }
                Spacer(minLength: 0)
                if won { Image(systemName: "checkmark.circle.fill").font(.caption).foregroundStyle(on ? Color.black : Color.octGold) }
            }
            .foregroundStyle(on ? Color.black : (b.winner != nil && !won ? Color.ink3 : .white))
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(on ? Color.octGold : Color.octCard2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!open)
        .accessibilityLabel("押 \(f.name)" + (on ? "，已選" : ""))
    }
}

// MARK: - 戰績頁

struct PicksRoute: Hashable {}

/// 「我的」頁的戰績摘要：積分、命中率、目前／最佳連勝
struct PickStatsGrid: View {
    let stats: PickStats

    var body: some View {
        HStack(spacing: 0) {
            cell("\(stats.points)", "積分")
            cell(stats.hitRateText, "命中率（\(stats.won)/\(stats.settled)）")
            cell("\(stats.streak)", "連勝 · 最佳 \(stats.bestStreak)")
        }
    }

    private func cell(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.octHeavy(26).monospacedDigit()).foregroundStyle(.white)
            Text(label).font(.caption2).foregroundStyle(Color.ink3).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}

struct PicksHistoryView: View {
    @EnvironmentObject var picks: PicksStore
    @EnvironmentObject var badges: BadgeStore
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
        HStack(spacing: 10) {
            Image(systemName: icon(p)).foregroundStyle(p.outcome == .won ? Color.octGold : Color.ink3).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(p.redName) vs \(p.blueName)").font(.subheadline).foregroundStyle(.white).lineLimit(1)
                Text("押 \(p.pickedName)" + [p.method?.text, p.round.map { "R\($0)" }].compactMap { $0 }.map { " · \($0)" }.joined()
                     + (p.isUnderdog ? "（冷門）" : ""))
                    .font(.caption).foregroundStyle(Color.ink2).lineLimit(1)
                if let r = p.resultText, !r.isEmpty, p.outcome != .pending {
                    Text(r).font(.caption).foregroundStyle(Color.ink3).lineLimit(1)
                } else if p.outcome == .pending, let t = p.scheduledAt {
                    Text("\(TW.time(t)) 開打").font(.caption).foregroundStyle(Color.ink3)
                }
            }
            Spacer(minLength: 4)
            Text(p.outcome == .won ? "+\(p.points)" : p.outcome == .lost ? "0" : p.outcome == .void ? "—" : "")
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
