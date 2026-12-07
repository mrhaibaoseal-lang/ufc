import SwiftUI

/// 收藏的選手，存在本機（UserDefaults），不需要帳號。
struct FavoriteFighter: Codable, Identifiable, Hashable {
    let id: String
    var name: String
    var record: String?
    var country: String?
    var headshotUrl: String?
    var addedAt: Date

    var fighter: Fighter { Fighter(id: id, name: name, record: record, country: country, headshotUrl: headshotUrl) }
}

private let favoritesKey = "favoriteFighters.v1"

@MainActor
final class FavoritesStore: ObservableObject {
    @Published private(set) var list: [FavoriteFighter] = []
    init() { list = Self.saved() }

    /// 給通知排程用（不在主執行緒也能讀）
    nonisolated static func saved() -> [FavoriteFighter] {
        guard let data = UserDefaults.standard.data(forKey: favoritesKey),
              let l = try? JSONDecoder().decode([FavoriteFighter].self, from: data) else { return [] }
        return l
    }

    var ids: Set<String> { Set(list.map(\.id)) }
    func contains(_ id: String) -> Bool { list.contains { $0.id == id } }

    func toggle(_ f: Fighter) {
        if contains(f.id) {
            list.removeAll { $0.id == f.id }
        } else {
            list.insert(FavoriteFighter(id: f.id, name: f.name, record: f.record, country: f.country,
                                        headshotUrl: f.headshotUrl ?? FighterBio.headshot(f.id), addedAt: Date()), at: 0)
        }
        save()
    }

    func remove(at offsets: IndexSet) {
        list.remove(atOffsets: offsets)
        save()
    }

    /// 戰卡或選手頁拿到較新的戰績時順便更新
    func refresh(from f: Fighter) {
        guard let i = list.firstIndex(where: { $0.id == f.id }) else { return }
        var changed = false
        if let r = f.record, r != list[i].record { list[i].record = r; changed = true }
        if let c = f.country, c != list[i].country { list[i].country = c; changed = true }
        if changed { save() }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(list) { UserDefaults.standard.set(data, forKey: favoritesKey) }
    }
}

/// 收藏選手在已公布戰卡上的場次
struct FavoriteFighterBout {
    let event: FightEvent
    let bout: Bout
    let fighter: Fighter
    let opponent: Fighter
}

extension Array where Element == FightEvent {
    /// 還沒打完的賽事中，某選手的場次
    func upcomingBout(for fighterId: String) -> FavoriteFighterBout? {
        for ev in sorted(by: { ($0.startAt ?? .distantFuture) < ($1.startAt ?? .distantFuture) }) where ev.status != "post" {
            for b in ev.bouts where b.status != "post" {
                if b.red.id == fighterId { return FavoriteFighterBout(event: ev, bout: b, fighter: b.red, opponent: b.blue) }
                if b.blue.id == fighterId { return FavoriteFighterBout(event: ev, bout: b, fighter: b.blue, opponent: b.red) }
            }
        }
        return nil
    }
}

