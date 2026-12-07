import SwiftUI

/// 選手對比的導覽目的地
struct CompareRoute: Hashable {
    let a: Fighter
    let b: Fighter
}

extension AthleteService {
    /// 快取 6 小時內直接用，否則重抓並存起來；失敗就退回舊快取
    static func loadFresh(_ id: String) async -> FighterProfile? {
        guard !id.isEmpty else { return nil }
        let cached = cached(id)
        if let c = cached, Date().timeIntervalSince(c.fetchedAt) < 6 * 3600 { return c }
        guard let p = try? await load(id, previous: cached) else { return cached }
        save(p)
        return p
    }
}

/// 把戰績字串拆成數字
private enum Parse {
    /// "37-11-0" → (37, 11, 0)
    static func record(_ s: String?) -> (w: Int, l: Int, d: Int)? {
        guard let s else { return nil }
        let n = s.split(separator: "-").compactMap { Int($0.filter(\.isNumber)) }
        guard n.count >= 2 else { return nil }
        return (n[0], n[1], n.count > 2 ? n[2] : 0)
    }
    static func first(_ s: String?) -> Int? {
        s?.split(separator: "-").first.flatMap { Int($0.filter(\.isNumber)) }
    }
    static func cm(height s: String?) -> Double? {
        guard let s else { return nil }
        let n = s.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap { Int($0) }
        guard !n.isEmpty else { return nil }
        return Double(n.count >= 2 ? n[0] * 12 + n[1] : n[0] * 12) * 2.54
    }
    static func cm(inches s: String?) -> Double? {
        guard let s, let v = Double(s.filter { $0.isNumber || $0 == "." }) else { return nil }
        return v * 2.54
    }
}

/// 兩位選手並排比較：戰績、勝率、身高、臂展、年齡、勝法分布、近況。
struct FighterCompareView: View {
    let route: CompareRoute
    @State private var pa: FighterProfile?
    @State private var pb: FighterProfile?
    @State private var loading = true
    @EnvironmentObject var spoiler: SpoilerStore

    private func hides(_ p: FighterProfile?) -> Bool { p?.played.contains { spoiler.isHidden(entry: $0) } ?? false }

    private struct Row: Identifiable {
        let id: String
        let label: String
        let left: String?
        let right: String?
        /// 長條用的數值；nil 就不畫長條
        var lv: Double? = nil
        var rv: Double? = nil
    }

