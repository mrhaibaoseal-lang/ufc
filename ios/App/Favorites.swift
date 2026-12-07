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
struct FavoriteBout {
    let event: FightEvent
    let bout: Bout
    let fighter: Fighter
    let opponent: Fighter
}

extension Array where Element == FightEvent {
    /// 還沒打完的賽事中，某選手的場次
    func upcomingBout(for fighterId: String) -> FavoriteBout? {
        for ev in sorted(by: { ($0.startAt ?? .distantFuture) < ($1.startAt ?? .distantFuture) }) where ev.status != "post" {
            for b in ev.bouts where b.status != "post" {
                if b.red.id == fighterId { return FavoriteBout(event: ev, bout: b, fighter: b.red, opponent: b.blue) }
                if b.blue.id == fighterId { return FavoriteBout(event: ev, bout: b, fighter: b.blue, opponent: b.red) }
            }
        }
        return nil
    }
}

/// 收藏分頁：收藏的選手、下一場、提醒狀態
struct FavoritesView: View {
    @EnvironmentObject var store: EventStore
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var history: HistoryStore

    var body: some View {
        NavigationStack {
            Group {
                if favorites.list.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "star").font(.system(size: 44)).foregroundStyle(Color.octGold)
                        Text("還沒有收藏的選手").font(.headline)
                        Text("在戰卡點選手進入選手頁，按右上角星星收藏。\n收藏的選手被排上戰卡時，會自動在他那個卡別開打前提醒你。")
                            .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .padding(32)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(favorites.list) { fav in
                            NavigationLink(value: fav.fighter) { row(fav) }
                                .listRowBackground(Color.octCard)
                        }
                        .onDelete { favorites.remove(at: $0) }
                        Section {
                            EmptyView()
                        } footer: {
                            Text("收藏選手出賽時，會在他所在卡別開打前 15 分鐘通知你（需要開啟通知權限）。左滑可取消收藏。")
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Color.octBG.ignoresSafeArea())
            .navigationTitle("收藏選手")
            .navigationDestination(for: Fighter.self) { FighterView(fighter: $0) }
            .toolbar { if !favorites.list.isEmpty { EditButton() } }
        }
    }

    private func row(_ fav: FavoriteFighter) -> some View {
        HStack(spacing: 12) {
            Headshot(fighter: fav.fighter, color: .octGold, size: 52)
            VStack(alignment: .leading, spacing: 3) {
                Text(fav.name).font(.headline)
                HStack(spacing: 6) {
                    if let r = fav.record { Text(r).monospacedDigit() }
                    if let c = fav.country { Text(c) }
                }
                .font(.caption).foregroundStyle(.secondary)
                if let fb = history.upcomingMerged(with: store.file).upcomingBout(for: fav.id) {
                    HStack(spacing: 4) {
                        Image(systemName: "bell.fill").foregroundStyle(Color.octGold)
                        Text("vs \(fb.opponent.name)")
                        if let t = fb.bout.scheduledAt ?? fb.event.startAt { Text("· \(TW.time(t))") }
                    }
                    .font(.caption.bold()).foregroundStyle(.white)
                } else {
                    Text("尚未排上戰卡").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
