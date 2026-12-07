import AppIntents
import ImageIO
import SwiftUI
import WidgetKit

// 「追蹤選手」小工具。
// 側載（Feather 重簽）後 App Group 可能失效，所以小工具不讀 App 的收藏，
// 改成在小工具上「編輯小工具」自己挑最多 3 位選手（名單來自 data 分支 search.json）。
// 賽程自己抓 events.json 與 years/YYYY.json，不需要任何共用儲存。

private enum WidgetData {
    static let base = "https://raw.githubusercontent.com/mrhaibaoseal-lang/ufc/data/"
    static var dir: URL { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0] }

    /// 先網路、失敗用上次存的
    static func fetch(_ path: String) async -> Data? {
        let cache = dir.appendingPathComponent("widget-" + path.replacingOccurrences(of: "/", with: "-"))
        guard let url = URL(string: base + path) else { return try? Data(contentsOf: cache) }
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 15
        if let (data, resp) = try? await URLSession.shared.data(for: req), (resp as? HTTPURLResponse)?.statusCode == 200,
           (try? JSONSerialization.jsonObject(with: data)) != nil {   // 不是合法 JSON 就不蓋掉快取
            try? data.write(to: cache, options: .atomic)
            return data
        }
        return try? Data(contentsOf: cache)
    }

    static func headshot(_ id: String) async -> UIImage? {
        guard let url = URL(string: "https://a.espncdn.com/i/headshots/mma/players/full/\(id).png") else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceThumbnailMaxPixelSize: 160]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}

// MARK: - 選手清單（編輯小工具時挑選）

struct FighterEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "選手"
    static let defaultQuery = FighterQuery()

    let id: String
    let name: String
    let subtitle: String?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: subtitle.map { LocalizedStringResource(stringLiteral: $0) })
    }
}

private struct SearchFile: Decodable {
    struct F: Decodable { let id: String; let name: String; let fights: Int?; let record: String?; let rank: String? }
    let fighters: [F]
}

struct FighterQuery: EntityStringQuery {
    private func all() async -> [SearchFile.F] {
        guard let d = await WidgetData.fetch("search.json"),
              let f = try? JSONDecoder().decode(SearchFile.self, from: d) else { return [] }
        return f.fighters
    }
    private func entity(_ f: SearchFile.F) -> FighterEntity {
        FighterEntity(id: f.id, name: f.name, subtitle: [f.record, f.rank].compactMap { $0 }.joined(separator: " · "))
    }

    func entities(for identifiers: [String]) async throws -> [FighterEntity] {
        let set = Set(identifiers)
        return await all().filter { set.contains($0.id) }.map(entity)
    }

    func entities(matching string: String) async throws -> [FighterEntity] {
        func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let words = fold(string).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return try await suggestedEntities() }
        return await all()
            .filter { f in let n = fold(f.name); return words.allSatisfy { n.contains($0) } }
            .sorted { ($0.fights ?? 0) > ($1.fights ?? 0) }
            .prefix(30).map(entity)
    }

    func suggestedEntities() async throws -> [FighterEntity] {
        await all().filter { $0.rank != nil }.sorted { ($0.fights ?? 0) > ($1.fights ?? 0) }.prefix(30).map(entity)
    }
}

struct FavoriteFightersIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "追蹤選手"
    static let description = IntentDescription("選最多 3 位選手，顯示他們的下一場。")

    @Parameter(title: "選手 1") var fighter1: FighterEntity?
    @Parameter(title: "選手 2") var fighter2: FighterEntity?
    @Parameter(title: "選手 3") var fighter3: FighterEntity?

    var picked: [FighterEntity] { [fighter1, fighter2, fighter3].compactMap { $0 } }
}

// MARK: - 時間軸

struct FighterItem: Identifiable {
    let id: String
    let name: String
    let opponent: String?
    let date: Date?
    let eventName: String?
    let title: Bool
    let live: Bool
    let headshot: UIImage?
}

struct FighterEntry: TimelineEntry {
    let date: Date
    let items: [FighterItem]
    let configured: Bool
    /// 賽程檔一個都抓不到（也沒快取）：顯示「暫時抓不到賽程」而不是「尚無已公布賽程」
    var noData = false
}

