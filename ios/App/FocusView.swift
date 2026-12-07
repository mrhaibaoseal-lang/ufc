import SwiftUI
import UserNotifications

/// 焦點分頁：只回答「下一場什麼時候、誰打誰、去哪看」。
/// 賽前：賽事卡 → 轉播一行 → 分段戰卡。比賽時段：直播大縮圖 → 正在打 → 剛結束 → 分段戰卡。
struct EventHomeView: View {
    @EnvironmentObject var store: EventStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.gap) {
                    if store.offline, let f = store.file {
                        OfflineBanner(updatedAt: f.generatedAt)
                    }
                    if let ev = store.nextEvent {
                        EventPage(event: ev)
                    } else if store.loading {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
                    } else {
                        ContentUnavailableView("目前沒有賽事資料", systemImage: "calendar.badge.exclamationmark",
                                               description: Text(store.errorText ?? "下拉重新整理"))
                            .padding(.top, 60)
                    }
                }
                .padding(.horizontal, Space.screen)
                .padding(.bottom, Space.section)
            }
            .octScreen()
            .refreshable { await store.refresh() }
            .navigationTitle("焦點")
            .octDestinations()
        }
    }
}

/// 一場賽事的完整頁面內容（焦點分頁與賽程點進去共用）
struct EventPage: View {
    let event: FightEvent
    @EnvironmentObject var store: EventStore

    private var live: Bool { event.status != "post" && event.isInLiveWindow() }
    private var isNext: Bool { event.id == store.nextEvent?.id }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.gap) {
            if live {
                EventTitleLine(event: event)
                WatchCard(event: event, twitch: store.twitch)
                if let b = event.liveBout { LiveNowCard(bout: b) }
                RecentResults(event: event)
            } else {
                EventHeroCard(event: event)
                if isNext || event.status == "post" {
                    WatchBar(event: event, twitch: store.twitch)
                }
            }
            BoutCardSection(event: event)
                .padding(.top, 8)
        }
    }
}

// MARK: - 賽事卡

/// 比賽時段的精簡標題：賽事名＋場館
struct EventTitleLine: View {
    let event: FightEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(event.title.uppercased()).font(.octHeavy(26)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer()
                StatusPill(text: "直播中", kind: .live)
            }
            if let v = event.venue?.text, !v.isEmpty {
                Text(v).font(.footnote).foregroundStyle(Color.ink2)
            }
        }
    }
}

/// 賽事主卡：賽前倒數＋提醒／行事曆，賽後顯示主賽結果。海報只當底色，點右上看大圖。
struct EventHeroCard: View {
    let event: FightEvent
    @EnvironmentObject var favorites: FavoritesStore
    @State private var showPoster = false

    private var posterURL: URL? { (event.posterUrl ?? event.thumbUrl).flatMap(URL.init(string:)) }
    private var bannerURL: URL? { (event.thumbUrl ?? event.posterUrl).flatMap(URL.init(string:)) }
    private var finished: Bool { event.status == "post" }

    var body: some View {
        VStack(spacing: 14) {
            header
            if let m = event.mainEvent {
                NavigationLink(value: m) { faceOff(m) }.buttonStyle(.plain)
            }
            if finished {
                resultLine
            } else {
                if let main = event.mainCardAt { CountdownView(target: main) }
                timeChips
                if event.status == "pre" {
                    HStack(spacing: 10) {
                        RemindButton(event: event)
                        AddToCalendarButton(event: event)
                    }
                }
            }
        }
        .padding(Space.cardPad)
        .frame(maxWidth: .infinity)
        .background { background }
        .clipShape(RoundedRectangle(cornerRadius: Space.bigRadius, style: .continuous))
        .sheet(isPresented: $showPoster) { PosterViewer(url: posterURL) }
    }

