import SwiftUI
import UIKit

/// 比賽日即時模式：直播期間焦點頁鎖定在戰況。
/// 正在打的場次（回合進度＋推估回合倒數）、下一場預告、整場進度；畫面停留時螢幕不自動鎖定。
/// 回合時間是依 ESPN 回報的本回合已打時間＋上次更新後經過的時間推估，不是官方計時。
struct LiveModePanel: View {
    let event: FightEvent
    @EnvironmentObject var store: EventStore

    private var live: Bout? { event.liveBout }

    /// 下一場：還沒打的場次裡最早打的（order 大的先打）
    private var upNext: Bout? {
        let pre = event.bouts.filter { $0.status == "pre" }
        return pre.sorted { $0.order > $1.order }.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.gap) {
            LiveProgressLine(event: event, updatedAt: store.liveUpdatedAt)
            if let b = live {
                LiveBoutCard(bout: b, updatedAt: store.liveUpdatedAt ?? Date())
                if let n = upNext { UpNextCard(bout: n, title: "下一場") }
            } else if let n = upNext {
                let started = event.bouts.contains { $0.status == "post" }
                WaitingBanner(text: started ? "場間休息，等待下一場" : "即將開打")
                UpNextCard(bout: n, title: started ? "下一場" : "第一場")
            } else {
                WaitingBanner(text: "全部場次已打完")
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}

/// 「第 5 / 12 場 · 資料 30 秒前更新」＋進度條
private struct LiveProgressLine: View {
    let event: FightEvent
    let updatedAt: Date?

    var body: some View {
        let total = event.bouts.count
        let done = event.bouts.filter { $0.status == "post" }.count
        let doing = event.liveBout == nil ? 0 : 1
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(doing == 1 ? "第 \(done + 1) / \(total) 場進行中" : "已完成 \(done) / \(total) 場")
                    .font(.footnote.weight(.semibold)).foregroundStyle(Color.ink2)
                Spacer()
                if let u = updatedAt {
                    TimelineView(.periodic(from: .now, by: 5)) { ctx in
                        let s = max(0, Int(ctx.date.timeIntervalSince(u)))
                        Text(s < 10 ? "剛更新" : (s < 90 ? "\(s) 秒前更新" : "\(s / 60) 分鐘前更新"))
                            .font(.caption).foregroundStyle(Color.ink3)
                    }
                }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.octCard2)
                    Capsule().fill(Color.octRed)
                        .frame(width: geo.size.width * CGFloat(done + doing) / CGFloat(max(total, 1)))
                }
            }
            .frame(height: 4)
        }
    }
}

/// 正在打的場次：頭像＋回合進度點＋推估回合倒數
private struct LiveBoutCard: View {
    let bout: Bout
    let updatedAt: Date

    private var totalRounds: Int { bout.rounds ?? (bout.titleFight == true ? 5 : 3) }

    /// ESPN 回報的本回合已打秒數（"3:12" → 192）
    private var baseElapsed: Int? {
        guard let c = bout.clock else { return nil }
        let p = c.split(separator: ":").compactMap { Int($0) }
        return p.count == 2 ? p[0] * 60 + p[1] : nil
    }

    var body: some View {
        NavigationLink(value: bout) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(bout.metaText).font(.footnote).foregroundStyle(Color.ink2).lineLimit(1)
                    Spacer()
                    StatusPill(text: "LIVE", kind: .live)
                }
                BoutNames(bout: bout, avatar: 52)
                roundDots
                timer
            }
            .padding(Space.cardPad)
            .background(Color.octCard, in: RoundedRectangle(cornerRadius: Space.bigRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Space.bigRadius, style: .continuous).stroke(Color.octRed.opacity(0.8), lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }

    private var roundDots: some View {
        let cur = bout.round ?? 1
        return HStack(spacing: 8) {
            ForEach(1...max(totalRounds, cur), id: \.self) { r in
                Text("R\(r)")
                    .font(.caption.weight(.bold)).monospacedDigit()
                    .frame(maxWidth: .infinity, minHeight: 28)
                    .foregroundStyle(r == cur ? Color.white : (r < cur ? Color.ink2 : Color.ink3))
                    .background(r == cur ? Color.octRed : (r < cur ? Color.octCard2 : Color.clear), in: Capsule())
                    .overlay(Capsule().stroke(r > cur ? Color.hairline : Color.clear, lineWidth: 1))
            }
        }
    }

    @ViewBuilder private var timer: some View {
        if let base = baseElapsed {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let elapsed = base + max(0, Int(ctx.date.timeIntervalSince(updatedAt)))
                let remain = 300 - elapsed
                VStack(spacing: 2) {
                    if remain > 0 {
                        Text(String(format: "%d:%02d", remain / 60, remain % 60))
                            .font(.octHeavy(44)).monospacedDigit()
                        Text("本回合剩餘（推估）").font(.caption).foregroundStyle(Color.ink3)
                    } else {
                        Text("回合結束").font(.octHeavy(28))
                        Text("等待下一回合或判決").font(.caption).foregroundStyle(Color.ink3)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        } else {
            Text("等待回合計時資料").font(.footnote).foregroundStyle(Color.ink3).frame(maxWidth: .infinity)
        }
    }
}

/// 下一場預告
private struct UpNextCard: View {
    let bout: Bout
    let title: String

    var body: some View {
        NavigationLink(value: bout) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(title).font(.footnote.weight(.semibold)).foregroundStyle(Color.ink2)
                    Text(bout.metaText).font(.footnote).foregroundStyle(Color.ink3).lineLimit(1)
                    Spacer()
                    if let t = bout.scheduledAt {
                        Text("約 \(TW.time(t))").font(.footnote.monospacedDigit()).foregroundStyle(Color.ink2)
                    }
                }
                BoutNames(bout: bout, avatar: 36)
            }
            .octCard(radius: Space.rowRadius, padding: 12)
        }
        .buttonStyle(.plain)
    }
}

private struct WaitingBanner: View {
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            ProgressView()
            Text(text).font(.subheadline.weight(.semibold))
        }
        .frame(maxWidth: .infinity, minHeight: 56)
        .octCard(radius: Space.rowRadius, padding: 12)
    }
}
