import SwiftUI
import WidgetKit

struct NextEventEntry: TimelineEntry {
    let date: Date
    let event: FightEvent?
}

struct NextEventProvider: TimelineProvider {
    private var cacheURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("widget-events.json")
    }

    func placeholder(in context: Context) -> NextEventEntry { NextEventEntry(date: Date(), event: nil) }

    func getSnapshot(in context: Context, completion: @escaping (NextEventEntry) -> Void) {
        Task { completion(NextEventEntry(date: Date(), event: await load())) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NextEventEntry>) -> Void) {
        Task {
            let ev = await load()
            let live = ev?.isInLiveWindow() ?? false
            let next = Date().addingTimeInterval(live ? 15 * 60 : 60 * 60)
            completion(Timeline(entries: [NextEventEntry(date: Date(), event: ev)], policy: .after(next)))
        }
    }

    /// 小工具自己抓 events.json（不靠 App Group），失敗就用上次存的。
    private func load() async -> FightEvent? {
        var req = URLRequest(url: AppConfig.dataURL)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 15
        if let result = try? await URLSession.shared.data(for: req),
           (result.1 as? HTTPURLResponse)?.statusCode == 200,
           let f = try? EventsDecoder.decode(result.0) {
            try? result.0.write(to: cacheURL, options: .atomic)
            return f.nextEvent
        }
        if let data = try? Data(contentsOf: cacheURL), let f = try? EventsDecoder.decode(data) {
            return f.nextEvent
        }
        return nil
    }
}

struct NextEventWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NextEvent", provider: NextEventProvider()) { entry in
            NextEventView(entry: entry)
                .containerBackground(for: .widget) {
                    LinearGradient(colors: [Color.octRed.opacity(0.32), Color.octCard, Color.octBG], startPoint: .top, endPoint: .bottom)
                }
        }
        .configurationDisplayName("下一場賽事")
        .description("倒數、主賽對戰與台灣時間")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct NextEventView: View {
    let entry: NextEventEntry
    @Environment(\.widgetFamily) var family

    var body: some View {
        if let ev = entry.event {
            VStack(alignment: .leading, spacing: 4) {
                Text((ev.shortName ?? ev.title).uppercased()).font(.octHeavy(family == .systemSmall ? 15 : 18))
                    .lineLimit(1).minimumScaleFactor(0.7)
                if let m = ev.mainEvent {
                    if family == .systemSmall {
                        Text(lastName(m.red.name) + " vs " + lastName(m.blue.name)).font(.caption.bold()).lineLimit(1)
                    } else {
                        Text("\(m.red.name) vs \(m.blue.name)").font(.subheadline.bold()).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if ev.isInLiveWindow() {
                    Text("● 直播中").font(.caption.bold()).foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 2).background(Color.octRed, in: Capsule())
                } else if let main = ev.mainCardAt, main > entry.date {
                    Text(main, style: .relative).font(.octHeavy(family == .systemSmall ? 20 : 26)).monospacedDigit()
                        .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
                }
                if let main = ev.mainCardAt {
                    Text("主卡 \(TW.time(main))").font(.caption2).foregroundStyle(Color.ink2).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .foregroundStyle(.white)
        } else {
            Text("載入中…").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func lastName(_ s: String) -> String { s.split(separator: " ").last.map(String.init) ?? s }
}
