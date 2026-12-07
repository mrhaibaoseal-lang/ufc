import ActivityKit
import SwiftUI
import WidgetKit

struct FightLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FightActivityAttributes.self) { ctx in
            LockScreenView(name: ctx.attributes.eventName, s: ctx.state)
                .activityBackgroundTint(Color.octBG.opacity(0.9))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { ctx in
            let s = ctx.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(s.redName).font(.caption.bold()).foregroundStyle(Color.cornerRed).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(s.blueName).font(.caption.bold()).foregroundStyle(Color.cornerBlue).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 0) {
                        Text(s.roundText).font(.octHeavy(16))
                        RoundTimer(s: s).font(.octHeavy(22)).monospacedDigit()
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(s.lastResult.map { "上一場：\($0)" } ?? ctx.attributes.eventName)
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            } compactLeading: {
                Text(s.phase == "live" ? (s.round.map { "R\($0)" } ?? "LIVE") : "VS")
                    .font(.caption.bold()).foregroundStyle(Color.octRed)
            } compactTrailing: {
                if s.phase == "live", let end = s.roundEnd, end > Date() {
                    Text(timerInterval: Date()...end, countsDown: true)
                        .monospacedDigit().frame(maxWidth: 44).font(.caption)
                } else {
                    Text("\(s.boutsDone)/\(s.boutsTotal)").font(.caption).monospacedDigit()
                }
            } minimal: {
                Text(s.round.map { "R\($0)" } ?? "🥊").font(.caption2.bold()).foregroundStyle(Color.octRed)
            }
        }
    }
}

struct RoundTimer: View {
    let s: FightActivityAttributes.ContentState

    var body: some View {
        if s.phase == "live", let start = s.roundStart, let end = s.roundEnd, end > Date() {
            Text(timerInterval: start...end, countsDown: true).monospacedDigit()
        } else if s.phase == "live" {
            Text("LIVE").foregroundStyle(Color.octRed)
        } else if s.phase == "next" {
            Text("準備中").foregroundStyle(.secondary)
        } else {
            Text("結束").foregroundStyle(Color.octGold)
        }
    }
}

struct LockScreenView: View {
    let name: String
    let s: FightActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if s.phase == "live" {
                    Text("● LIVE").font(.caption2.bold()).padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Color.octRed).clipShape(Capsule())
                } else if s.phase == "next" {
                    Text("下一場").font(.caption2.bold()).foregroundStyle(Color.ink2)
                }
                Text(name).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Text("第 \(min(s.boutsDone + 1, s.boutsTotal))/\(s.boutsTotal) 場").font(.caption2).foregroundStyle(.secondary)
            }
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) { Circle().fill(Color.cornerRed).frame(width: 6, height: 6); Text(s.redName).font(.headline).lineLimit(1) }
                    HStack(spacing: 6) { Circle().fill(Color.cornerBlue).frame(width: 6, height: 6); Text(s.blueName).font(.headline).lineLimit(1) }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text(s.roundText).font(.octHeavy(18)).foregroundStyle(Color.ink2)
                    RoundTimer(s: s).font(.octHeavy(30)).monospacedDigit()
                        .frame(maxWidth: 110, alignment: .trailing)
                }
            }
            if let last = s.lastResult {
                Text("上一場：\(last)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding()
        .foregroundStyle(.white)
    }
}