    private var header: some View {
        VStack(spacing: 4) {
            HStack(alignment: .top) {
                Text(event.title.uppercased())
                    .font(.octHeavy(28)).foregroundStyle(.white)
                    .lineLimit(2).minimumScaleFactor(0.7)
                Spacer()
                if posterURL != nil {
                    Button { showPoster = true } label: {
                        Image(systemName: "photo").font(.subheadline)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.glass)
                    .accessibilityLabel("看宣傳海報")
                }
            }
            HStack(spacing: 6) {
                if event.mainEvent?.titleFight == true { StatusPill(text: "冠軍戰", kind: .title) }
                if let v = event.venue?.text, !v.isEmpty {
                    Text(v).font(.footnote).foregroundStyle(Color.ink2).lineLimit(1)
                }
                Spacer()
            }
        }
    }

    private func faceOff(_ m: Bout) -> some View {
        HStack(alignment: .top) {
            corner(m.red, color: .cornerRed, won: m.winner == "red", lost: m.winner == "blue")
            Text("VS").font(.octHeavy(20)).foregroundStyle(Color.ink3).padding(.top, 28)
            corner(m.blue, color: .cornerBlue, won: m.winner == "blue", lost: m.winner == "red")
        }
    }

    private func corner(_ f: Fighter, color: Color, won: Bool, lost: Bool) -> some View {
        VStack(spacing: 6) {
            Headshot(fighter: f, color: won || favorites.contains(f.id) ? .octGold : color, size: 76)
            Text(f.name).font(.headline).foregroundStyle(lost ? Color.ink3 : .white)
                .lineLimit(1).minimumScaleFactor(0.65)
            if let r = f.record { Text(r).font(.footnote.monospacedDigit()).foregroundStyle(Color.ink2) }
        }
        .frame(maxWidth: .infinity)
    }

    private var timeChips: some View {
        HStack(spacing: 8) {
            if let start = event.startAt, start != event.mainCardAt {
                chip("早場 \(TW.time(start))", strong: false)
            }
            if let main = event.mainCardAt {
                chip("主卡 \(event.startAt == main ? TW.time(main) : TW.short(main))", strong: true)
            }
        }
    }

    private func chip(_ s: String, strong: Bool) -> some View {
        Text(s).font(.footnote.weight(strong ? .semibold : .regular).monospacedDigit())
            .foregroundStyle(strong ? .white : Color.ink2)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Color.white.opacity(0.08), in: Capsule())
    }

    @ViewBuilder private var resultLine: some View {
        if let m = event.mainEvent, let w = m.winner {
            let name = w == "red" ? m.red.name : m.blue.name
            VStack(spacing: 4) {
                StatusPill(text: "賽事已結束", kind: .finished)
                Text("\(name) 勝").font(.headline).foregroundStyle(Color.octGold)
                if let s = m.result?.summary, !s.isEmpty { Text(s).font(.footnote).foregroundStyle(Color.ink2) }
            }
        } else {
            StatusPill(text: "賽事已結束", kind: .finished)
        }
    }

    private var background: some View {
        ZStack {
            Color.octCard
            if bannerURL != nil {
                RemoteImage(url: bannerURL, contentMode: .fill) { Color.clear }
                    .blur(radius: 18).opacity(0.35)
            }
            LinearGradient(colors: [Color.octRed.opacity(0.32), Color.octCard.opacity(0.4), Color.octCard],
                           startPoint: .top, endPoint: .bottom)
        }
    }
}

