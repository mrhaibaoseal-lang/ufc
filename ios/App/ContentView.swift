import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: EventStore
    @State private var notifyText: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let ev = store.nextEvent {
                        CountdownCard(event: ev)
                        ForEach(ev.segments, id: \.key) { seg in
                            SegmentSection(key: seg.key, bouts: seg.bouts)
                        }
                        footer
                    } else if store.loading {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
                    } else {
                        Text(store.errorText ?? "目前沒有賽事資料")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity).padding(.top, 80)
                    }
                }
                .padding()
            }
            .background(Color.octBG.ignoresSafeArea())
            .refreshable { await store.refresh() }
            .navigationTitle("下一場賽事")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task {
                            let ok = await NotificationScheduler.shared.requestPermission()
                            if ok {
                                await NotificationScheduler.shared.scheduleTest()
                                if let ev = store.nextEvent {
                                    await NotificationScheduler.shared.scheduleReminders(for: ev)
                                }
                                let n = await NotificationScheduler.shared.pendingCount()
                                notifyText = "10 秒後會收到測試通知，目前已排 \(n) 則提醒"
                            } else {
                                notifyText = "通知權限沒開，請到「設定 > 通知」開啟"
                            }
                        }
                    } label: { Image(systemName: "bell.badge") }
                }
            }
            .alert(notifyText ?? "", isPresented: Binding(get: { notifyText != nil }, set: { if !$0 { notifyText = nil } })) {
                Button("好") {}
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let err = store.errorText { Text(err).foregroundStyle(Color.octRed) }
            if let f = store.file {
                Text("資料來源：\(f.sources.joined(separator: "、"))")
                Text("更新於 \(TW.time(f.generatedAt))（台灣時間）")
            }
            if let t = store.liveUpdatedAt {
                Text("戰況即時更新於 \(TW.seconds(t))（比賽進行中每分鐘更新）")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.top, 8)
    }
}