    private var rows: [Row] {
        let a = pa?.bio, b = pb?.bio
        let ra = Parse.record(a?.record ?? route.a.record), rb = Parse.record(b?.record ?? route.b.record)
        func rate(_ r: (w: Int, l: Int, d: Int)?) -> Double? {
            guard let r, r.w + r.l + r.d > 0 else { return nil }
            return Double(r.w) / Double(r.w + r.l + r.d)
        }
        func pct(_ v: Double?) -> String? { v.map { "\(Int(($0 * 100).rounded()))%" } }
        let ka = Parse.first(a?.koRecord), kb = Parse.first(b?.koRecord)
        let sa = Parse.first(a?.subRecord), sb = Parse.first(b?.subRecord)
        func dec(_ r: (w: Int, l: Int, d: Int)?, _ k: Int?, _ s: Int?) -> Int? {
            guard let r, let k, let s else { return nil }
            return max(r.w - k - s, 0)
        }
        let da = dec(ra, ka, sa), db = dec(rb, kb, sb)
        func d(_ i: Int?) -> Double? { i.map(Double.init) }
        return [
            Row(id: "rec", label: "戰績", left: a?.record ?? route.a.record, right: b?.record ?? route.b.record, lv: d(ra?.w), rv: d(rb?.w)),
            Row(id: "rate", label: "勝率", left: pct(rate(ra)), right: pct(rate(rb)), lv: rate(ra), rv: rate(rb)),
            Row(id: "age", label: "年齡", left: a?.age.map { "\($0) 歲" }, right: b?.age.map { "\($0) 歲" }),
            Row(id: "h", label: "身高", left: Units.cm(fromHeight: a?.height), right: Units.cm(fromHeight: b?.height),
                lv: Parse.cm(height: a?.height), rv: Parse.cm(height: b?.height)),
            Row(id: "reach", label: "臂展", left: Units.cm(fromInches: a?.reach), right: Units.cm(fromInches: b?.reach),
                lv: Parse.cm(inches: a?.reach), rv: Parse.cm(inches: b?.reach)),
            Row(id: "ko", label: "KO 勝", left: ka.map(String.init), right: kb.map(String.init), lv: d(ka), rv: d(kb)),
            Row(id: "sub", label: "降服勝", left: sa.map(String.init), right: sb.map(String.init), lv: d(sa), rv: d(sb)),
            Row(id: "dec", label: "判定勝", left: da.map(String.init), right: db.map(String.init), lv: d(da), rv: d(db)),
            Row(id: "stance", label: "架式", left: a?.stance, right: b?.stance),
            Row(id: "style", label: "風格", left: a?.style, right: b?.style),
            Row(id: "country", label: "國家", left: a?.country ?? route.a.country, right: b?.country ?? route.b.country),
        ].filter { $0.left != nil || $0.right != nil }
        .map { r in
            // 防暴雷：戰績類欄位在最近一場揭曉前顯示「?」、不畫長條
            guard ["rec", "rate", "ko", "sub", "dec"].contains(r.id) else { return r }
            let ha = hides(pa), hb = hides(pb)
            guard ha || hb else { return r }
            return Row(id: r.id, label: r.label, left: ha && r.left != nil ? "?" : r.left, right: hb && r.right != nil ? "?" : r.right)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.gap) {
                HStack(alignment: .top) {
                    side(route.a, color: .cornerRed)
                    Text("VS").font(.octHeavy(20)).foregroundStyle(Color.ink3).padding(.top, 30)
                    side(route.b, color: .cornerBlue)
                }
                .octCard()
                if loading && (pa == nil || pb == nil) {
                    ProgressView("載入選手資料…").frame(maxWidth: .infinity).padding(.vertical, 20)
                }
                VStack(spacing: 0) {
                    let list = rows
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, r in
                        line(r)
                        if i < list.count - 1 { Divider().overlay(Color.hairline) }
                    }
                }
                .octCard(radius: Space.rowRadius, padding: 12)
                recent
                Text("資料來源：ESPN。長條較長的一方在該項數據佔優；勝法分布由戰績推算（判定勝＝總勝場 − KO − 降服）。")
                    .font(.caption).foregroundStyle(Color.ink3)
            }
            .padding(.horizontal, Space.screen)
            .padding(.bottom, Space.section)
        }
        .background(Color.octBG.ignoresSafeArea())
        .navigationTitle("選手對比")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: route) {
            pa = AthleteService.cached(route.a.id)
            pb = AthleteService.cached(route.b.id)
            async let x = AthleteService.loadFresh(route.a.id)
            async let y = AthleteService.loadFresh(route.b.id)
            let (nx, ny) = await (x, y)
            if let nx { pa = nx }
            if let ny { pb = ny }
            loading = false
        }
    }

    private func side(_ f: Fighter, color: Color) -> some View {
        NavigationLink(value: f) {
            VStack(spacing: 6) {
                Headshot(fighter: f, color: color, size: 72)
                Text(f.name).font(.headline).foregroundStyle(.white)
                    .lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func line(_ r: Row) -> some View {
        let lead: Int = {
            guard let l = r.lv, let v = r.rv, l != v else { return 0 }
            return l > v ? -1 : 1
        }()
        return VStack(spacing: 6) {
            HStack {
                Text(r.left ?? "—").foregroundStyle(lead == -1 ? Color.octGold : .white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(r.label).font(.caption).foregroundStyle(Color.ink3).frame(width: 64)
                Text(r.right ?? "—").foregroundStyle(lead == 1 ? Color.octGold : .white)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(.subheadline.monospacedDigit())
            .lineLimit(1).minimumScaleFactor(0.7)
            if let l = r.lv, let v = r.rv, l + v > 0 {
                GeometryReader { g in
                    let frac = l / (l + v)
                    HStack(spacing: 2) {
                        Capsule().fill(Color.cornerRed).frame(width: max(g.size.width * frac - 1, 2))
                        Capsule().fill(Color.cornerBlue)
                    }
                }
                .frame(height: 4)
            }
        }
        .padding(.vertical, 10)
    }

    @ViewBuilder private var recent: some View {
        if pa != nil || pb != nil {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "近況")
                VStack(spacing: 0) {
                    HStack {
                        FormDots(profile: pa).frame(maxWidth: .infinity, alignment: .leading)
                        Text("近 5 場").font(.caption).foregroundStyle(Color.ink3).frame(width: 64)
                        FormDots(profile: pb).frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .padding(.vertical, 10)
                    Divider().overlay(Color.hairline)
                    HStack {
                        Text(pa?.streakText ?? "—").frame(maxWidth: .infinity, alignment: .leading)
                        Text("連勝／連敗").font(.caption).foregroundStyle(Color.ink3).frame(width: 64)
                        Text(pb?.streakText ?? "—").frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .font(.subheadline).padding(.vertical, 10)
                    Divider().overlay(Color.hairline)
                    HStack {
                        Text(lastFight(pa)).frame(maxWidth: .infinity, alignment: .leading)
                        Text("上一場").font(.caption).foregroundStyle(Color.ink3).frame(width: 64)
                        Text(lastFight(pb)).frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .font(.footnote).lineLimit(2).padding(.vertical, 10)
                }
                .octCard(radius: Space.rowRadius, padding: 12)
            }
        }
    }

    private func lastFight(_ p: FighterProfile?) -> String {
        guard let f = p?.played.first else { return "—" }
        if spoiler.isHidden(entry: f) { return "結果已隱藏" }
        let o = f.outcome == "W" ? "勝" : f.outcome == "L" ? "敗" : "和"
        return [o, f.methodText, f.opponentName.map { "vs \($0)" }].compactMap { $0 }.joined(separator: " ")
    }
}

/// 從選手頁挑第二位選手（用 search.json 名單）
struct ComparePicker: View {
    let me: Fighter
    let onPick: (Fighter) -> Void
    @EnvironmentObject var search: SearchStore
    @EnvironmentObject var favorites: FavoritesStore
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var results: [Fighter] {
        let q = SearchStore.fold(query.trimmingCharacters(in: .whitespaces))
        if q.isEmpty { return favorites.list.filter { $0.id != me.id }.map(\.fighter) }
        return (search.index?.fighters ?? [])
            .filter { $0.id != me.id && SearchStore.fold($0.name).contains(q) }
            .sorted { $0.fights > $1.fights }
            .prefix(40).map(\.fighter)
    }

    var body: some View {
        NavigationStack {
            List {
                if query.isEmpty { Section("收藏選手") { rowsView } } else { rowsView }
            }
            .listStyle(.plain)
            .searchable(text: $query, prompt: "搜尋要比較的選手")
            .navigationTitle("和 \(me.name) 比較")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
            .task { await search.refresh() }
        }
        .preferredColorScheme(.dark)
    }

    private var rowsView: some View {
        ForEach(results, id: \.id) { f in
            Button {
                onPick(f); dismiss()
            } label: {
                HStack {
                    Headshot(fighter: f, color: .cornerBlue, size: 36)
                    VStack(alignment: .leading) {
                        Text(f.name).foregroundStyle(.white)
                        if let r = f.record { Text(r).font(.caption).foregroundStyle(Color.ink2) }
                    }
                }
            }
        }
    }
}