/// 倒數：「5 天 18 時 31 分」；剩 1 小時內改「分／秒」，數字滾動
struct CountdownView: View {
    let target: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let s = max(0, Int(target.timeIntervalSince(ctx.date)))
            Group {
                if s == 0 {
                    Text("主卡開打了").font(.octHeavy(30)).foregroundStyle(.white)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        ForEach(units(s)) { u in
                            VStack(spacing: 0) {
                                Text("\(u.value)").font(.octHeavy(44)).monospacedDigit()
                                    .contentTransition(.numericText(countsDown: true))
                                Text(u.label).font(.caption).foregroundStyle(Color.ink3)
                            }
                            .frame(minWidth: 44)
                        }
                    }
                    .animation(.snappy, value: s / (s < 3600 ? 1 : 60))
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private struct Unit: Identifiable { let value: Int; let label: String; var id: String { label } }

    private func units(_ s: Int) -> [Unit] {
        let d = s / 86_400, h = s % 86_400 / 3600, m = s % 3600 / 60, sec = s % 60
        if s < 3600 { return [Unit(value: m, label: "分"), Unit(value: sec, label: "秒")] }
        if d == 0 { return [Unit(value: h, label: "時"), Unit(value: m, label: "分")] }
        return [Unit(value: d, label: "天"), Unit(value: h, label: "時"), Unit(value: m, label: "分")]
    }
}

/// 「提醒我」：要通知權限，排賽前 1 天、主卡前 30 分、開打提醒
struct RemindButton: View {
    let event: FightEvent
    @State private var scheduled = false
    @State private var denied = false

    var body: some View {
        Button {
            Task {
                guard await NotificationScheduler.shared.requestPermission() else { denied = true; return }
                await NotificationScheduler.shared.scheduleReminders(for: event)
                await check()
            }
        } label: {
            Label(scheduled ? "已開啟提醒" : "提醒我", systemImage: scheduled ? "bell.fill" : "bell")
        }
        .buttonStyle(PillButtonStyle(primary: !scheduled))
        .task { await check() }
        .alert("通知權限沒開", isPresented: $denied) {
            Button("好") {}
        } message: {
            Text("請到「設定 > 通知 > Octagon Alert」開啟。")
        }
    }

    private func check() async {
        let ids = await UNUserNotificationCenter.current().pendingNotificationRequests().map(\.identifier)
        scheduled = ids.contains { $0.hasPrefix("event-\(event.id)-") }
    }
}

// MARK: - 轉播一行

/// 賽前、賽後的轉播列：一行就好，開播時段才換成大縮圖（WatchCard）
struct WatchBar: View {
    let event: FightEvent
    let twitch: TwitchStatus?

    private var finished: Bool { event.status == "post" }

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Text("緯").font(.system(size: 16, weight: .heavy)).foregroundStyle(.white)
                    .frame(width: 36, height: 36).background(Color.twitch, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("緯來體育 Twitch").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    Text(subtitle).font(.footnote).foregroundStyle(Color.ink2).lineLimit(1)
                }
                Spacer(minLength: 4)
                Text(finished ? "回放" : "觀看").font(.footnote.weight(.semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Color.octCard2, in: Capsule())
            }
            .padding(12)
            .background(Color.octCard, in: RoundedRectangle(cornerRadius: Space.rowRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { Videoland.openVideolandApp() } label: { Label("改用緯來電視網 App", systemImage: "arrow.up.forward.app") }
            Button { Videoland.openLive() } label: { Label("開 Twitch 直播頁", systemImage: "play.tv") }
        }
    }

    private var subtitle: String {
        if finished {
            if let v = twitch?.replay(for: event), let c = v.createdAt { return "回放 · \(TW.time(c))" }
            return "到 Twitch 影片頁找回放"
        }
        if let s = event.startAt ?? event.mainCardAt { return "\(TW.time(s)) 開播 · 尚未開播" }
        return "尚未開播"
    }

    private func open() {
        if finished { Videoland.openVideo(twitch?.replay(for: event)) } else { Videoland.openLive() }
    }
}

// MARK: - 比賽時段

/// 正在打的那一場
struct LiveNowCard: View {
    let bout: Bout