struct FavoriteFightersProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> FighterEntry { FighterEntry(date: Date(), items: [], configured: true) }

    func snapshot(for configuration: FavoriteFightersIntent, in context: Context) async -> FighterEntry {
        await build(configuration)
    }

    func timeline(for configuration: FavoriteFightersIntent, in context: Context) async -> Timeline<FighterEntry> {
        let e = await build(configuration)
        let soon = e.noData || e.items.contains { $0.live || ($0.date.map { $0.timeIntervalSinceNow < 6 * 3600 } ?? false) }
        return Timeline(entries: [e], policy: .after(Date().addingTimeInterval(soon ? 15 * 60 : 60 * 60)))
    }

    private func build(_ cfg: FavoriteFightersIntent) async -> FighterEntry {
        let picked = cfg.picked
        guard !picked.isEmpty else { return FighterEntry(date: Date(), items: [], configured: false) }

        // events.json 優先（有即時戰況），再補今年、明年的年份檔
        let year = Calendar(identifier: .gregorian).component(.year, from: Date())
        var events: [FightEvent] = []
        var loaded = 0
        for path in ["events.json", "years/\(year).json", "years/\(year + 1).json"] {
            if let d = await WidgetData.fetch(path), let f = try? EventsDecoder.decode(d) { events += f.events; loaded += 1 }
        }

        // 頭像同時抓（逐一抓最多要 30 秒，小工具可能被系統中斷）
        let shots: [String: UIImage] = await withTaskGroup(of: (String, UIImage?).self) { g in
            for p in picked { g.addTask { (p.id, await WidgetData.headshot(p.id)) } }
            var out: [String: UIImage] = [:]
            for await (id, img) in g { if let img { out[id] = img } }
            return out
        }

        var items: [FighterItem] = []
        for p in picked {
            let now = Date()
            var best: (bout: Bout, event: FightEvent, date: Date)?
            var seen = Set<String>()
            for ev in events {
                for b in ev.bouts where (b.red.id == p.id || b.blue.id == p.id) && b.status != "post" && seen.insert(b.id).inserted {
                    guard let d = b.scheduledAt ?? ev.startAt, d > now.addingTimeInterval(-6 * 3600) || b.status == "in" else { continue }
                    if d < (best?.date ?? .distantFuture) { best = (b, ev, d) }
                }
            }
            let img = shots[p.id]
            if let (b, ev, d) = best {
                let opp = b.red.id == p.id ? b.blue.name : b.red.name
                items.append(FighterItem(id: p.id, name: p.name, opponent: opp, date: d, eventName: ev.shortName ?? ev.title,
                                         title: b.titleFight == true, live: b.status == "in", headshot: img))
            } else {
                items.append(FighterItem(id: p.id, name: p.name, opponent: nil, date: nil, eventName: nil, title: false, live: false, headshot: img))
            }
        }
        items.sort { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
        return FighterEntry(date: Date(), items: items, configured: true, noData: loaded == 0)
    }
}

// MARK: - 畫面

struct FavoriteFightersWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "FavoriteFighters", intent: FavoriteFightersIntent.self, provider: FavoriteFightersProvider()) { entry in
            FavoriteFightersView(entry: entry)
                .containerBackground(for: .widget) {
                    LinearGradient(colors: [Color.octGold.opacity(0.22), Color.octCard, Color.octBG], startPoint: .top, endPoint: .bottom)
                }
        }
        .configurationDisplayName("追蹤選手")
        .description("長按小工具選最多 3 位選手，顯示他們的下一場與倒數。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct FavoriteFightersView: View {
    let entry: FighterEntry
    @Environment(\.widgetFamily) var family

    var body: some View {
        Group {
            if !entry.configured {
                VStack(spacing: 4) {
                    Image(systemName: "star.circle").font(.title2).foregroundStyle(Color.octGold)
                    Text("長按小工具 → 編輯小工具\n選擇要追蹤的選手").font(.caption).multilineTextAlignment(.center).foregroundStyle(Color.ink2)
                }
            } else if entry.items.isEmpty {
                Text("載入中…").font(.caption).foregroundStyle(.secondary)
                    .redacted(reason: .placeholder)
            } else if family == .systemSmall, let it = entry.items.first {
                small(it)
            } else {
                VStack(spacing: 8) {
                    ForEach(entry.items.prefix(3)) { row($0) }
                    Spacer(minLength: 0)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(.white)
    }

    private func avatar(_ it: FighterItem, _ size: CGFloat) -> some View {
        ZStack {
            Circle().fill(Color.octCard2)
            if let img = it.headshot {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                Text(initials(it.name)).font(.system(size: size * 0.38, weight: .bold)).foregroundStyle(Color.ink2)
            }
        }
        .frame(width: size, height: size).clipShape(Circle())
        .overlay(Circle().stroke(Color.octGold, lineWidth: 1.5))
    }

    private func small(_ it: FighterItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                avatar(it, 34)
                Text(it.name).font(.caption.bold()).lineLimit(2).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            if let opp = it.opponent {
                Text("vs \(opp)").font(.caption2).foregroundStyle(Color.ink2).lineLimit(1)
                countdown(it, big: 20)
                if let d = it.date { Text(TW.time(d)).font(.caption2).foregroundStyle(Color.ink2).lineLimit(1) }
            } else {
                Text(entry.noData ? "暫時抓不到賽程" : "尚無已公布賽程").font(.caption).foregroundStyle(Color.ink2)
            }
        }
    }

    private func row(_ it: FighterItem) -> some View {
        HStack(spacing: 10) {
            avatar(it, 38)
            VStack(alignment: .leading, spacing: 1) {
                Text(it.name).font(.subheadline.bold()).lineLimit(1)
                if let opp = it.opponent {
                    Text("vs \(opp)" + (it.title ? " · 冠軍戰" : "")).font(.caption).foregroundStyle(Color.ink2).lineLimit(1)
                    if let d = it.date {
                        Text((it.eventName.map { $0 + " · " } ?? "") + TW.time(d)).font(.caption2).foregroundStyle(Color.ink3).lineLimit(1)
                    }
                } else {
                    Text(entry.noData ? "暫時抓不到賽程" : "尚無已公布賽程").font(.caption).foregroundStyle(Color.ink2)
                }
            }
            Spacer(minLength: 4)
            if it.opponent != nil { countdown(it, big: 15).multilineTextAlignment(.trailing).frame(width: 70, alignment: .trailing) }
        }
    }

    @ViewBuilder private func countdown(_ it: FighterItem, big: CGFloat) -> some View {
        if it.live {
            Text("● 直播中").font(.caption.bold()).foregroundStyle(Color.octRed)
        } else if let d = it.date, d > entry.date {
            Text(d, style: .relative).font(.octHeavy(big)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
    }

    private func initials(_ n: String) -> String {
        n.split(separator: " ").prefix(2).compactMap { $0.first }.map(String.init).joined().uppercased()
    }
}
