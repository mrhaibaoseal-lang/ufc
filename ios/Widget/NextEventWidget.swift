import SwiftUI
import WidgetKit

struct NextEventEntry: TimelineEntry {
    enum State { case ok, placeholder, noData, noEvent }
    let date: Date
    let event: FightEvent?
    var state: State = .ok
}

struct NextEventProvider: TimelineProvider {
    private var cacheURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("widget-events.json")
    }

    func placeholder(in context: Context) -> NextEventEntry { NextEventEntry(date: Date(), event: nil, state: .placeholder) }

    func getSnapshot(in context: Context, completion: @escaping (NextEventEntry) -> Void) {
        Task { completion(await entry()) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NextEventEntry>) -> Void) {
        Task {
            let e = await entry()
            let live = e.event?.isInLiveWindow() ?? false
            // 沒資料時 15 分鐘後再試，不要等一小時
            let next = Date().addingTimeInterval(live || e.state == .noData ? 15 * 60 : 60 * 60)
            completion(Timeline(entries: [e], policy: .after(next)))
        }
    }

    private func entry() async -> NextEventEntry {
        guard let f = await load() else { return NextEventEntry(date: Date(), event: nil, state: .noData) }
        guard let ev = f.nextEvent else { return NextEventEntry(date: Date(), event: nil, state: .noEvent) }
        return NextEventEntry(date: Date(), event: ev)
    }

    /// 小工具自己抓 events.json（不靠 App Group），失敗或格式壞掉就用上次存的。
    private func load() async -> EventsFile? {
        var req = URLRequest(url: AppConfig.dataURL)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 15
        if let result = try? await URLSession.shared.data(for: req),
           (result.1 as? HTTPURLResponse)?.statusCode == 200,
           let f = try? EventsDecoder.decode(result.0), !f.events.isEmpty {
            try? result.0.write(to: cacheURL, options: .atomic)
            return f
        }
        if let data = try? Data(contentsOf: cacheURL), let f = try? EventsDecoder.decode(data) {
            return f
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
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: entry.state == .noData ? "wifi.slash" : "calendar.badge.clock")
                    .font(.title3).foregroundStyle(Color.ink2)
                Spacer(minLength: 0)
                Text(message).font(.caption.bold()).foregroundStyle(.white)
                Text(entry.state == .noData ? "稍後會自動重試" : "打開 App 看賽程").font(.caption2).foregroundStyle(Color.ink2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .redacted(reason: entry.state == .placeholder ? .placeholder : [])
        }
    }

    private var message: String {
        switch entry.state {
        case .noData: return "暫時抓不到賽程"
        case .noEvent: return "還沒有公布下一場"
        default: return "下一場賽事"
        }
    }

    private func lastName(_ s: String) -> String { s.split(separator: " ").last.map(String.init) ?? s }
}