    var body: some View {
        NavigationLink(value: bout) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("正在打 · " + bout.metaText).font(.footnote).foregroundStyle(Color.ink2).lineLimit(1)
                    Spacer()
                    StatusPill(text: bout.liveText, kind: .live)
                }
                BoutNames(bout: bout, avatar: 44)
            }
            .padding(Space.cardPad)
            .background(Color.octCard, in: RoundedRectangle(cornerRadius: Space.bigRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Space.bigRadius, style: .continuous).stroke(Color.octRed.opacity(0.7), lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }
}

/// 剛結束的場次，最新的在上面
struct RecentResults: View {
    let event: FightEvent

    var body: some View {
        // order 1 = 主賽（最後打），所以 order 小的比較晚打完
        let done = event.bouts.filter { $0.status == "post" }.sorted { $0.order < $1.order }
        if !done.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "剛結束", trailing: nil)
                ForEach(done.prefix(4)) { b in
                    NavigationLink(value: b) { BoutRow(bout: b) }.buttonStyle(.plain)
                }
            }
            .padding(.top, 8)
        }
    }
}

// MARK: - 戰卡

/// 主卡／副卡／早場分段切換
struct BoutCardSection: View {
    let event: FightEvent
    @State private var selected: String?

    private var current: String {
        if let s = selected, event.segments.contains(where: { $0.key == s }) { return s }
        // 有場次在打就先顯示那一段
        if let live = event.liveBout { return live.segment }
        return event.segments.first?.key ?? "main"
    }

    var body: some View {
        let segs = event.segments
        if !segs.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                if segs.count > 1 {
                    Picker("卡別", selection: Binding(get: { current }, set: { selected = $0 })) {
                        ForEach(segs, id: \.key) { seg in
                            Text("\(SegmentName.text(seg.key)) \(seg.bouts.count)").tag(seg.key)
                        }
                    }
                    .pickerStyle(.segmented)
                } else {
                    SectionHeader(title: "戰卡", trailing: "\(segs[0].bouts.count) 場")
                }
                let bouts = segs.first { $0.key == current }?.bouts ?? []
                if let t = bouts.compactMap(\.scheduledAt).min() {
                    Text("\(SegmentName.text(current)) \(TW.time(t)) 開打")
                        .font(.footnote).foregroundStyle(Color.ink3).padding(.horizontal, 2)
                }
                ForEach(bouts) { b in
                    NavigationLink(value: b) { BoutRow(bout: b) }.buttonStyle(.plain)
                }
            }
        }
    }
}

/// 戰卡一列：量級＋時間／兩位選手＋戰績／勝率條。整列可點進對戰詳情。
struct BoutRow: View {
    let bout: Bout

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if bout.titleFight == true { StatusPill(text: "冠軍戰", kind: .title) }
                Text(bout.metaText).font(.footnote).foregroundStyle(Color.ink3).lineLimit(1)
                Spacer(minLength: 4)
                trailing
            }
            BoutNames(bout: bout, avatar: 36)
            if bout.status == "pre", let o = bout.odds {
                WinProbabilityBar(odds: o)
            }
        }
        .padding(12)
        .background(Color.octCard, in: RoundedRectangle(cornerRadius: Space.rowRadius, style: .continuous))
        .overlay {
            if bout.status == "in" {
                RoundedRectangle(cornerRadius: Space.rowRadius, style: .continuous).stroke(Color.octRed, lineWidth: 1.5)
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder private var trailing: some View {
        if bout.status == "in" {
            StatusPill(text: bout.liveText, kind: .live)
        } else if bout.status == "post" {
            Text(bout.resultShort).font(.footnote.weight(.semibold)).foregroundStyle(Color.octGold).lineLimit(1)
        } else if let t = bout.scheduledAt {
            Text(TW.short(t)).font(.footnote.monospacedDigit()).foregroundStyle(Color.ink3)
        }
    }
}

/// 兩位選手：頭像、名字、戰績；勝方打勾、敗方變灰；收藏的頭像金框
struct BoutNames: View {
    let bout: Bout
    var avatar: CGFloat = 36
    @EnvironmentObject var favorites: FavoritesStore

    var body: some View {
        HStack(spacing: 8) {
            side(bout.red, color: .cornerRed, won: bout.winner == "red", lost: bout.winner == "blue", leading: true)
            Text("vs").font(.footnote).foregroundStyle(Color.ink3)
            side(bout.blue, color: .cornerBlue, won: bout.winner == "blue", lost: bout.winner == "red", leading: false)
        }
    }

    private func side(_ f: Fighter, color: Color, won: Bool, lost: Bool, leading: Bool) -> some View {
        let fav = favorites.contains(f.id)
        let info = VStack(alignment: leading ? .leading : .trailing, spacing: 1) {
            HStack(spacing: 3) {
                if !leading && won { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.octGold).font(.caption) }
                Text(f.name).font(.subheadline.weight(.semibold))
                    .foregroundStyle(lost ? Color.ink3 : .white)
                    .lineLimit(1).minimumScaleFactor(0.7)
                if leading && won { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.octGold).font(.caption) }
            }
            if let r = f.record { Text(r).font(.caption.monospacedDigit()).foregroundStyle(Color.ink3) }
        }
        return HStack(spacing: 8) {
            if leading { Headshot(fighter: f, color: fav ? .octGold : color, size: avatar) }
            info
            if !leading { Headshot(fighter: f, color: fav ? .octGold : color, size: avatar) }
        }
        .frame(maxWidth: .infinity, alignment: leading ? .leading : .trailing)
    }
}

