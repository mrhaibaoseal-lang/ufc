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
    @AppStorage("news.chinese") private var chinese = true
    @State private var reading: NewsItem?

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("相關新聞").font(.footnote.weight(.semibold)).foregroundStyle(Color.ink2)
                ForEach(items) { item in
                    Button { reading = item } label: {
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

private func highlightLink(_ title: String, query: String) -> some View {
    Group {
        if let u = Highlights.url(query) {
            Link(destination: u) {
                HStack {
                    Image(systemName: "play.rectangle.fill").foregroundStyle(Color.octRed)
                    Text(title)
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(Color.ink3)
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                .padding(12)
                .background(Color.octCard2, in: RoundedRectangle(cornerRadius: Space.rowRadius, style: .continuous))
            }
        }
    }
}

/// 對戰詳情：已結束場次的賽後重點
struct PostFightCard: View {
    let bout: Bout
    let event: FightEvent?
    @EnvironmentObject var news: NewsStore

    private var winnerName: String? {
        switch bout.winner { case "red": return bout.red.name; case "blue": return bout.blue.name; default: return nil }
    }

    private var methodText: String {
        bout.result?.methodText ?? bout.statusText ?? "已結束"
    }

    private var roundText: String? {
        guard let r = bout.result?.round ?? bout.round else { return nil }
        return "第 \(r) 回合" + (bout.rounds.map { "／共 \($0) 回合" } ?? "")
    }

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
            .prefix(4).map(\.0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "賽後重點")
            VStack(alignment: .leading, spacing: 12) {
                if let w = winnerName {
                    HStack(spacing: 6) {
                        Image(systemName: "trophy.fill").foregroundStyle(Color.octGold)
                        Text("\(w) 勝").font(.headline).foregroundStyle(Color.octGold)
                    }
                } else {
                    Text(methodText).font(.headline)
                }
                HStack(spacing: 0) {
                    stat("勝法", methodText)
                    stat("回合", roundText ?? "—")
                    stat("時間", timeText ?? "—")
                }
                if let r = bout.result, r.method == "Decision", let s = r.scores, !s.isEmpty {
                    Text("裁判分數 " + (r.summary.components(separatedBy: " · ").last ?? ""))
                        .font(.footnote.monospacedDigit()).foregroundStyle(Color.ink2)
                }
                highlightLink("找精華：\(bout.red.name) vs \(bout.blue.name)",
                              query: "UFC \(bout.red.name) vs \(bout.blue.name) highlights")
                RelatedNews(items: related)
            }
            .octCard(radius: Space.rowRadius, padding: 12)
        }
        .task { await news.refresh() }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(spacing: 3) {
            Text(value).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.7)
            Text(label).font(.caption).foregroundStyle(Color.ink3)
        }
        .frame(maxWidth: .infinity)
    }
}

/// 賽事頁：已結束賽事的整場回顧
struct PostEventRecap: View {
    let event: FightEvent
    @EnvironmentObject var news: NewsStore

    private var done: [Bout] { event.bouts.filter { $0.status == "post" } }

    private func count(_ method: String) -> Int { done.filter { $0.result?.method == method }.count }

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
            .prefix(4).map { $0 }
    }

    var body: some View {
        if !done.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "賽後重點")
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 0) {
                        tile("\(done.count)", "已結束場次")
                        tile("\(count("KO/TKO"))", "KO/TKO")
                        tile("\(count("Submission"))", "降服")
                        tile("\(count("Decision"))", "判定")
                    }
                    if let m = event.mainEvent, m.status == "post", let w = m.winner {
                        let name = w == "red" ? m.red.name : m.blue.name
                        NavigationLink(value: m) {
                            HStack {
                                Image(systemName: "trophy.fill").foregroundStyle(Color.octGold)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("主賽：\(name) 勝").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                    if let s = m.result?.summary, !s.isEmpty {
                                        Text(s).font(.caption).foregroundStyle(Color.ink2)
                                    }
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.ink3)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    highlightLink("找精華：\(event.title)", query: "\(event.title) highlights")
                    RelatedNews(items: related)
                }
                .octCard(radius: Space.rowRadius, padding: 12)
            }
            .padding(.top, 8)
            .task { await news.refresh() }
        }
    }

    private func tile(_ n: String, _ label: String) -> some View {
        VStack(spacing: 3) {
            Text(n).font(.octHeavy(22)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(Color.ink3)
        }
        .frame(maxWidth: .infinity)
    }
}
