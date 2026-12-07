import SwiftUI

// 預言家介面元件（v0.21 改版）：紅藍角對戰卡面、勝法磚、八角回合、積分階梯、結果印章。
// 只負責外觀，資料與計分都在 Picks.swift。

/// 八角形（UFC 籠子）
struct Octagon: Shape {
    func path(in r: CGRect) -> Path {
        let c = min(r.width, r.height) * 0.29
        var p = Path()
        p.move(to: CGPoint(x: r.minX + c, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - c, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + c))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - c))
        p.addLine(to: CGPoint(x: r.maxX - c, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + c, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - c))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + c))
        p.closeSubpath()
        return p
    }
}

extension PickMethod {
    var icon: String {
        switch self { case .ko: return "bolt.fill"; case .sub: return "lock.fill"; case .dec: return "scalemass.fill" }
    }
    var hint: String {
        switch self { case .ko: return "打到裁判喊停"; case .sub: return "拍地認輸"; case .dec: return "打滿交裁判" }
    }
}

extension Pick {
    /// 目前選項全中可拿幾分
    var maxPoints: Int {
        PickScoring.winner + PickScoring.underdogBonus(odds)
            + (method != nil ? PickScoring.method : 0) + (round != nil ? PickScoring.round : 0)
    }
}

/// 某一方的狀態：決定卡面亮暗
enum CornerState { case idle, picked, faded, winner, loser }

/// 紅藍角卡面：點一下押他。大（對戰詳情）與小（整張戰卡）兩種
struct CornerPickPanel: View {
    let fighter: Fighter
    let side: String
    var probability: Double?
    var bonus: Int = 0
    var state: CornerState = .idle
    var compact = false
    var enabled = true
    let action: () -> Void

    private var color: Color { side == "red" ? .cornerRed : .cornerBlue }
    private var picked: Bool { state == .picked }
    private var dim: Bool { state == .faded || state == .loser }

    var body: some View {
        Button(action: action) {
            Group { if compact { compactBody } else { fullBody } }
                .frame(maxWidth: .infinity)
                .background(background)
                .overlay(border)
                .overlay(alignment: .top) { if !compact && picked { stamp.offset(y: -10) } }
                .scaleEffect(picked && !compact ? 1.03 : 1)
                .saturation(dim ? 0.25 : 1)
                .opacity(dim ? 0.55 : 1)
                .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .disabled(!enabled)
        .animation(.spring(response: 0.35, dampingFraction: 0.68), value: state)
        .accessibilityLabel("押 \(fighter.name)" + (picked ? "，已選" : ""))
    }

    private var radius: CGFloat { compact ? 14 : 20 }

    private var fullBody: some View {
        VStack(spacing: 6) {
            Text(side == "red" ? "RED CORNER" : "BLUE CORNER")
                .font(.system(size: 10, weight: .heavy).width(.condensed)).tracking(1.2)
                .foregroundStyle(color)
            Headshot(fighter: fighter, color: picked || state == .winner ? .octGold : color, size: 68, showFlag: true)
            Text(fighter.name).font(.subheadline.weight(.bold)).foregroundStyle(.white)
                .lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.7)
            if let r = fighter.record { Text(r).font(.caption.monospacedDigit()).foregroundStyle(Color.ink2) }
            HStack(spacing: 4) {
                if let p = probability {
                    Text("\(Int((p * 100).rounded()))%").font(.octHeavy(18).monospacedDigit()).foregroundStyle(.white)
                }
                if bonus > 0 {
                    Text("冷門 +\(bonus)").font(.caption2.bold().monospacedDigit()).foregroundStyle(.black)
                        .padding(.horizontal, 6).padding(.vertical, 2).background(Color.octGold, in: Capsule())
                } else if probability != nil {
                    Text("熱門").font(.caption2.bold()).foregroundStyle(Color.ink2)
                        .padding(.horizontal, 6).padding(.vertical, 2).background(Color.white.opacity(0.08), in: Capsule())
                }
            }
            .frame(height: 22)
        }
        .padding(.vertical, 14).padding(.horizontal, 8)
    }

