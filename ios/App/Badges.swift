import SwiftUI

// 預言家成就徽章：全部本機計算，存在 UserDefaults（badges.v1：徽章 id → 解鎖時間）。
// 解鎖時跳動畫＋本地通知；戰績頁有徽章牆；分享圖卡帶已解鎖徽章。

enum BadgeTier: Int { case bronze, silver, gold
    var color: Color {
        switch self {
        case .bronze: return Color(red: 0.80, green: 0.50, blue: 0.20)
        case .silver: return Color(red: 0.78, green: 0.80, blue: 0.84)
        case .gold: return .octGold
        }
    }
}

struct Badge: Identifiable, Hashable {
    let id: String
    let name: String
    let desc: String
    let icon: String          // SF Symbol
    let tier: BadgeTier
    let target: Int           // 進度目標（一次性成就 = 1）
}

enum BadgeCatalog {
    static let all: [Badge] = [
        Badge(id: "first_win", name: "首戰告捷", desc: "第一次猜中勝方", icon: "flag.checkered", tier: .bronze, target: 1),
        Badge(id: "streak3", name: "三連勝", desc: "連續猜中 3 場", icon: "flame", tier: .bronze, target: 3),
        Badge(id: "streak5", name: "五連勝", desc: "連續猜中 5 場", icon: "flame.fill", tier: .silver, target: 5),
        Badge(id: "streak10", name: "十連勝", desc: "連續猜中 10 場", icon: "bolt.fill", tier: .gold, target: 10),
        Badge(id: "upset_ko", name: "冷門 KO 王", desc: "押冷門並猜中 KO/TKO 勝法", icon: "figure.boxing", tier: .silver, target: 1),
        Badge(id: "sweep", name: "主卡全對", desc: "一張戰卡的主卡每場都猜中（至少 3 場）", icon: "crown.fill", tier: .gold, target: 1),
        Badge(id: "pts100", name: "百分戰士", desc: "累積 100 分", icon: "star.fill", tier: .bronze, target: 100),
        Badge(id: "pts500", name: "五百分傳說", desc: "累積 500 分", icon: "star.circle.fill", tier: .gold, target: 500),
        Badge(id: "events10", name: "資深預言家", desc: "預測過 10 場賽事", icon: "calendar.badge.checkmark", tier: .silver, target: 10),
    ]
    static func badge(_ id: String) -> Badge? { all.first { $0.id == id } }
}

/// 算出每個徽章目前進度（>= target 就是解鎖）
enum BadgeEngine {
    static func progress(picks: [Pick], events: [FightEvent]) -> [String: Int] {
        let s = PickStats(picks)
        let eventsPicked = Set(picks.map(\.eventId).filter { !$0.isEmpty }).count
        let upsetKO = picks.contains { $0.outcome == .won && $0.isUnderdog && $0.methodHit && $0.method == .ko }
        return [
            "first_win": s.won,
            "streak3": s.bestStreak, "streak5": s.bestStreak, "streak10": s.bestStreak,
            "upset_ko": upsetKO ? 1 : 0,
            "sweep": hasSweep(picks: picks, events: events) ? 1 : 0,
            "pts100": s.points, "pts500": s.points,
            "events10": eventsPicked,
        ]
    }

    /// 主卡（至少 3 場）每場都有預測且全部猜中
    static func hasSweep(picks: [Pick], events: [FightEvent]) -> Bool {
        let byId = Dictionary(picks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for ev in events {
            let main = ev.bouts.filter { $0.segment == "main" }
            guard main.count >= 3, main.allSatisfy({ $0.status == "post" }) else { continue }
            if main.allSatisfy({ byId[$0.id]?.outcome == .won }) { return true }
        }
        return false
    }

    static func earned(picks: [Pick], events: [FightEvent]) -> Set<String> {
        let p = progress(picks: picks, events: events)
        return Set(BadgeCatalog.all.filter { (p[$0.id] ?? 0) >= $0.target }.map(\.id))
    }
}

private let badgesKey = "badges.v1"
private let badgesSeededKey = "badges.seeded"
private let badgesNotifyKey = "badges.notify"

@MainActor
final class BadgeStore: ObservableObject {
    @Published private(set) var unlocked: [String: Date] = [:]
    @Published private(set) var progress: [String: Int] = [:]
    /// 等著播解鎖動畫的徽章（一次播一個）
    @Published var queue: [Badge] = []
    @Published var notify: Bool = UserDefaults.standard.object(forKey: badgesNotifyKey) as? Bool ?? true {
        didSet { UserDefaults.standard.set(notify, forKey: badgesNotifyKey) }
    }