extension Bout {
    /// 「輕量級 · 5 回合」
    var metaText: String {
        [WeightClassName.zh(weightClass), rounds.map { "\($0) 回合" }].compactMap { $0 }.joined(separator: " · ")
    }

    /// 「R2 · 3:12」
    var liveText: String {
        guard let r = round else { return "LIVE" }
        return "R\(r)" + (clock.map { " · \($0)" } ?? "")
    }

    /// 「KO · R1 2:41」「判定」
    var resultShort: String {
        guard let r = result else { return statusText ?? "已結束" }
        var parts: [String] = []
        if let m = r.methodText { parts.append(m) }
        if r.method != "Decision", let rd = r.round { parts.append("R\(rd)" + (r.time.map { " \($0)" } ?? "")) }
        return parts.isEmpty ? (statusText ?? "已結束") : parts.joined(separator: " · ")
    }
}

/// 導覽用：同一場（id）視為同一頁
extension Bout: Hashable {
    static func == (a: Bout, b: Bout) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

// MARK: - 直播小條

/// 比賽進行中，每個分頁底部都浮一條「LIVE 誰打誰 · R2」，點了開 Twitch
struct LiveBarInset: ViewModifier {
    @EnvironmentObject var store: EventStore

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if let ev = store.nextEvent, let b = ev.liveBout {
                Button { Videoland.openLive() } label: {
                    HStack(spacing: 8) {
                        StatusPill(text: "LIVE", kind: .live)
                        Text("\(b.red.name) vs \(b.blue.name)").font(.footnote.weight(.semibold)).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(b.liveText).font(.footnote.monospacedDigit()).foregroundStyle(Color.ink2)
                        Image(systemName: "play.fill").font(.footnote)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14).frame(height: 44)
                    .glassEffect(.regular, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, Space.screen).padding(.bottom, 6)
                .accessibilityLabel("直播中：\(b.red.name) 對 \(b.blue.name)，點一下在 Twitch 觀看")
            }
        }
    }
}

extension View {
    func liveBar() -> some View { modifier(LiveBarInset()) }

    /// 所有分頁共用的導覽目的地：選手、對戰、賽事
    func octDestinations() -> some View {
        self
            .navigationDestination(for: Fighter.self) { FighterView(fighter: $0) }
            .navigationDestination(for: Bout.self) { BoutDetailView(bout: $0) }
            .navigationDestination(for: FightEvent.self) { EventDetailView(event: $0) }
            .navigationDestination(for: SearchIndex.EventEntry.self) { EventLoaderView(entry: $0) }
    }
}
