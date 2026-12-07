import SwiftUI
import Charts

/// 選手頁「圖表」分頁：勝敗趨勢、勝法比例、量級分布。資料來自已載入的戰史（`FighterProfile.played`）。
/// 戰史是分批載入的，沒載完時頂端提示並提供「載入全部戰史」。

extension FightEntry {
    enum MethodKind: String, CaseIterable {
        case ko = "KO/TKO", sub = "降服", dec = "判定", other = "其他"
    }

    var methodKind: MethodKind {
        let m = (methodRaw ?? "").lowercased()
        if m.contains("decision") { return .dec }
        if m.contains("submission") { return .sub }
        if m.contains("ko") { return .ko }
        return .other
    }
}

struct FighterChartsView: View {
    let profile: FighterProfile
    let loadingAll: Bool
    let loadAll: () -> Void
    @State private var methodSide = "W"

    /// 舊 → 新，只算有勝負結果的（排除未打、無效比賽）
    private var fights: [FightEntry] {
        profile.played.reversed().filter { ["W", "L", "D"].contains($0.outcome ?? "") }
    }

    private static let colors: [String: Color] = ["W": .octWin, "L": .cornerRed, "D": .ink2]
    private static let names: [String: String] = ["W": "勝", "L": "敗", "D": "平"]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.gap) {
            if fights.isEmpty {
                Text("還沒有可畫圖的戰史").foregroundStyle(Color.ink2)
                    .frame(maxWidth: .infinity).padding(.top, 30)
            } else {
                loadBanner
                trend
                methods
                weights
            }
        }
    }

    // MARK: - 載入提示

    @ViewBuilder private var loadBanner: some View {
        if profile.hasMore {
            let total = profile.playedFlags.filter { $0 }.count
            HStack {
                Text("圖表依已載入的 \(profile.played.count) / \(total) 場計算")
                    .font(.footnote).foregroundStyle(Color.ink2)
                Spacer()
                Button(action: loadAll) {
                    HStack(spacing: 6) {
                        if loadingAll { ProgressView() }
                        Text(loadingAll ? "載入中…" : "載入全部戰史")
                    }
                    .font(.footnote.weight(.semibold))
                }
                .disabled(loadingAll)
            }
            .octCard(radius: Space.rowRadius, padding: 12)
        }
    }

    // MARK: - 勝敗趨勢

    private struct TrendPoint: Identifiable {
        let id: Int
        let index: Int
        let net: Int
        let outcome: String
        let label: String
    }

    private var trendPoints: [TrendPoint] {
        var net = 0
        return fights.enumerated().map { i, f in
            let o = f.outcome ?? "D"
            if o == "W" { net += 1 } else if o == "L" { net -= 1 }
            let opp = f.opponentName.map { "vs \($0)" } ?? ""
            return TrendPoint(id: i, index: i + 1, net: net, outcome: o, label: opp)
        }
    }

    private var trend: some View {
        let pts = trendPoints
        let wins = fights.filter { $0.outcome == "W" }.count
        let losses = fights.filter { $0.outcome == "L" }.count
        return VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "勝敗趨勢", trailing: "\(wins) 勝 \(losses) 敗")
            Text("累積淨勝場（勝 +1、敗 −1），由最早到最新").font(.caption).foregroundStyle(Color.ink3)
            Chart(pts) { p in
                RuleMark(y: .value("零", 0)).foregroundStyle(Color.hairline)
                LineMark(x: .value("場次", p.index), y: .value("淨勝場", p.net))
                    .foregroundStyle(Color.white.opacity(0.35))
                    .interpolationMethod(.monotone)
                PointMark(x: .value("場次", p.index), y: .value("淨勝場", p.net))
                    .foregroundStyle(by: .value("結果", Self.names[p.outcome] ?? "平"))
                    .symbolSize(60)
            }
            .chartForegroundStyleScale(domain: ["勝", "敗", "平"], range: [Color.octWin, Color.cornerRed, Color.ink2])
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 6)) { _ in
                    AxisValueLabel().foregroundStyle(Color.ink3)
                }
            }
            .chartYAxis {
                AxisMarks { _ in
                    AxisGridLine().foregroundStyle(Color.hairline)
                    AxisValueLabel().foregroundStyle(Color.ink3)
                }
            }
            .frame(height: 170)
            streakLine
        }
        .octCard(radius: Space.rowRadius, padding: 14)
    }

    /// 最長連勝與目前狀態
    private var streakLine: some View {
        var best = 0, cur = 0
        for f in fights {
            if f.outcome == "W" { cur += 1; best = max(best, cur) } else { cur = 0 }
        }
        let last5 = fights.suffix(5)
        let w5 = last5.filter { $0.outcome == "W" }.count
        return HStack {
            Text("最長連勝 \(best)").font(.footnote).foregroundStyle(Color.ink2)
            Spacer()
            Text("近 \(last5.count) 場 \(w5) 勝").font(.footnote).foregroundStyle(Color.ink2)
        }
    }

    // MARK: - 勝法比例

    private struct Slice: Identifiable {
        let kind: FightEntry.MethodKind
        let count: Int
        var id: String { kind.rawValue }
    }

    private func slices(_ outcome: String) -> [Slice] {
        let list = fights.filter { $0.outcome == outcome }
        return FightEntry.MethodKind.allCases.compactMap { k in
            let n = list.filter { $0.methodKind == k }.count
            return n > 0 ? Slice(kind: k, count: n) : nil
        }
    }

    private static let methodColors: [(String, Color)] = [
        ("KO/TKO", .cornerRed), ("降服", .cornerBlue), ("判定", .octGold), ("其他", .ink3),
    ]

    private var methods: some View {
        let data = slices(methodSide)
        let total = data.reduce(0) { $0 + $1.count }
        return VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "勝法比例", trailing: nil)
            Picker("", selection: $methodSide) {
                Text("勝場").tag("W")
                Text("敗場").tag("L")
            }
            .pickerStyle(.segmented)
            if data.isEmpty {
                Text(methodSide == "W" ? "沒有勝場資料" : "沒有敗場資料")
                    .font(.footnote).foregroundStyle(Color.ink2)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                HStack(spacing: 16) {
                    Chart(data) { s in
                        SectorMark(angle: .value("場數", s.count), innerRadius: .ratio(0.62), angularInset: 2)
                            .cornerRadius(4)
                            .foregroundStyle(by: .value("方式", s.kind.rawValue))
                    }
                    .chartForegroundStyleScale(domain: Self.methodColors.map(\.0), range: Self.methodColors.map(\.1))
                    .chartLegend(.hidden)
                    .frame(width: 130, height: 130)
                    .overlay {
                        VStack(spacing: 0) {
                            Text("\(total)").font(.octHeavy(28)).monospacedDigit()
                            Text(methodSide == "W" ? "勝" : "敗").font(.caption).foregroundStyle(Color.ink2)
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(data) { s in
                            HStack(spacing: 8) {
                                Circle().fill(Self.methodColors.first { $0.0 == s.kind.rawValue }?.1 ?? .ink3)
                                    .frame(width: 9, height: 9)
                                Text(s.kind.rawValue).font(.subheadline)
                                Spacer()
                                Text("\(s.count)").font(.subheadline.monospacedDigit().weight(.semibold))
                                Text("\(Int((Double(s.count) / Double(max(total, 1)) * 100).rounded()))%")
                                    .font(.caption.monospacedDigit()).foregroundStyle(Color.ink3)
                                    .frame(width: 38, alignment: .trailing)
                            }
                        }
                    }
                }
            }
        }
        .octCard(radius: Space.rowRadius, padding: 14)
    }

    // MARK: - 量級分布

    private struct WeightBar: Identifiable {
        let name: String
        let wins: Int
        let losses: Int
        var total: Int { wins + losses }
        var id: String { name }
    }

    private var weightBars: [WeightBar] {
        var dict: [String: (Int, Int)] = [:]
        for f in fights {
            guard let w = WeightClassName.zh(f.weightClass), !w.isEmpty else { continue }
            var v = dict[w] ?? (0, 0)
            if f.outcome == "W" { v.0 += 1 } else if f.outcome == "L" { v.1 += 1 }
            dict[w] = v
        }
        return dict.map { WeightBar(name: $0.key, wins: $0.value.0, losses: $0.value.1) }
            .sorted { $0.total > $1.total }
    }

    @ViewBuilder private var weights: some View {
        let bars = weightBars
        if !bars.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "量級分布", trailing: "出賽量級")
                Chart {
                    ForEach(bars) { b in
                        BarMark(x: .value("場數", b.wins), y: .value("量級", b.name))
                            .foregroundStyle(by: .value("結果", "勝"))
                        BarMark(x: .value("場數", b.losses), y: .value("量級", b.name))
                            .foregroundStyle(by: .value("結果", "敗"))
                    }
                }
                .chartForegroundStyleScale(domain: ["勝", "敗"], range: [Color.octWin, Color.cornerRed])
                .chartXAxis {
                    AxisMarks { _ in
                        AxisGridLine().foregroundStyle(Color.hairline)
                        AxisValueLabel().foregroundStyle(Color.ink3)
                    }
                }
                .chartYAxis {
                    AxisMarks { _ in AxisValueLabel().foregroundStyle(Color.ink2) }
                }
                .frame(height: CGFloat(max(bars.count, 1)) * 38 + 30)
                Text("統計的是這位選手出賽的量級（ESPN 沒提供每位對手的量級）")
                    .font(.caption).foregroundStyle(Color.ink3)
            }
            .octCard(radius: Space.rowRadius, padding: 14)
        }
    }
}
