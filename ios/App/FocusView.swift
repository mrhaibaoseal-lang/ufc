import SwiftUI
import UserNotifications

/// 焦點分頁：只回答「下一場什麼時候、誰打誰、去哪看」。
/// 賽前：賽事卡（頂端海報橫幅）→ 轉播列 → 分段戰卡。比賽時段：直播大縮圖 → 正在打 → 剛結束 → 分段戰卡。
struct EventHomeView: View {
    @EnvironmentObject var store: EventStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.gap) {
                    if store.offline, let f = store.file {
                        OfflineBanner(updatedAt: f.generatedAt, retry: { await store.refresh() }, badData: store.badData)
                    }
                    if let ev = store.nextEvent {
                        EventPage(event: ev)
                    } else if store.loading || (store.file == nil && store.errorText == nil) {
                        FocusSkeleton()
                    } else if let err = store.errorText {
                        ErrorStateView(title: "載入失敗", message: err, retry: { await store.refresh() })
                            .padding(.top, 60)
                    } else {
                        ErrorStateView(title: "目前沒有已公布的賽事", message: "新戰卡公布後會自動出現",
                                       systemImage: "calendar.badge.exclamationmark", retry: { await store.refresh() })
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
                LiveModePanel(event: event)
                RecentResults(event: event)
            } else {
                EventHeroCard(event: event)
                if isNext || event.status == "post" {
                    WatchBar(event: event, twitch: store.twitch)
                }
            }
            EventSpoilerBar(event: event)
            if event.status == "post" { PostEventRecap(event: event) }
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

/// 賽事主卡：頂端海報橫幅（點一下看大圖），下方賽前倒數＋提醒／行事曆，賽後顯示主賽結果。
struct EventHeroCard: View {
    let event: FightEvent
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var spoiler: SpoilerStore
    @State private var showPoster = false

    private var posterURL: URL? { (event.posterUrl ?? event.thumbUrl).flatMap(URL.init(string:)) }
    private var bannerURL: URL? { (event.thumbUrl ?? event.posterUrl).flatMap(URL.init(string:)) }
    private var finished: Bool { event.status == "post" }

    var body: some View {
        VStack(spacing: 0) {
            banner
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
        }
        .frame(maxWidth: .infinity)
        .background(Color.octCard)
        .clipShape(RoundedRectangle(cornerRadius: Space.bigRadius, style: .continuous))
        .sheet(isPresented: $showPoster) { PosterViewer(url: posterURL) }
    }

    /// 頂端 16:9 清楚橫幅：下緣漸層融進卡片，賽事名壓在圖底；有海報時點一下看大圖
    private var banner: some View {
        Color.octCard2
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                if bannerURL != nil {
                    RemoteImage(url: bannerURL, contentMode: .fill) { fallbackBanner }
                } else {
                    fallbackBanner
                }
            }
            .overlay {
                LinearGradient(stops: [.init(color: .clear, location: 0.35),
                                       .init(color: Color.octCard, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                Text(event.title.uppercased())
                    .font(.octHeavy(28)).foregroundStyle(.white)
                    .lineLimit(2).minimumScaleFactor(0.7)
                    .shadow(color: .black.opacity(0.6), radius: 6)
                    .padding(.horizontal, Space.cardPad).padding(.bottom, 4)
            }
            .clipped()
            .contentShape(Rectangle())
            .onTapGesture { if posterURL != nil { showPoster = true } }
            .accessibilityAddTraits(posterURL != nil ? .isButton : [])
            .accessibilityLabel(posterURL != nil ? "\(event.title)，點一下看大圖" : event.title)
    }

    /// 沒海報：主賽兩位頭像左右對切＋紅藍漸層
    private var fallbackBanner: some View {
        ZStack {
            HStack(spacing: 0) {
                Color.cornerRed.opacity(0.45)
                Color.cornerBlue.opacity(0.45)
            }
            if let m = event.mainEvent {
                HStack(spacing: 0) {
                    RemoteImage(url: m.red.headshotUrl.flatMap(URL.init(string:)), contentMode: .fill) { Color.clear }
                        .frame(maxWidth: .infinity).clipped()
                    RemoteImage(url: m.blue.headshotUrl.flatMap(URL.init(string:)), contentMode: .fill) { Color.clear }
                        .frame(maxWidth: .infinity).clipped()
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            if event.mainEvent?.titleFight == true { StatusPill(text: "冠軍戰", kind: .title) }
            if let v = event.venue?.text, !v.isEmpty {
                Text(v).font(.footnote).foregroundStyle(Color.ink2).lineLimit(1)
            }
            Spacer()
        }
    }

    private func faceOff(_ raw: Bout) -> some View {
        let m = spoiler.masked(raw)
        return HStack(alignment: .top) {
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
        if let m = event.mainEvent.map { spoiler.masked($0) }, let w = m.winner {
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
            Text("請到「設定 > 通知 > UFC FightCard」開啟。")
        }
    }

    private func check() async {
        let ids = await UNUserNotificationCenter.current().pendingNotificationRequests().map(\.identifier)
        scheduled = ids.contains { $0.hasPrefix("event-\(event.id)-") }
    }
}

// MARK: - 轉播一行

/// 賽前、賽後的轉播列：YouTube 側欄式（左小縮圖、右標題），開播時段才換成大縮圖（WatchCard）
struct WatchBar: View {
    let event: FightEvent
    let twitch: TwitchStatus?

    private var finished: Bool { event.status == "post" }
    private var target: Date? { event.startAt ?? event.mainCardAt }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button(action: open) { thumb }.buttonStyle(.plain)
            Button(action: open) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(finished ? "\(event.title) 回放" : event.title)
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(2)
                    Text("緯來體育 · Twitch").font(.footnote).foregroundStyle(Color.ink2).lineLimit(1)
                    Text(subtitle).font(.footnote).foregroundStyle(Color.ink3).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Menu {
                Button { Videoland.openVideolandApp() } label: { Label("改用緯來電視網 App", systemImage: "arrow.up.forward.app") }
                Button { Videoland.openLive() } label: { Label("開 Twitch 直播頁", systemImage: "play.tv") }
            } label: {
                Image(systemName: "ellipsis").font(.subheadline.weight(.bold)).foregroundStyle(Color.ink2)
                    .frame(width: 32, height: 32).contentShape(Rectangle())
            }
            .accessibilityLabel("更多")
        }
        .padding(10)
        .background(Color.octCard, in: RoundedRectangle(cornerRadius: Space.rowRadius, style: .continuous))
    }

    /// 小縮圖：紫色緯來底，不用海報（避免跟頂端橫幅重複）
    private var thumb: some View {
        ZStack {
            LinearGradient(colors: [Color.twitch.opacity(0.85), Color.twitch.opacity(0.35), Color.octCard2],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            if finished {
                Image(systemName: "play.circle.fill").font(.system(size: 28)).foregroundStyle(.white.opacity(0.92))
            } else {
                VStack(spacing: 2) {
                    Text("尚未開播").font(.caption.weight(.heavy)).foregroundStyle(.white)
                    if let target {
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            Text(short(to: target, now: ctx.date))
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(Color.octGold)
                        }
                    }
                }
            }
        }
        .frame(width: 116, height: 65)
        .overlay(alignment: .bottomTrailing) {
            Text(finished ? "回放" : "Twitch").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                .padding(.horizontal, 5).padding(.vertical, 2)
                .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 3)).padding(4)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func short(to date: Date, now: Date) -> String {
        let s = max(0, Int(date.timeIntervalSince(now)))
        let d = s / 86_400, h = s % 86_400 / 3600, m = s % 3600 / 60, sec = s % 60
        if d > 0 { return "\(d) 天 \(h) 時" }
        return String(format: "%02d:%02d:%02d", h, m, sec)
    }

    private var subtitle: String {
        if finished {
            if let v = twitch?.replay(for: event), let c = v.createdAt { return "回放 · \(TW.time(c))" }
            return "到 Twitch 影片頁找回放"
        }
        if let t = target { return "\(TW.time(t)) 開播" }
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
                PredictEntry(event: event)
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
    let raw: Bout
    @AppStorage("showOdds") private var showOdds = true
    @EnvironmentObject var spoiler: SpoilerStore

    init(bout: Bout) { raw = bout }
    private var bout: Bout { spoiler.masked(raw) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if bout.titleFight == true { StatusPill(text: "冠軍戰", kind: .title) }
                Text(bout.metaText).font(.footnote).foregroundStyle(Color.ink3).lineLimit(1)
                Spacer(minLength: 4)
                PickBadge(bout: bout)
                trailing
            }
            BoutNames(bout: bout, avatar: 36)
            if showOdds, bout.status == "pre", let o = bout.odds {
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
            if spoiler.isHidden(raw) {
                RevealChip(boutId: raw.id)
            } else {
                Text(bout.resultShort).font(.footnote.weight(.semibold)).foregroundStyle(Color.octGold).lineLimit(1)
            }
        } else if let t = bout.scheduledAt {
            Text(TW.short(t)).font(.footnote.monospacedDigit()).foregroundStyle(Color.ink3)
            BoutStarButton(bout: bout)
        }
    }
}

/// 兩位選手：頭像、名字、戰績；勝方打勾、敗方變灰；收藏的頭像金框
struct BoutNames: View {
    let raw: Bout
    var avatar: CGFloat = 36
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var spoiler: SpoilerStore

    init(bout: Bout, avatar: CGFloat = 36) { raw = bout; self.avatar = avatar }
    private var bout: Bout { spoiler.masked(raw) }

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
            if leading { Headshot(fighter: f, color: fav ? .octGold : color, size: avatar, showFlag: true) }
            info
            if !leading { Headshot(fighter: f, color: fav ? .octGold : color, size: avatar, showFlag: true) }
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
            .navigationDestination(for: PredictCardRoute.self) { PredictCardView(event: $0.event) }
            .navigationDestination(for: PicksRoute.self) { _ in PicksHistoryView() }
            .navigationDestination(for: CompareRoute.self) { FighterCompareView(route: $0) }
    }
}
