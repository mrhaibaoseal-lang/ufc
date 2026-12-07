import SwiftUI

struct ContentView: View {
    @EnvironmentObject var favorites: FavoritesStore

    var body: some View {
        TabView {
            EventHomeView()
                .tabItem { Label("下一場", systemImage: "flame.fill") }
            EventListView()
                .tabItem { Label("賽事", systemImage: "calendar") }
            NewsView()
                .tabItem { Label("新聞", systemImage: "newspaper.fill") }
            RankingsView()
                .tabItem { Label("排名", systemImage: "list.number") }
            FavoritesView()
                .tabItem { Label("收藏", systemImage: "star.fill") }
                .badge(favorites.list.count)
        }
        .tint(Color.octRed)
    }
}

struct EventHomeView: View {
    @EnvironmentObject var store: EventStore
    @EnvironmentObject var history: HistoryStore
    @State private var notifyText: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if store.offline, let f = store.file {
                        OfflineBanner(updatedAt: f.generatedAt)
                    }
                    if let ev = store.nextEvent {
                        CountdownCard(event: ev)
                        WatchCard(event: ev, twitch: store.twitch)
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
            .navigationDestination(for: Fighter.self) { FighterView(fighter: $0) }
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
                                await NotificationScheduler.shared.scheduleFavoriteAlerts(events: history.upcomingMerged(with: store.file), favorites: FavoritesStore.saved())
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

    private var bannerURL: URL? { (event.thumbUrl ?? event.posterUrl).flatMap(URL.init(string:)) }
    private var posterURL: URL? { (event.posterUrl ?? event.thumbUrl).flatMap(URL.init(string:)) }

    var body: some View {
        VStack(spacing: 0) {
            if bannerURL != nil {
                // 宣傳圖依原比例完整顯示（寬滿版、高度跟著比例），點一下看大圖
                // 載入前先佔一個 16:9 的位置；用 EmptyView 會讓載入工作根本不啟動（0.4.1 的 bug）
                RemoteImage(url: bannerURL, contentMode: .fit) {
                    Color.octCard.aspectRatio(16 / 9, contentMode: .fit).overlay(ProgressView())
                }
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.caption.bold()).padding(6)
                            .background(.black.opacity(0.5)).clipShape(Circle())
                            .padding(8).foregroundStyle(.white)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { showPoster = true }
            }
            details
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .sheet(isPresented: $showPoster) {
            PosterViewer(url: posterURL)
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(event.title.uppercased())
                .font(.octHeavy(28))
                .foregroundStyle(.white)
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
                if event.status != "post" {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(countdown(to: main, now: ctx.date))
                        .font(.system(size: 40, weight: .heavy, design: .monospaced))
                        .foregroundStyle(Color.octRed)
                }
                }
                Text("主卡 \(TW.time(main))").font(.headline)
            }
            if let start = event.startAt, start != event.mainCardAt {
                Text("早場 \(TW.time(start))").font(.subheadline).foregroundStyle(.secondary)
            }
            if event.status == "pre" {
                AddToCalendarButton(event: event)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(
            LinearGradient(colors: [Color.octRed.opacity(0.35), Color.octCard], startPoint: .topLeading, endPoint: .bottomTrailing)
        )
    }

    private func faceOff(_ f: Fighter, color: Color) -> some View {
        NavigationLink(value: f) {
            VStack(spacing: 4) {
                Headshot(fighter: f, color: color, size: 84)
                Text(f.name).font(.subheadline.bold()).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                if let r = f.record { Text(r).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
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
    @EnvironmentObject var favorites: FavoritesStore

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

    /// 點選手進選手頁；收藏的選手名字旁加星星
    private func corner(_ f: Fighter, color: Color, won: Bool, odds: Int?, align: HorizontalAlignment) -> some View {
        NavigationLink(value: f) {
            HStack(spacing: 8) {
                if align == .leading { Headshot(fighter: f, color: favorites.contains(f.id) ? .octGold : color, size: 40) }
                info(f, color: color, won: won, odds: odds, align: align)
                if align == .trailing { Headshot(fighter: f, color: favorites.contains(f.id) ? .octGold : color, size: 40) }
            }
            .frame(maxWidth: .infinity, alignment: align == .leading ? .leading : .trailing)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func info(_ f: Fighter, color: Color, won: Bool, odds: Int?, align: HorizontalAlignment) -> some View {
        VStack(alignment: align, spacing: 2) {
            HStack(spacing: 4) {
                if won && align == .trailing { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.octGold) }
                if favorites.contains(f.id) && align == .trailing { Image(systemName: "star.fill").font(.caption2).foregroundStyle(Color.octGold) }
                Text(f.name).font(.headline).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.7)
                if favorites.contains(f.id) && align == .leading { Image(systemName: "star.fill").font(.caption2).foregroundStyle(Color.octGold) }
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

/// 海報大圖：保持原比例完整顯示不裁切，可雙指縮放、點兩下放大／還原。
struct PosterViewer: View {
    let url: URL?
    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1
    @State private var base: CGFloat = 1

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            RemoteImage(url: url, contentMode: .fit) { ProgressView().tint(.white) }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .scaleEffect(scale)
                .gesture(MagnifyGesture()
                    .onChanged { scale = max(1, min(4, base * $0.magnification)) }
                    .onEnded { _ in base = scale })
                .onTapGesture(count: 2) {
                    withAnimation { scale = scale > 1 ? 1 : 2; base = scale }
                }
                .padding(.vertical, 24)
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill").font(.title).foregroundStyle(.white.opacity(0.8))
            }
            .padding()
        }
        .presentationDragIndicator(.visible)
    }
}

/// 沒網路時的提示：資料是上次下載的，倒數照常走
struct OfflineBanner: View {
    let updatedAt: Date?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.slash")
            Text("離線中，顯示" + (updatedAt.map { " \(TW.time($0)) " } ?? "上次") + "下載的資料")
            Spacer()
        }
        .font(.footnote.bold())
        .foregroundStyle(.black)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Color.octGold)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}
