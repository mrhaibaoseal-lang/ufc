import SwiftUI
import EventKit
import EventKitUI

/// 「加入行事曆」：用系統的新增行事曆事件畫面（iOS 17 起不需要行事曆權限，使用者按「加入」才寫入）。
enum CalendarExport {
    struct Option: Identifiable {
        let id: String
        let label: String
        let start: Date
        let end: Date
    }

    /// 依卡別開打時間列出可加入的時段：主卡、副卡、早場、整場
    static func options(for ev: FightEvent) -> [Option] {
        var starts: [(key: String, at: Date)] = ev.segments.compactMap { seg in
            seg.bouts.compactMap(\.scheduledAt).min().map { (seg.key, $0) }
        }
        if starts.isEmpty, let main = ev.mainCardAt { starts = [("main", main)] }
        if !starts.contains(where: { $0.key == "main" }), let main = ev.mainCardAt { starts.append(("main", main)) }
        starts.sort { $0.at < $1.at }
        guard let mainStart = starts.first(where: { $0.key == "main" })?.at else { return [] }
        let mainEnd = mainStart.addingTimeInterval(3 * 3600)
        var list: [Option] = []
        for (i, s) in starts.enumerated().reversed() {
            let end = i + 1 < starts.count ? starts[i + 1].at : mainEnd
            list.append(Option(id: s.key, label: SegmentName.text(s.key), start: s.at, end: end))
        }
        if let first = starts.first, first.key != "main" {
            list.append(Option(id: "all", label: "整場（\(SegmentName.text(first.key))到主卡結束）", start: first.at, end: mainEnd))
        }
        return list
    }

    static func makeEvent(_ ev: FightEvent, option: Option, store: EKEventStore) -> EKEvent {
        let e = EKEvent(eventStore: store)
        let fight = ev.mainEvent.map { "\($0.red.name) vs \($0.blue.name)" }
        e.title = "\(ev.title)（\(option.id == "all" ? "整場" : option.label)）" + (fight.map { "：\($0)" } ?? "")
        e.startDate = option.start
        e.endDate = option.end
        e.timeZone = TW.zone
        e.location = ev.venue?.text
        e.url = Videoland.liveWebURL
        e.addAlarm(EKAlarm(relativeOffset: -30 * 60))
        var notes: [String] = ["台灣時間 \(TW.time(option.start)) 開打"]
        for seg in ev.segments where option.id == "all" || seg.key == option.id {
            notes.append("")
            notes.append("【\(SegmentName.text(seg.key))】")
            for b in seg.bouts {
                notes.append("・\(b.red.name) vs \(b.blue.name)" + (b.weightClass.map { "（\($0)）" } ?? ""))
            }
        }
        notes.append("")
        notes.append("緯來體育 Twitch：\(Videoland.liveWebURL.absoluteString)")
        e.notes = notes.joined(separator: "\n")
        return e
    }
}

/// 倒數卡上的「加入行事曆」選單
struct AddToCalendarButton: View {
    let event: FightEvent
    @State private var editing: EKEvent?
    private static let ekStore = EKEventStore()

    var body: some View {
        let opts = CalendarExport.options(for: event)
        if !opts.isEmpty {
            Menu {
                ForEach(opts) { o in
                    Button {
                        editing = CalendarExport.makeEvent(event, option: o, store: Self.ekStore)
                    } label: {
                        Text("\(o.label)  \(TW.time(o.start))")
                    }
                }
            } label: {
                Label("加入行事曆", systemImage: "calendar.badge.plus")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Color.octCard2, in: Capsule())
            }
            .sheet(item: Binding(get: { editing.map(EventBox.init) }, set: { editing = $0?.event })) { box in
                EventEditSheet(event: box.event, store: Self.ekStore) { editing = nil }
                    .ignoresSafeArea()
            }
        }
    }

    private struct EventBox: Identifiable {
        let event: EKEvent
        var id: ObjectIdentifier { ObjectIdentifier(event) }
    }
}

private struct EventEditSheet: UIViewControllerRepresentable {
    let event: EKEvent
    let store: EKEventStore
    let done: () -> Void

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let vc = EKEventEditViewController()
        vc.eventStore = store
        vc.event = event
        vc.editViewDelegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: EKEventEditViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    final class Coordinator: NSObject, EKEventEditViewDelegate {
        let done: () -> Void
        init(done: @escaping () -> Void) { self.done = done }
        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
            done()
        }
    }
}