    init() {
        if let d = UserDefaults.standard.data(forKey: badgesKey),
           let m = try? JSONDecoder().decode([String: Date].self, from: d) { unlocked = m }
    }

    var unlockedBadges: [Badge] {
        BadgeCatalog.all.filter { unlocked[$0.id] != nil }
            .sorted { (unlocked[$0.id] ?? .distantPast) > (unlocked[$1.id] ?? .distantPast) }
    }

    func isUnlocked(_ b: Badge) -> Bool { unlocked[b.id] != nil }
    func progress(_ b: Badge) -> Int { min(b.target, progress[b.id] ?? 0) }

    /// 結算後呼叫：算出新達成的徽章，記錄、排動畫、發通知。
    /// 第一次執行（舊版升級上來）只靜靜補上已達成的，不跳動畫也不通知。
    func evaluate(picks: [Pick], events: [FightEvent]) {
        progress = BadgeEngine.progress(picks: picks, events: events)
        let earned = BadgeEngine.earned(picks: picks, events: events)
        let new = BadgeCatalog.all.filter { earned.contains($0.id) && unlocked[$0.id] == nil }
        guard !new.isEmpty else { return }
        let quiet = !UserDefaults.standard.bool(forKey: badgesSeededKey)
        UserDefaults.standard.set(true, forKey: badgesSeededKey)
        for b in new { unlocked[b.id] = Date() }
        if let d = try? JSONEncoder().encode(unlocked) { UserDefaults.standard.set(d, forKey: badgesKey) }
        guard !quiet, !SpoilerStore.isOn else { return }   // 防暴雷開著：靜靜解鎖，不跳動畫不通知
        queue.append(contentsOf: new)
        if notify {
            Task { await NotificationScheduler.shared.notifyBadges(new.map { ($0.id, $0.name, $0.desc) }) }
        }
    }

    /// 匯入備份：聯集，同一個徽章取較早的解鎖時間。回傳新補回的數量；不跳動畫也不通知。
    func merge(_ other: [String: Date]) -> Int {
        var added = 0
        for (id, d) in other where BadgeCatalog.badge(id) != nil {
            if let cur = unlocked[id] { if d < cur { unlocked[id] = d } }
            else { unlocked[id] = d; added += 1 }
        }
        UserDefaults.standard.set(true, forKey: badgesSeededKey)
        if let d = try? JSONEncoder().encode(unlocked) { UserDefaults.standard.set(d, forKey: badgesKey) }
        return added
    }

    func dismissCurrent() { if !queue.isEmpty { queue.removeFirst() } }
}

// MARK: - 徽章圖示

struct BadgeMedal: View {
    let badge: Badge
    var unlocked = true
    var size: CGFloat = 56