    private var compactBody: some View {
        HStack(spacing: 8) {
            if side == "red" { avatar }
            VStack(alignment: side == "red" ? .leading : .trailing, spacing: 1) {
                Text(fighter.name).font(.footnote.weight(.semibold)).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.65)
                HStack(spacing: 4) {
                    if let p = probability { Text("\(Int((p * 100).rounded()))%").foregroundStyle(Color.ink2) }
                    if bonus > 0 { Text("+\(bonus)").foregroundStyle(Color.octGold) }
                }
                .font(.caption2.bold().monospacedDigit())
            }
            .frame(maxWidth: .infinity, alignment: side == "red" ? .leading : .trailing)
            if side == "blue" { avatar }
        }
        .padding(.horizontal, 8).frame(minHeight: 52)
    }

    private var avatar: some View {
        Headshot(fighter: fighter, color: picked || state == .winner ? .octGold : color, size: 34)
            .overlay(alignment: side == "red" ? .bottomTrailing : .bottomLeading) {
                if picked || state == .winner {
                    Image(systemName: state == .winner ? "crown.fill" : "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .bold)).foregroundStyle(Color.octGold)
                        .background(Circle().fill(Color.octBG).padding(1))
                        .offset(x: side == "red" ? 3 : -3, y: 3)
                        .transition(.scale(scale: 0.2).combined(with: .opacity))
                }
            }
    }

    private var background: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return shape.fill(LinearGradient(
            colors: [color.opacity(picked ? 0.55 : 0.2), Color.octCard2.opacity(picked ? 0.9 : 1)],
            startPoint: side == "red" ? .topLeading : .topTrailing,
            endPoint: side == "red" ? .bottomTrailing : .bottomLeading))
    }

    private var border: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .strokeBorder(picked || state == .winner ? Color.octGold : color.opacity(0.35), lineWidth: picked ? 2 : 1)
            .shadow(color: picked ? Color.octGold.opacity(0.55) : .clear, radius: 10)
    }

    /// 押下去蓋的章
    private var stamp: some View {
        Label("你的預言", systemImage: "checkmark.seal.fill")
            .font(.caption2.weight(.heavy)).foregroundStyle(.black)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Color.octGold, in: Capsule())
            .transition(.scale(scale: 1.8).combined(with: .opacity))
    }
}

/// 按下去稍微縮一下
struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// 中間的 VS 八角徽記
struct VSBadge: View {
    var size: CGFloat = 40
    var body: some View {
        ZStack {
            Octagon().fill(Color.octBG)
            Octagon().strokeBorderLike(Color.white.opacity(0.18), lineWidth: 1)
            Text("VS").font(.octHeavy(size * 0.38)).foregroundStyle(Color.ink2)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private extension Shape {
    /// Octagon 沒做 InsettableShape，邊框用一般 stroke 再縮一點
    func strokeBorderLike(_ color: Color, lineWidth: CGFloat) -> some View {
        self.stroke(color, lineWidth: lineWidth).padding(lineWidth / 2)
    }
}

/// 勝法三塊磚：再點一次取消
struct MethodTiles: View {
    let selected: PickMethod?
    var enabled = true
    let onSelect: (PickMethod?) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(PickMethod.allCases) { m in
                let on = selected == m
                Button { onSelect(on ? nil : m) } label: {
                    VStack(spacing: 4) {
                        Image(systemName: m.icon).font(.title3)
                            .symbolEffect(.bounce, value: on)
                        Text(m.text).font(.footnote.weight(.bold))
                        Text(m.hint).font(.system(size: 10)).foregroundStyle(on ? Color.black.opacity(0.6) : Color.ink3)
                    }
                    .foregroundStyle(on ? Color.black : .white)
                    .frame(maxWidth: .infinity, minHeight: 78)
                    .background(on ? Color.octGold : Color.octCard2, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(on ? Color.clear : Color.white.opacity(0.08), lineWidth: 1))
                }
                .buttonStyle(PressScaleStyle())
                .disabled(!enabled)
                .accessibilityLabel("勝法 \(m.text)" + (on ? "，已選" : ""))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: selected)
    }
}

/// 回合：一排八角，選中的填金
struct RoundPips: View {
    let rounds: Int
    let selected: Int?
    var enabled = true
    let onSelect: (Int?) -> Void

    var body: some View {
        HStack(spacing: 10) {
            ForEach(1...max(1, rounds), id: \.self) { r in
                let on = selected == r
                Button { onSelect(on ? nil : r) } label: {
                    ZStack {
                        Octagon().fill(on ? Color.octGold : Color.octCard2)
                        Octagon().strokeBorderLike(on ? Color.octGold : Color.white.opacity(0.15), lineWidth: 1)
                        VStack(spacing: 0) {
                            Text("R").font(.system(size: 9, weight: .heavy))
                            Text("\(r)").font(.octHeavy(20))
                        }
                        .foregroundStyle(on ? Color.black : .white)
                    }
                    .frame(width: 48, height: 48)
                    .scaleEffect(on ? 1.08 : 1)
                }
                .buttonStyle(PressScaleStyle())
                .disabled(!enabled)
                .accessibilityLabel("第 \(r) 回合" + (on ? "，已選" : ""))
            }
            Spacer(minLength: 0)
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: selected)
    }
}

/// 積分階梯：勝方、冷門、勝法、回合四格，已選的亮金，總分跳數字
struct PointsLadder: View {
    struct Step: Identifiable {
        let label: String
        let points: Int
        var state: Mark
        var id: String { label }
    }
    enum Mark { case available, chosen, hit, miss }

    let steps: [Step]
    let total: Int
    var totalLabel = "最高可得"

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                ForEach(steps) { s in cell(s) }
            }
            HStack(alignment: .firstTextBaseline) {
                Text(totalLabel).font(.caption).foregroundStyle(Color.ink2)
                Spacer()
                Text("\(total)").font(.octHeavy(28).monospacedDigit()).foregroundStyle(Color.octGold)
                    .contentTransition(.numericText(value: Double(total)))
                Text("分").font(.caption.bold()).foregroundStyle(Color.octGold)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: total)
    }

