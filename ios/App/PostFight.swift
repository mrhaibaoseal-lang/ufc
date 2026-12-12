import SwiftUI

/// 賽後重點：結果摘要、相關新聞、精華搜尋連結。
enum Highlights {
    /// 用 YouTube 搜尋，不需要任何金鑰
    static func url(_ query: String) -> URL? {
        var c = URLComponents(string: "https://www.youtube.com/results")
        c?.queryItems = [URLQueryItem(name: "search_query", value: query)]
        return c?.url
    }
}

private struct RelatedNews: View {
    let items: [NewsItem]
    @EnvironmentObject var news: NewsStore
    @EnvironmentObject var spoiler: SpoilerStore
    @AppStorage("news.chinese") private var chinese = true
    @State private var reading: NewsItem?

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("相關新聞").font(.footnote.weight(.semibold)).foregroundStyle(Color.ink2)
                ForEach(items) { item in
                    Button { if spoiler.hides(item) { spoiler.reveal(news: item.id) } else { reading = item } } label: {
                        NewsRow(item: item, zh: chinese ? news.zh[item.id] : nil, fans: [])
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(Color.hairline)
                }
            }
            .sheet(item: $reading) { item in
                if let u = URL(string: item.url) { SafariView(url: u).ignoresSafeArea() }
            }
        }
    }
}

/// 勝法對應的顏色與圖示（賽後重點共用）
enum FinishStyle {
    static func color(_ method: String?) -> Color {
        switch method {
        case "KO/TKO": return .octRed
        case "Submission": return .cornerBlue
        case "Decision": return .octGold
        default: return .ink2
        }
    }
    static func icon(_ method: String?) -> String {
        switch method {
        case "KO/TKO": return "bolt.fill"
        case "Submission": return "lock.fill"
        case "Decision": return "scalemass.fill"
        case "Draw": return "equal"
        default: return "flag.checkered"
        }
    }
    /// "4:58" → 秒數
    static func seconds(_ t: String?) -> Int? {
        guard let t else { return nil }
        let p = t.split(separator: ":").compactMap { Int($0) }
        return p.count == 2 ? p[0] * 60 + p[1] : nil
    }
}

private func highlightLink(_ title: String, query: String) -> some View {
    Group {
        if let u = Highlights.url(query) {
            Link(destination: u) {
                HStack(spacing: 10) {
                    Image(systemName: "play.fill").font(.footnote.bold())
                        .frame(width: 32, height: 32).background(Color.octRed, in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text("看精華").font(.subheadline.weight(.bold))
                        Text(title).font(.caption).foregroundStyle(Color.ink2).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.caption.bold()).foregroundStyle(Color.ink3)
                }
                .foregroundStyle(.white)
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: Space.rowRadius, style: .continuous)
                        .fill(LinearGradient(colors: [Color.octRed.opacity(0.28), Color.octCard2], startPoint: .leading, endPoint: .trailing))
                )
            }
        }
    }
}

/// 對戰詳情：已結束場次的賽後重點（勝者、怎麼贏、回合時間軸、裁判計分卡、精華、新聞）
struct PostFightCard: View {
    let bout: Bout
    let event: FightEvent?
    @EnvironmentObject var news: NewsStore

    private var winner: Fighter? {
        switch bout.winner { case "red": return bout.red; case "blue": return bout.blue; default: return nil }
    }

    private var method: String? { bout.result?.method }
    private var methodText: String { bout.result?.methodText ?? bout.statusText ?? "已結束" }
    private var endRound: Int? { bout.result?.round ?? bout.round }
    private var timeText: String? { bout.result?.time ?? bout.clock }