struct CountdownCard: View {
    let event: FightEvent
    @State private var showPoster = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                Text(event.title.uppercased())
                    .font(.octHeavy(28))
                    .foregroundStyle(.white)
                Spacer()
                if (event.posterUrl ?? event.thumbUrl) != nil {
                    Button { showPoster = true } label: {
                        Label("海報", systemImage: "photo").font(.caption.bold())
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(.black.opacity(0.5)).clipShape(Capsule())
                    }
                    .foregroundStyle(.white)
                }
            }
            if let m = event.mainEvent {
                HStack(alignment: .center) {
                    faceOff(m.red, color: .octRed)
                    Text("VS").font(.octHeavy(26)).foregroundStyle(.white.opacity(0.8))
                    faceOff(m.blue, color: .octBlue)
                }
            }
            if let live = event.liveBout {
                HStack(spacing: 6) {
                    Text("● LIVE").font(.caption.bold()).foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.octRed).clipShape(Capsule())
                    Text("\(live.red.name) vs \(live.blue.name)").font(.subheadline.bold()).lineLimit(1)
                    if let r = live.round { Text("第 \(r) 回合").font(.subheadline).foregroundStyle(.secondary) }
                }
            } else if event.status == "post" {
                Text("賽事已結束").font(.subheadline.bold()).foregroundStyle(Color.octGold)
            }
            if !(event.venue?.text ?? "").isEmpty {
                Text(event.venue!.text).font(.subheadline).foregroundStyle(.secondary)
            }
            if let main = event.mainCardAt {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(countdown(to: main, now: ctx.date))
                        .font(.system(size: 40, weight: .heavy, design: .monospaced))
                        .foregroundStyle(Color.octRed)
                }
                Text("主卡 \(TW.time(main))").font(.headline)
            }
            if let start = event.startAt, start != event.mainCardAt {
                Text("早場 \(TW.time(start))").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background {
            ZStack {
                LinearGradient(colors: [Color.octRed.opacity(0.35), Color.octCard], startPoint: .topLeading, endPoint: .bottomTrailing)
                RemoteImage(url: (event.thumbUrl ?? event.posterUrl).flatMap(URL.init(string:))) { Color.clear }
                    .opacity(0.9)
                LinearGradient(colors: [.black.opacity(0.35), .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .sheet(isPresented: $showPoster) {
            ZStack {
                Color.black.ignoresSafeArea()
                RemoteImage(url: (event.posterUrl ?? event.thumbUrl).flatMap(URL.init(string:)), contentMode: .fit) { ProgressView() }
            }
            .presentationDragIndicator(.visible)
        }
    }

    private func faceOff(_ f: Fighter, color: Color) -> some View {
        VStack(spacing: 4) {
            Headshot(fighter: f, color: color, size: 84)
            Text(f.name).font(.subheadline.bold()).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
            if let r = f.record { Text(r).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity)
    }

    private func countdown(to date: Date, now: Date) -> String {
        let s = Int(date.timeIntervalSince(now))
        if s <= 0 { return "進行中" }
        let d = s / 86_400, h = s % 86_400 / 3600, m = s % 3600 / 60, sec = s % 60
        return d > 0 ? String(format: "%d天 %02d:%02d:%02d", d, h, m, sec) : String(format: "%02d:%02d:%02d", h, m, sec)
    }
}

struct SegmentSection: View {
    let key: String
    let bouts: [Bout]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(SegmentName.text(key)).font(.octHeavy(22))
                Spacer()
                if let t = bouts.first?.scheduledAt {
                    Text(TW.time(t)).font(.caption).foregroundStyle(.secondary)
                }
            }
            ForEach(bouts) { BoutRow(bout: $0) }
        }
    }
}

struct BoutRow: View {
    let bout: Bout

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                if bout.titleFight == true {
                    Text("冠軍戰").font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.octGold).foregroundStyle(.black).clipShape(Capsule())
                }
                Text([bout.weightClass, bout.rounds.map { "\($0) 回合" }].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if bout.status == "in" {
                    Text("LIVE" + (bout.round.map { " · 第 \($0) 回合" } ?? ""))
                        .font(.caption.bold()).foregroundStyle(Color.octRed)
                } else if bout.status == "post" {
                    Text(bout.result?.summary.isEmpty == false ? bout.result!.summary : (bout.statusText ?? "已結束"))
                        .font(.caption).foregroundStyle(Color.octGold)
                }
            }
            HStack {
                corner(bout.red, color: .octRed, won: bout.winner == "red", odds: bout.odds?.red, align: .leading)
                Text("VS").font(.octHeavy(18)).foregroundStyle(.secondary)
                corner(bout.blue, color: .octBlue, won: bout.winner == "blue", odds: bout.odds?.blue, align: .trailing)
            }
            if let o = bout.odds {
                GeometryReader { geo in
                    HStack(spacing: 0) {
                        Color.octRed.frame(width: geo.size.width * o.redProbability)
                        Color.octBlue
                    }
                }
                .frame(height: 4)
                .clipShape(Capsule())
                HStack {
                    Text("\(Int((o.redProbability * 100).rounded()))%")
                    Spacer()
                    Text("\(100 - Int((o.redProbability * 100).rounded()))%")
                }
                .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(Color.octCard)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.octRed, lineWidth: bout.status == "in" ? 2 : 0))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func corner(_ f: Fighter, color: Color, won: Bool, odds: Int?, align: HorizontalAlignment) -> some View {
        HStack(spacing: 8) {
            if align == .leading { Headshot(fighter: f, color: color, size: 40) }
            info(f, color: color, won: won, odds: odds, align: align)
            if align == .trailing { Headshot(fighter: f, color: color, size: 40) }
        }
        .frame(maxWidth: .infinity, alignment: align == .leading ? .leading : .trailing)
    }

    private func info(_ f: Fighter, color: Color, won: Bool, odds: Int?, align: HorizontalAlignment) -> some View {
        VStack(alignment: align, spacing: 2) {
            HStack(spacing: 4) {
                if won && align == .trailing { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.octGold) }
                Text(f.name).font(.headline).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.7)
                if won && align == .leading { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.octGold) }
            }
            HStack(spacing: 6) {
                if let r = f.record { Text(r) }
                if let o = odds { Text(o > 0 ? "+\(o)" : "\(o)").foregroundStyle(color) }
            }
            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
    }
}
