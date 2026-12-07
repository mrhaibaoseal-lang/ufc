import ActivityKit
import Foundation

/// 比賽時段內自動開啟即時動態，App 開著時每次拿到新戰況就更新；全部打完就結束。
@MainActor
enum LiveActivityManager {
    static func sync(event: FightEvent, roundStart: Date?) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let state = event.activityState(roundStart: roundStart)
        let existing = Activity<FightActivityAttributes>.activities
        let mine = existing.first { $0.attributes.eventName == event.title }

        // 別場賽事留下的就收掉
        for a in existing where a.id != mine?.id {
            await a.end(nil, dismissalPolicy: .immediate)
        }

        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(30 * 60))
        if state.phase == "done" || event.status == "post" {
            if let mine { await mine.end(content, dismissalPolicy: .after(Date().addingTimeInterval(3600))) }
            return
        }
        guard event.isInLiveWindow() else { return }
        if let mine {
            await mine.update(content)
        } else {
            _ = try? Activity.request(attributes: FightActivityAttributes(eventName: event.title),
                                      content: content, pushType: nil)
        }
    }
}
