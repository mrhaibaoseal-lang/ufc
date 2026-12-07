import SwiftUI

/// 排名顯示用：「輕量級 #3」「輕量級冠軍」
enum RankText {
    static func label(division: String, rank: String) -> String {
        switch rank {
        case "C": return "\(division)冠軍"
        case "IC": return "\(division)暫定冠軍"
        default: return "\(division) #\(rank)"
        }
    }

    static func moveText(_ m: RankingsFile.Move?) -> String? {
        switch m {
        case .new: return "NEW"
        case .change(let n) where n > 0: return "▲\(n)"
        case .change(let n) where n < 0: return "▼\(-n)"
        default: return nil
        }
    }

    /// 名次的數值（冠軍 0、暫定 0.5），用來判斷升降
    static func value(_ rank: String) -> Double {
        switch rank { case "C": return 0; case "IC": return 0.5; default: return Double(rank) ?? 99 }
    }
}

/// 收藏選手名次變動提示：App 讀到新的 rankings.json 時，跟上次記下的名次比對，
/// 有變就發一則本機通知。第一次看到某位收藏選手只記錄不通知。
/// 側載沒有推播，所以只有 App 開著（或回到前景）時才會偵測到。
@MainActor
enum RankAlerts {
    static let enabledKey = "rank.alerts"
    private static let snapKey = "rankSnapshot.v1"   // [fighterId: [divisionKey: rank]]

    static func check(rankings: RankingsFile, favorites: [FavoriteFighter]) async {
        guard !rankings.divisions.isEmpty else { return }
        let old = (UserDefaults.standard.dictionary(forKey: snapKey) as? [String: [String: String]]) ?? [:]
        var new: [String: [String: String]] = [:]
        var lines: [(id: String, name: String, text: String)] = []

        for fav in favorites {
            var now: [String: String] = [:]
            var names: [String: String] = [:]
            for d in rankings.divisions {
                if let r = d.fighters.first(where: { $0.id == fav.id }) { now[d.key] = r.rank; names[d.key] = d.nameZh }
            }
            new[fav.id] = now
            guard let before = old[fav.id] else { continue }   // 第一次只記錄
            func short(_ r: String) -> String { r == "C" ? "冠軍" : r == "IC" ? "暫定冠軍" : "#\(r)" }
            for (key, rank) in now {
                let div = names[key] ?? ""
                if let prev = before[key] {
                    guard prev != rank else { continue }
                    let up = RankText.value(rank) < RankText.value(prev)
                    lines.append((fav.id, fav.name, "\(div)：\(short(prev)) → \(short(rank)) \(up ? "▲ 上升" : "▼ 下降")"))
                } else {
                    lines.append((fav.id, fav.name, "進榜了！\(RankText.label(division: div, rank: rank))"))
                }
            }
            for (key, prev) in before where now[key] == nil {
                // 這次的排名檔根本沒有這個量級（來源暫時缺資料）：不算跌出，名次先留著
                guard let d = rankings.divisions.first(where: { $0.key == key }) else {
                    new[fav.id]?[key] = prev
                    continue
                }
                lines.append((fav.id, fav.name, "跌出\(d.nameZh)排名（原 \(short(prev))）"))
            }
        }
        UserDefaults.standard.set(new, forKey: snapKey)
        if UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true, !SpoilerStore.isOn, !lines.isEmpty {
            await NotificationScheduler.shared.notifyRankChanges(lines)
        }
    }
}
