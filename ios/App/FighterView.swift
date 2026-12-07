import SwiftUI

/// 選手頁：大頭照與戰績 → 近況（近 5 場點點、連勝）→ 下一場 → 身材資料 → 完整戰史。右上星星＝收藏。
struct FighterView: View {
    let fighter: Fighter
    @EnvironmentObject var store: EventStore
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var history: HistoryStore
    @State private var profile: FighterProfile?
    @State private var loading = false
    @State private var loadingMore = false
    @State private var errorText: String?

    private var bio: FighterBio? { profile?.bio }
    private var isFavorite: Bool { favorites.contains(fighter.id) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if let p = profile {
                    form(p)
                    nextFight(p)
                    statsGrid
                    history(p)
                } else if loading {
                    ProgressView("載入選手資料…").frame(maxWidth: .infinity).padding(.top, 40)
                }
                if let errorText {
                    Text(errorText).font(.caption).foregroundStyle(Color.octRed)
                }
                if let p = profile {
                    Text("資料來源：ESPN · 更新於 \(TW.time(p.fetchedAt))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding()
        }
        .background(Color.octBG.ignoresSafeArea())
        .navigationTitle(bio?.name ?? fighter.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    favorites.toggle(bio?.fighter ?? fighter)
                } label: {
                    Image(systemName: isFavorite ? "star.fill" : "star")
                        .foregroundStyle(isFavorite ? Color.octGold : .white)
                }
                .accessibilityLabel(isFavorite ? "取消收藏" : "收藏")
            }
        }
        .task(id: fighter.id) { await load() }
        .refreshable { await load(force: true) }
    }

    // MARK: - 區塊

    private var header: some View {
        VStack(spacing: 8) {
            Headshot(fighter: bio?.fighter ?? fighter, color: isFavorite ? .octGold : .octRed, size: 132)
            Text((bio?.name ?? fighter.name).uppercased())
                .font(.octHeavy(30)).foregroundStyle(.white).multilineTextAlignment(.center)
            if let n = bio?.nickname, !n.isEmpty {
                Text("“\(n)”").font(.subheadline.italic()).foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                if let flag = bio?.flagUrl.flatMap(URL.init(string:)) {
                    RemoteImage(url: flag, contentMode: .fit) { Color.clear }.frame(width: 22, height: 16)
                }
                if let c = bio?.country ?? fighter.country { Text(c) }
                if let w = bio?.weightClass { Text("· \(w)") }
            }
            .font(.subheadline).foregroundStyle(.secondary)
            Text(bio?.record ?? fighter.record ?? "—")
                .font(.system(size: 44, weight: .heavy, design: .monospaced)).foregroundStyle(Color.octRed)
            Text("勝-敗-和").font(.caption).foregroundStyle(.secondary)
            if bio?.koRecord != nil || bio?.subRecord != nil {
                HStack(spacing: 16) {
                    if let k = bio?.koRecord { pill("KO/TKO", winsLosses: k) }
                    if let s = bio?.subRecord { pill("降服", winsLosses: s) }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(LinearGradient(colors: [Color.octRed.opacity(0.3), Color.octCard], startPoint: .top, endPoint: .bottom))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func pill(_ title: String, winsLosses: String) -> some View {
        let n = winsLosses.split(separator: "-")
        return VStack(spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(n.count == 2 ? "勝 \(n[0])｜敗 \(n[1])" : winsLosses).font(.caption.bold().monospacedDigit())
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Color.black.opacity(0.3)).clipShape(Capsule())
    }

    /// 近 5 場勝負點點
    @ViewBuilder private func form(_ p: FighterProfile) -> some View {
        let last5 = Array(p.played.prefix(5))
        if !last5.isEmpty {
            section("近況") {
                HStack(spacing: 10) {
                    ForEach(last5) { f in
                        VStack(spacing: 3) {
                            Text(outcomeLetter(f.outcome)).font(.headline.bold()).foregroundStyle(.white)
                                .frame(width: 40, height: 40)
                                .background(outcomeColor(f.outcome)).clipShape(Circle())
                            Text(f.methodShort).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if let s = p.streakText {
                        Text(s).font(.octHeavy(20))
                            .foregroundStyle(s.contains("勝") ? Color.octGold : Color.octRed)
                    }
                }
                Text("由左到右＝最近到較早").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    /// 下一場：先找已公布的戰卡（有台灣時間、卡別），沒有就用 ESPN 戰史裡未打的那場
    @ViewBuilder private func nextFight(_ p: FighterProfile) -> some View {
        if let fb = history.upcomingMerged(with: store.file).upcomingBout(for: fighter.id) {
            section("下一場") {
                VStack(alignment: .leading, spacing: 6) {
                    Text(fb.event.title).font(.headline)
                    NavigationLink(value: fb.opponent) {
                        HStack {
                            Text("vs").foregroundStyle(.secondary)
                            Headshot(fighter: fb.opponent, color: .octBlue, size: 36)
                            Text(fb.opponent.name).font(.headline).foregroundStyle(.white)
                            if let r = fb.opponent.record { Text(r).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }
                    }
                    Text([SegmentName.text(fb.bout.segment), fb.bout.weightClass, fb.bout.rounds.map { "\($0) 回合" }]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                    if let t = fb.bout.scheduledAt ?? fb.event.startAt {
                        Text("\(SegmentName.text(fb.bout.segment))開打 \(TW.time(t))（台灣時間）")
                            .font(.subheadline.bold()).foregroundStyle(Color.octRed)
                    }
                    if isFavorite {
                        Label("已收藏，開打前 15 分鐘會提醒你", systemImage: "bell.fill")
                            .font(.caption).foregroundStyle(Color.octGold)
                    }
                }
            }
        } else if let u = p.upcoming {
            section("下一場") {
                VStack(alignment: .leading, spacing: 4) {
                    if let e = u.eventName { Text(e).font(.headline) }
                    if let o = u.opponentName { Text("vs \(o)").font(.subheadline) }
                    if let d = u.date { Text("\(TW.time(d))（台灣時間）").font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
    }

    @ViewBuilder private var statsGrid: some View {
        if let b = bio {
            let items: [(String, String?)] = [
                ("身高", b.height.map { h in Units.cm(fromHeight: h).map { "\($0)（\(h)）" } ?? h }),
                ("臂展", b.reach.map { r in Units.cm(fromInches: r).map { "\($0)（\(r)）" } ?? r }),
                ("體重", b.weight.map { w in Units.kg(fromLbs: w).map { "\($0)（\(w)）" } ?? w }),
                ("年齡", b.age.map { "\($0) 歲" }),
                ("架式", b.stance),
                ("風格", b.style),
                ("團隊", b.association),
                ("出生", b.dob),
            ]
            let shown: [(String, String)] = items.compactMap { item in item.1.map { (item.0, $0) } }
            if !shown.isEmpty {
                section("選手資料") {
                    LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                              alignment: .leading, spacing: 10) {
                        ForEach(shown, id: \.0) { item in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.0).font(.caption).foregroundStyle(.secondary)
                                Text(item.1).font(.subheadline.bold()).lineLimit(2).minimumScaleFactor(0.8)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func history(_ p: FighterProfile) -> some View {
        if !p.played.isEmpty {
            section("戰史") {
                VStack(spacing: 0) {
                    ForEach(p.played) { f in
                        historyRow(f)
                        Divider().overlay(Color.white.opacity(0.08))
                    }
                    if p.hasMore {
                        Button {
                            Task { await loadMore() }
                        } label: {
                            HStack {
                                if loadingMore { ProgressView() }
                                Text(loadingMore ? "載入中…" : "載入更多戰史（共 \(p.playedFlags.filter { $0 }.count) 場）")
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                        }
                        .disabled(loadingMore)
                    }
                }
            }
        }
    }

    private func historyRow(_ f: FightEntry) -> some View {
        let opp = Fighter(id: f.opponentId ?? "", name: f.opponentName ?? "對手", record: nil, country: nil,
                          headshotUrl: f.opponentId.map(FighterBio.headshot))
        return NavigationLink(value: opp) {
            HStack(alignment: .top, spacing: 10) {
                Text(outcomeLetter(f.outcome)).font(.subheadline.bold()).foregroundStyle(.white)
                    .frame(width: 30, height: 30).background(outcomeColor(f.outcome)).clipShape(Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("vs \(f.opponentName ?? "—")").font(.subheadline.bold()).foregroundStyle(.white)
                    if !f.summary.isEmpty { Text(f.summary).font(.caption).foregroundStyle(Color.octGold) }
                    Text([f.eventName, f.date.map(TW.date)].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if f.opponentId != nil { Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary) }
            }
            .padding(.vertical, 8)
        }
        .disabled(f.opponentId == nil)
    }

    private func section<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.octHeavy(22))
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color.octCard)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func outcomeLetter(_ o: String?) -> String {
        switch o { case "W": return "勝"; case "L": return "敗"; case "NC": return "無"; default: return "和" }
    }

    private func outcomeColor(_ o: String?) -> Color {
        switch o { case "W": return .green.opacity(0.75); case "L": return .octRed; default: return .gray }
    }

    // MARK: - 載入

    private func load(force: Bool = false) async {
        if profile == nil { profile = AthleteService.cached(fighter.id) }
        // 快取 6 小時內就不重抓（下拉可強制更新）
        if !force, let p = profile, Date().timeIntervalSince(p.fetchedAt) < 6 * 3600 { return }
        loading = true
        defer { loading = false }
        do {
            let p = try await AthleteService.load(fighter.id, previous: profile)
            profile = p
            errorText = nil
            AthleteService.save(p)
            favorites.refresh(from: p.bio.fighter)
        } catch {
            errorText = profile == nil ? "載入失敗：\(error.localizedDescription)" : "離線中，顯示上次的資料"
        }
    }

    private func loadMore() async {
        guard let p = profile else { return }
        loadingMore = true
        defer { loadingMore = false }
        let more = await AthleteService.loadMore(p)
        profile = more
        AthleteService.save(more)
    }
}
