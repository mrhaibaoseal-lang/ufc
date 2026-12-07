import SwiftUI

// 共用元件（v0.8 介面改版）：畫面只負責排列，樣式集中在這裡。

/// 狀態膠囊：直播、冠軍戰、已結束等
struct StatusPill: View {
    enum Kind { case live, title, finished, neutral, gold }
    let text: String
    var kind: Kind = .neutral

    var body: some View {
        HStack(spacing: 4) {
            if kind == .live { LiveDot() }
            Text(text)
        }
        .font(.caption.bold())
        .foregroundStyle(fg)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(bg, in: Capsule())
    }

    private var fg: Color {
        switch kind {
        case .live: return .white
        case .title, .gold: return .black
        case .finished, .neutral: return .ink2
        }
    }

    private var bg: Color {
        switch kind {
        case .live: return .octRed
        case .title, .gold: return .octGold
        case .finished, .neutral: return .octCard2
        }
    }
}

/// 閃爍的直播紅點（減少動態效果時不閃）
struct LiveDot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    var body: some View {
        Circle().fill(.white).frame(width: 6, height: 6)
            .opacity(dim ? 0.3 : 1)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.7).repeatForever()) { dim = true }
            }
    }
}

/// 區塊標題：左邊標題、右邊小字說明
struct SectionHeader: View {
    let title: String
    var trailing: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title3.weight(.semibold))
            Spacer()
            if let trailing { Text(trailing).font(.footnote).foregroundStyle(Color.ink3) }
        }
        .padding(.horizontal, 2)
    }
}

/// 去抽水勝率條：左紅右藍，兩端百分比
struct WinProbabilityBar: View {
    let odds: Odds

    private var red: Int { Int((odds.redProbability * 100).rounded()) }

    var body: some View {
        HStack(spacing: 8) {
            Text("\(red)%").frame(minWidth: 30, alignment: .leading)
            GeometryReader { geo in
                HStack(spacing: 2) {
                    Capsule().fill(Color.cornerRed).frame(width: max(4, geo.size.width * odds.redProbability - 1))
                    Capsule().fill(Color.cornerBlue)
                }
            }
            .frame(height: 4)
            Text("\(100 - red)%").frame(minWidth: 30, alignment: .trailing)
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(Color.ink2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("勝率 紅方 \(red)%，藍方 \(100 - red)%")
    }
}

/// 卡片底：實心深色、同心圓角
struct CardStyle: ViewModifier {
    var radius: CGFloat = Space.bigRadius
    var padding: CGFloat = Space.cardPad
    var color: Color = .octCard

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

extension View {
    func octCard(radius: CGFloat = Space.bigRadius, padding: CGFloat = Space.cardPad, color: Color = .octCard) -> some View {
        modifier(CardStyle(radius: radius, padding: padding, color: color))
    }

    /// 每個分頁共用：深色背景、右上搜尋按鈕
    func octScreen() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(Color.octBG.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { SearchButton() }
            }
    }
}

/// 右上角的放大鏡：任何分頁都能開搜尋
struct SearchButton: View {
    @EnvironmentObject var search: SearchStore

    var body: some View {
        Button { search.presented = true } label: { Image(systemName: "magnifyingglass") }
            .accessibilityLabel("搜尋選手或賽事")
    }
}

/// 主要／次要按鈕（膠囊）
struct PillButtonStyle: ButtonStyle {
    var primary = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(primary ? Color.octRed : Color.octCard2, in: Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// 選手大頭照：32／44／64／96 等大小，外框依紅藍角或收藏金
typealias FighterAvatar = Headshot