    private func cell(_ s: Step) -> some View {
        let lit = s.state == .chosen || s.state == .hit
        return VStack(spacing: 3) {
            HStack(spacing: 2) {
                if s.state == .hit { Image(systemName: "checkmark") }
                if s.state == .miss { Image(systemName: "xmark") }
                Text("+\(s.points)").monospacedDigit()
            }
            .font(.footnote.weight(.heavy))
            Text(s.label).font(.system(size: 10, weight: .semibold))
        }
        .foregroundStyle(lit ? Color.black : (s.state == .miss ? Color.ink3 : Color.ink2))
        .frame(maxWidth: .infinity, minHeight: 42)
        .background(lit ? Color.octGold : Color.octCard2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Color.octGold.opacity(s.state == .available ? 0.35 : 0), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
    }
}

/// 斜斜蓋上去的結果印章
struct ResultStamp: View {
    let outcome: Pick.Outcome
    let points: Int
    @State private var shown = false

    var body: some View {
        Text(text)
            .font(.octHeavy(20)).tracking(1)
            .foregroundStyle(color)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(color, lineWidth: 2.5))
            .rotationEffect(.degrees(-8))
            .scaleEffect(shown ? 1 : 1.8)
            .opacity(shown ? 1 : 0)
            .onAppear { withAnimation(.spring(response: 0.4, dampingFraction: 0.55).delay(0.15)) { shown = true } }
    }

    private var text: String {
        switch outcome {
        case .won: return "命中 +\(points)"
        case .lost: return "沒中"
        case .void: return "不計分"
        case .pending: return "待結算"
        }
    }

    private var color: Color {
        switch outcome {
        case .won: return .octGold
        case .lost: return .cornerRed.opacity(0.85)
        case .void, .pending: return .ink2
        }
    }
}

/// 圓環進度（已預測幾場、命中率）
struct ProgressRing<Center: View>: View {
    let value: Double
    var size: CGFloat = 56
    var line: CGFloat = 6
    @ViewBuilder let center: () -> Center

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.1), lineWidth: line)
            Circle().trim(from: 0, to: max(0.001, min(1, value)))
                .stroke(AngularGradient(colors: [Color.octGold.opacity(0.6), Color.octGold], center: .center),
                        style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
            center()
        }
        .frame(width: size, height: size)
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: value)
    }
}

/// 整張戰卡的預測進度：每場一小格，紅／藍＝押哪邊，金＝命中，暗＝沒押
struct CardProgressStrip: View {
    let bouts: [Bout]
    @EnvironmentObject var picks: PicksStore
    @EnvironmentObject var spoiler: SpoilerStore

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(bouts.reversed())) { b in
                Capsule().fill(color(b)).frame(height: 6)
            }
        }
        .animation(.easeOut(duration: 0.25), value: bouts.map { picks.pick(for: $0.id)?.side ?? "" })
        .accessibilityHidden(true)
    }

    private func color(_ b: Bout) -> Color {
        guard let p = picks.pick(for: b.id) else { return Color.white.opacity(0.1) }
        switch spoiler.hidesPick(p) ? Pick.Outcome.pending : p.outcome {
        case .won: return .octGold
        case .lost, .void: return Color.white.opacity(0.25)
        case .pending: return p.side == "red" ? .cornerRed : .cornerBlue
        }
    }
}