    private var related: [NewsItem] {
        let since = (bout.scheduledAt ?? Date()).addingTimeInterval(-86400)
        return (news.file?.items ?? [])
            .filter { $0.publishedAt >= since }
            .map { item -> (NewsItem, Int) in
                let t = item.title + " " + (item.summary ?? "")
                let n = (NameMatch.mentions(t, name: bout.red.name) ? 1 : 0) + (NameMatch.mentions(t, name: bout.blue.name) ? 1 : 0)
                return (item, n)
            }
            .filter { $0.1 > 0 }
            .sorted { ($0.1, $0.0.publishedAt) > ($1.1, $1.0.publishedAt) }
            .prefix(3).map(\.0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "賽後重點")
            VStack(alignment: .leading, spacing: 16) {
                winnerBanner
                if let n = bout.rounds, n > 0 { RoundTimeline(rounds: n, endRound: method == "Decision" ? n : endRound, method: method, time: timeText) }
                if method == "Decision", let s = bout.result?.scores, !s.isEmpty { scorecards(s) }
                Divider().overlay(Color.hairline)
                highlightLink("\(bout.red.name) vs \(bout.blue.name)",
                              query: "UFC \(bout.red.name) vs \(bout.blue.name) highlights")
                RelatedNews(items: related)
            }
            .octCard()
        }
        .task { await news.refresh() }
    }

    private var winnerBanner: some View {
        let c = FinishStyle.color(method)
        return HStack(spacing: 14) {
            if let w = winner {
                Headshot(fighter: w, color: .octGold, size: 60, showFlag: true)
                    .overlay(alignment: .top) {
                        Image(systemName: "crown.fill").font(.caption).foregroundStyle(Color.octGold).offset(y: -12)
                    }
            } else {
                Image(systemName: FinishStyle.icon(method)).font(.title2).foregroundStyle(Color.ink2)
                    .frame(width: 60, height: 60).background(Color.octCard2, in: Circle())
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(winner == nil ? "沒有勝方" : "WINNER")
                    .font(.system(size: 10, weight: .heavy).width(.condensed)).tracking(1.4)
                    .foregroundStyle(winner == nil ? Color.ink3 : Color.octGold)
                Text(winner?.name ?? methodText).font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
                HStack(spacing: 6) {
                    Label(methodText, systemImage: FinishStyle.icon(method))
                        .font(.caption.weight(.heavy)).foregroundStyle(method == "Decision" ? Color.black : Color.white)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(c, in: Capsule())
                    if method != "Decision", let r = endRound {
                        Text("R\(r)" + (timeText.map { " · \($0)" } ?? ""))
                            .font(.caption.bold().monospacedDigit()).foregroundStyle(Color.ink2)
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    /// 三位裁判的計分卡：大的分數用勝方顏色
    private func scorecards(_ scores: [String]) -> some View {
        HStack(spacing: 8) {
            ForEach(Array(scores.prefix(3).enumerated()), id: \.offset) { i, sc in
                let n = sc.split(separator: "-").compactMap { Int($0) }
                VStack(spacing: 4) {
                    Text("裁判 \(i + 1)").font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.ink3)
                    if n.count == 2 {
                        HStack(spacing: 4) {
                            Text("\(n[0])").foregroundStyle(n[0] >= n[1] ? Color.cornerRed : Color.ink3)
                            Text("–").foregroundStyle(Color.ink3)
                            Text("\(n[1])").foregroundStyle(n[1] >= n[0] ? Color.cornerBlue : Color.ink3)
                        }
                        .font(.octHeavy(22).monospacedDigit())
                    } else {
                        Text(sc).font(.footnote.monospacedDigit())
                    }
                }
                .frame(maxWidth: .infinity).padding(.vertical, 10)
                .background(Color.octCard2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("裁判計分 紅方對藍方 " + scores.joined(separator: "、"))
    }
}

/// 回合時間軸：打過的回合亮起，結束那回合用勝法顏色並標時間
struct RoundTimeline: View {
    let rounds: Int
    let endRound: Int?
    let method: String?
    let time: String?

    var body: some View {
        let c = FinishStyle.color(method)
        HStack(spacing: 0) {
            ForEach(1...rounds, id: \.self) { r in
                let fought = endRound.map { r <= $0 } ?? false
                let end = r == endRound
                if r > 1 {
                    Rectangle().fill(fought ? c.opacity(0.6) : Color.white.opacity(0.1)).frame(height: 2)
                }
                VStack(spacing: 3) {
                    ZStack {
                        Octagon().fill(end ? c : (fought ? Color.octCard2 : Color.octBG))
                        Octagon().stroke(fought ? c.opacity(0.7) : Color.white.opacity(0.12), lineWidth: 1).padding(0.5)
                        Text("R\(r)").font(.octHeavy(14)).foregroundStyle(end && method == "Decision" ? .black : (fought ? .white : Color.ink3))
                    }
                    .frame(width: 36, height: 36)
                    Text(end ? (method == "Decision" ? "打滿" : (time ?? "結束")) : " ")
                        .font(.caption2.bold().monospacedDigit()).foregroundStyle(c)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(endRound.map { "第 \($0) 回合結束" + (time.map { "，\($0)" } ?? "") } ?? "回合")
    }
}

/// 賽事頁：已結束賽事的整場回顧
struct PostEventRecap: View {
    let event: FightEvent
    @EnvironmentObject var news: NewsStore
    @EnvironmentObject var spoiler: SpoilerStore

    private var done: [Bout] { event.bouts.filter { $0.status == "post" } }

    private func count(_ method: String) -> Int { done.filter { $0.result?.method == method }.count }

    /// 最快終結：KO／降服裡回合最早、時間最短
    private var fastest: Bout? {
        done.filter { ["KO/TKO", "Submission"].contains($0.result?.method ?? "") }
            .min { a, b in
                let ka = ((a.result?.round ?? 9) * 1000) + (FinishStyle.seconds(a.result?.time) ?? 999)
                let kb = ((b.result?.round ?? 9) * 1000) + (FinishStyle.seconds(b.result?.time) ?? 999)
                return ka < kb
            }
    }

    private var related: [NewsItem] {
        let anchor = event.mainCardAt ?? event.startAt ?? Date()
        let since = anchor.addingTimeInterval(-2 * 86400)
        let names = event.bouts.prefix(2).flatMap { [$0.red.name, $0.blue.name] }
        return (news.file?.items ?? [])
            .filter { $0.publishedAt >= since }
            .filter { item in
                let t = item.title + " " + (item.summary ?? "")
                return names.contains { NameMatch.mentions(t, name: $0) }
            }
            .prefix(3).map { $0 }
    }

    var body: some View {
        // 防暴雷：還有任何一場沒揭曉，整張回顧（統計、最快終結、主賽結果）都先收起來，免得從統計推出結果
        if spoiler.hiddenCount(in: event) > 0 {
            EmptyView()
        } else if !done.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "賽後重點", trailing: "\(done.count) 場已結束")
                VStack(alignment: .leading, spacing: 16) {
                    if let m = event.mainEvent, m.status == "post" { mainEventCard(m) }
                    methodBar
                    if let f = fastest { fastestRow(f) }
                    Divider().overlay(Color.hairline)
                    highlightLink(event.title, query: "\(event.title) highlights")
                    RelatedNews(items: related)
                }
                .octCard()
            }
            .padding(.top, 8)
            .task { await news.refresh() }
        }
    }

    /// 主賽結果：勝方金框、敗方灰掉
    private func mainEventCard(_ m: Bout) -> some View {
        NavigationLink(value: m) {
            VStack(spacing: 10) {
                Text("MAIN EVENT").font(.system(size: 10, weight: .heavy).width(.condensed)).tracking(1.4).foregroundStyle(Color.ink3)
                HStack(spacing: 10) {
                    side(m.red, won: m.winner == "red", lost: m.winner == "blue", color: .cornerRed)
                    VStack(spacing: 4) {
                        Image(systemName: FinishStyle.icon(m.result?.method)).font(.headline)
                            .foregroundStyle(FinishStyle.color(m.result?.method))
                        Text(m.resultShort).font(.caption2.bold().monospacedDigit()).foregroundStyle(Color.ink2)
                            .multilineTextAlignment(.center).lineLimit(2)
                    }
                    .frame(width: 76)
                    side(m.blue, won: m.winner == "blue", lost: m.winner == "red", color: .cornerBlue)
                }
            }
            .padding(.vertical, 12).padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: Space.rowRadius, style: .continuous)
                    .fill(LinearGradient(colors: [Color.cornerRed.opacity(0.16), Color.octCard2, Color.cornerBlue.opacity(0.16)],
                                         startPoint: .leading, endPoint: .trailing))
            )
        }
        .buttonStyle(PressScaleStyle())
    }

    private func side(_ f: Fighter, won: Bool, lost: Bool, color: Color) -> some View {
        VStack(spacing: 5) {
            Headshot(fighter: f, color: won ? .octGold : color, size: 54, dimmed: lost)
                .overlay(alignment: .top) {
                    if won { Image(systemName: "crown.fill").font(.caption2).foregroundStyle(Color.octGold).offset(y: -10) }
                }
            Text(f.name).font(.footnote.weight(.semibold)).foregroundStyle(lost ? Color.ink3 : .white)
                .lineLimit(1).minimumScaleFactor(0.7)
            if won { Text("勝").font(.caption2.weight(.heavy)).foregroundStyle(Color.octGold) }
        }
        .frame(maxWidth: .infinity)
    }

    /// 勝法分布：一條堆疊長條＋圖例
    private var methodBar: some View {
        let parts: [(String, String, Int)] = [
            ("KO/TKO", "KO/TKO", count("KO/TKO")),
            ("Submission", "降服", count("Submission")),
            ("Decision", "判定", count("Decision")),
        ]
        let other = done.count - parts.reduce(0) { $0 + $1.2 }
        let total = max(1, done.count)
        return VStack(alignment: .leading, spacing: 8) {
            Text("怎麼結束的").font(.footnote.weight(.semibold)).foregroundStyle(Color.ink2)
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(parts.indices, id: \.self) { i in
                        let p = parts[i]
                        if p.2 > 0 {
                            Rectangle().fill(FinishStyle.color(p.0))
                                .frame(width: max(4, geo.size.width * CGFloat(p.2) / CGFloat(total) - 2))
                        }
                    }
                    if other > 0 { Rectangle().fill(Color.ink3) }
                }
                .clipShape(Capsule())
            }
            .frame(height: 10)
            HStack(spacing: 14) {
                ForEach(parts.indices, id: \.self) { i in legend(FinishStyle.color(parts[i].0), parts[i].1, parts[i].2) }
                if other > 0 { legend(.ink3, "其他", other) }
                Spacer(minLength: 0)
            }
        }
    }

    private func legend(_ c: Color, _ label: String, _ n: Int) -> some View {
        HStack(spacing: 4) {
            Circle().fill(c).frame(width: 8, height: 8)
            Text(label).foregroundStyle(Color.ink2)
            Text("\(n)").font(.footnote.weight(.heavy).monospacedDigit())
        }
        .font(.caption)
    }

    private func fastestRow(_ b: Bout) -> some View {
        let w = b.winner == "red" ? b.red : (b.winner == "blue" ? b.blue : nil)
        return NavigationLink(value: b) {
            HStack(spacing: 10) {
                Image(systemName: "stopwatch.fill").foregroundStyle(Color.octRed)
                    .frame(width: 32, height: 32).background(Color.octRed.opacity(0.15), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text("最快終結").font(.caption).foregroundStyle(Color.ink3)
                    Text((w?.name ?? "") + " · " + b.resultShort).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.ink3)
            }
        }
        .buttonStyle(.plain)
    }
}
