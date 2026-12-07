import SwiftUI

/// 載入中的骨架畫面：灰色色塊＋流光，取代空白或單一轉圈。
struct Shimmer: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = -1

    func body(content: Content) -> some View {
        content
            .overlay {
                if !reduceMotion {
                    GeometryReader { geo in
                        LinearGradient(colors: [.clear, .white.opacity(0.12), .clear],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: geo.size.width * 0.6)
                            .offset(x: phase * geo.size.width * 1.6)
                    }
                    .allowsHitTesting(false)
                }
            }
            .clipped()
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 1.3).repeatForever(autoreverses: false)) { phase = 1 }
            }
    }
}

extension View {
    func shimmer() -> some View { modifier(Shimmer()) }
}

/// 一塊灰色佔位
struct SkeletonBlock: View {
    var width: CGFloat? = nil
    var height: CGFloat = 14
    var radius: CGFloat = 6
    var body: some View {
        RoundedRectangle(cornerRadius: radius)
            .fill(Color.octCard2)
            .frame(width: width, height: height)
    }
}

/// 列表一列：圓形頭像＋兩行字（賽程、新聞、排名共用）
struct SkeletonRow: View {
    var round = true
    var body: some View {
        HStack(spacing: 12) {
            if round {
                Circle().fill(Color.octCard2).frame(width: 48, height: 48)
            } else {
                SkeletonBlock(width: 64, height: 48, radius: 8)
            }
            VStack(alignment: .leading, spacing: 8) {
                SkeletonBlock(height: 14)
                SkeletonBlock(width: 140, height: 11)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
    }
}

/// 一疊骨架列；`inCard` 時包在深色卡片裡（排名用在 ScrollView）
struct SkeletonList: View {
    var rows = 6
    var round = true
    var inCard = false
    var body: some View {
        VStack(spacing: 6) {
            ForEach(0..<rows, id: \.self) { _ in SkeletonRow(round: round) }
        }
        .padding(inCard ? 14 : 0)
        .background(inCard ? Color.octCard : .clear, in: RoundedRectangle(cornerRadius: 14))
        .shimmer()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("載入中")
    }
}

/// 焦點頁：海報橫幅＋倒數＋戰卡幾列
struct FocusSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.gap) {
            SkeletonBlock(height: 200, radius: 16)
            SkeletonBlock(width: 220, height: 22)
            SkeletonBlock(width: 140, height: 13)
            SkeletonBlock(height: 72, radius: 14)
            VStack(spacing: 6) {
                ForEach(0..<5, id: \.self) { _ in SkeletonRow() }
            }
            .padding(14)
            .background(Color.octCard, in: RoundedRectangle(cornerRadius: 14))
        }
        .shimmer()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("載入中")
    }
}
