import ActivityKit
import Foundation

/// 動態島／鎖定畫面即時動態的資料。App 開著時由 App 更新；回合倒數在手機上自己跑。
struct FightActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// live = 正在打；next = 等下一場；done = 全部打完
        var phase: String
        var redName: String
        var blueName: String
        var weightClass: String?
        var round: Int?
        var totalRounds: Int?
        var roundStart: Date?
        var lastResult: String?
        var boutsDone: Int
        var boutsTotal: Int

        var roundEnd: Date? { roundStart?.addingTimeInterval(300) }
        var roundText: String {
            guard let r = round else { return phase == "next" ? "下一場" : "" }
            return totalRounds.map { "R\(r)/\($0)" } ?? "R\(r)"
        }
    }

    var eventName: String
}

extension FightEvent {
    /// 依目前戰況組出即時動態內容。roundStart：這回合大約幾點開始（本地估算）。
    func activityState(roundStart: Date?) -> FightActivityAttributes.ContentState {
        let done = bouts.filter { $0.status == "post" }.count
        // 戰卡由 order 大（早場第一場）往 1（主賽）打
        let recent = bouts.first { $0.status == "post" }
        let lastResult = recent.map { b -> String in
            let w = b.winner == "red" ? b.red.name : (b.winner == "blue" ? b.blue.name : nil)
            let res = b.result?.summary ?? ""
            return [w.map { "\($0) 勝" }, res.isEmpty ? nil : res].compactMap { $0 }.joined(separator: " · ")
        }
        if let live = liveBout {
            return .init(phase: "live", redName: live.red.name, blueName: live.blue.name,
                         weightClass: live.weightClass, round: live.round, totalRounds: live.rounds,
                         roundStart: roundStart, lastResult: lastResult, boutsDone: done, boutsTotal: bouts.count)
        }
        if let next = bouts.last(where: { $0.status == "pre" }) {
            return .init(phase: "next", redName: next.red.name, blueName: next.blue.name,
                         weightClass: next.weightClass, round: nil, totalRounds: next.rounds,
                         roundStart: nil, lastResult: lastResult, boutsDone: done, boutsTotal: bouts.count)
        }
        let main = bouts.first
        return .init(phase: "done", redName: main?.red.name ?? "", blueName: main?.blue.name ?? "",
                     weightClass: main?.weightClass, round: nil, totalRounds: nil, roundStart: nil,
                     lastResult: lastResult, boutsDone: done, boutsTotal: bouts.count)
    }
}