    var body: some View {
        let c = unlocked ? badge.tier.color : Color.white.opacity(0.18)
        ZStack {
            Circle().fill(LinearGradient(colors: [c.opacity(unlocked ? 0.35 : 0.10), Color.octCard2], startPoint: .top, endPoint: .bottom))
            Circle().stroke(c, lineWidth: max(2, size / 22))
            Image(systemName: unlocked ? badge.icon : "lock.fill")
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(c)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - 徽章牆（戰績頁）

struct BadgeWallSection: View {
    @EnvironmentObject var badges: BadgeStore
    private let cols = [GridItem(.adaptive(minimum: 96), spacing: 10)]

    var body: some View {
        Section {
            LazyVGrid(columns: cols, spacing: 14) {
                ForEach(BadgeCatalog.all) { b in cell(b) }
            }
            .padding(.vertical, 6)
        } header: {
            Text("成就徽章 \(badges.unlockedBadges.count)/\(BadgeCatalog.all.count)")
        } footer: {
            Text("解鎖時會跳動畫並發本機通知（「我的」可關通知）。")
        }
        .listRowBackground(Color.octCard)
    }

    private func cell(_ b: Badge) -> some View {
        let on = badges.isUnlocked(b)
        return VStack(spacing: 5) {
            BadgeMedal(badge: b, unlocked: on, size: 56)
            Text(b.name).font(.caption.weight(.semibold)).foregroundStyle(on ? .white : Color.ink3)
                .lineLimit(1).minimumScaleFactor(0.7)
            if on {
                Text(badges.unlocked[b.id].map { TW.short($0) } ?? "").font(.caption2).foregroundStyle(Color.ink3)
            } else if b.target > 1 {
                Text("\(badges.progress(b))/\(b.target)").font(.caption2.monospacedDigit()).foregroundStyle(Color.ink3)
            } else {
                Text(b.desc).font(.caption2).foregroundStyle(Color.ink3).lineLimit(2).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(b.name)，\(on ? "已解鎖" : "未解鎖")，\(b.desc)")
    }
}

// MARK: - 解鎖動畫

struct BadgeUnlockOverlay: View {
    @EnvironmentObject var badges: BadgeStore
    @State private var shown = false

    var body: some View {
        ZStack {
            if let b = badges.queue.first {
                Color.black.opacity(0.72).ignoresSafeArea().onTapGesture { dismiss() }
                VStack(spacing: 16) {
                    ZStack {
                        Circle().fill(b.tier.color.opacity(0.25)).frame(width: 220, height: 220)
                            .scaleEffect(shown ? 1.15 : 0.3).opacity(shown ? 0.0 : 0.9)
                            .animation(.easeOut(duration: 1.1).repeatForever(autoreverses: false), value: shown)
                        ForEach(0..<10, id: \.self) { i in
                            Image(systemName: "sparkle").font(.system(size: 14)).foregroundStyle(b.tier.color)
                                .offset(y: shown ? -118 : -20)
                                .rotationEffect(.degrees(Double(i) * 36))
                                .opacity(shown ? 1 : 0)
                                .animation(.spring(response: 0.7, dampingFraction: 0.6).delay(0.15), value: shown)
                        }
                        BadgeMedal(badge: b, size: 130)
                            .scaleEffect(shown ? 1 : 0.1)
                            .rotation3DEffect(.degrees(shown ? 0 : 180), axis: (x: 0, y: 1, z: 0))
                            .animation(.spring(response: 0.6, dampingFraction: 0.55), value: shown)
                    }
                    .frame(height: 240)
                    Text("解鎖徽章").font(.footnote.weight(.semibold)).foregroundStyle(Color.ink2)
                    Text(b.name).font(.octHeavy(30)).foregroundStyle(b.tier.color)
                    Text(b.desc).font(.subheadline).foregroundStyle(.white).multilineTextAlignment(.center)
                    if badges.queue.count > 1 {
                        Text("還有 \(badges.queue.count - 1) 個").font(.caption).foregroundStyle(Color.ink3)
                    }
                    Button(action: dismiss) {
                        Text(badges.queue.count > 1 ? "下一個" : "太棒了")
                            .font(.headline).foregroundStyle(.black)
                            .padding(.horizontal, 36).frame(height: 44)
                            .background(Color.octGold, in: Capsule())
                    }
                    .padding(.top, 6)
                }
                .padding(24)
                .id(b.id)
                .onAppear { play() }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: badges.queue.first?.id)
        .allowsHitTesting(!badges.queue.isEmpty)
    }

    private func play() {
        shown = false
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { shown = true }
    }

    private func dismiss() {
        shown = false
        badges.dismissCurrent()
    }
}
