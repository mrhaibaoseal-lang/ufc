import SwiftUI
import SafariServices
#if canImport(Translation)
import Translation
#endif

struct NewsItem: Codable, Identifiable, Hashable {
    let id: String
    let source: String
    let sourceName: String
    let title: String
    let summary: String?
    let url: String
    let imageUrl: String?
    let author: String?
    let publishedAt: Date
    let tags: [String]?
    let alsoIn: [String]?
}

struct NewsFile: Codable {
    let generatedAt: Date
    let sources: [String]
    let items: [NewsItem]

    static func decode(_ data: Data) throws -> NewsFile {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try d.decode(NewsFile.self, from: data)
    }
}

/// 新聞：data 分支的 news.json（排程彙整 6 個 MMA 媒體 RSS），離線看上次的。
/// 中文標題用 iPhone 內建翻譯（iOS 18 起，免費，下載語言後離線可用），翻過的存起來不重翻。
@MainActor
final class NewsStore: ObservableObject {
    @Published private(set) var file: NewsFile?
    @Published private(set) var loading = false
    @Published private(set) var offline = false
    @Published private(set) var zh: [String: Translated] = [:]
    private var fetchedAt: Date?

    struct Translated: Codable { var title: String; var summary: String? }

    static let url = URL(string: "https://raw.githubusercontent.com/mrhaibaoseal-lang/ufc/data/news.json")!

    init() {
        if let d = LocalStore.read("news.json"), let f = try? NewsFile.decode(d) { file = f }
        if let d = LocalStore.read("news-zh.json"), let z = try? JSONDecoder().decode([String: Translated].self, from: d) { zh = z }
    }

    func refresh(force: Bool = false) async {
        if !force, let t = fetchedAt, Date().timeIntervalSince(t) < 900 { return }
        guard !loading else { return }
        loading = true
        defer { loading = false }
        guard let data = await LocalStore.download(Self.url), let f = try? NewsFile.decode(data),
              !(f.items.isEmpty && !(file?.items.isEmpty ?? true)) else {   // 空檔不蓋掉舊新聞
            offline = true
            return
        }
        file = f
        offline = false
        fetchedAt = Date()
        LocalStore.write(data, "news.json")
    }

    var untranslated: [NewsItem] { (file?.items ?? []).filter { zh[$0.id] == nil } }

    func saveTranslations(_ new: [String: Translated]) {
        guard !new.isEmpty else { return }
        zh.merge(new) { $1 }
        // 只留目前新聞的翻譯
        let ids = Set(file?.items.map(\.id) ?? [])
        zh = zh.filter { ids.contains($0.key) }
        if let d = try? JSONEncoder().encode(zh) { LocalStore.write(d, "news-zh.json") }
    }
}

/// 新聞裡有沒有提到某位選手：全名，或 4 個字以上的姓（整個字比對）
enum NameMatch {
    static func mentions(_ text: String, name: String) -> Bool {
        let t = " " + text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil) + " "
        let n = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        if t.contains(n) { return true }
        guard let last = n.split(separator: " ").last, last.count >= 4, n.split(separator: " ").count > 1 else { return false }
        return t.range(of: "\\b\(NSRegularExpression.escapedPattern(for: String(last)))\\b", options: .regularExpression) != nil
    }
}

struct NewsView: View {
    @EnvironmentObject var news: NewsStore
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var spoiler: SpoilerStore
    @AppStorage("news.chinese") private var chinese = true
    @AppStorage("news.onlyFavorites") private var onlyFavorites = false
    @AppStorage("news.source") private var source = ""
    @State private var reading: NewsItem?

    private func mentioned(_ item: NewsItem) -> [FavoriteFighter] {
        let text = item.title + " " + (item.summary ?? "")
        return favorites.list.filter { NameMatch.mentions(text, name: $0.name) }
    }

    private var shown: [NewsItem] {
        (news.file?.items ?? []).filter { item in
            (source.isEmpty || item.source == source) && (!onlyFavorites || !mentioned(item).isEmpty)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if news.offline, let f = news.file {
                    OfflineBanner(updatedAt: f.generatedAt, retry: { await news.refresh(force: true) }).listRowBackground(Color.clear)
                }
                Picker("篩選", selection: $onlyFavorites) {
                    Text("全部").tag(false)
                    Text("收藏選手").tag(true)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)

                if news.file == nil {
                    if news.loading {
                        SkeletonList(rows: 6, round: false).listRowBackground(Color.clear)
                    } else {
                        ErrorStateView(title: "還沒有新聞資料", message: "連不上新聞資料，請確認網路後重試",
                                       retry: { await news.refresh(force: true) })
                            .listRowBackground(Color.clear)
                    }
                } else if shown.isEmpty {
                    Text(onlyFavorites ? (favorites.list.isEmpty ? "還沒有收藏選手。在選手頁按右上星星收藏。" : "最近 7 天沒有提到收藏選手的新聞") : "沒有新聞")
                        .foregroundStyle(.secondary)
                }
                ForEach(shown) { item in
                    Button { if spoiler.hides(item) { spoiler.reveal(news: item.id) } else { reading = item } } label: {
                        NewsRow(item: item, zh: chinese ? news.zh[item.id] : nil, fans: mentioned(item))
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.octCard)
                }
                if let f = news.file {
                    Text("來源：\(f.sources.joined(separator: "、"))。更新於 \(TW.time(f.generatedAt))。點標題開原文。")
                        .font(.caption).foregroundStyle(.secondary).listRowBackground(Color.clear)
                }
            }
            .octScreen()
            .navigationTitle("新聞")
            .refreshable { await news.refresh(force: true) }
            .task { await news.refresh() }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Picker("來源", selection: $source) {
                            Text("全部來源").tag("")
                            ForEach(NewsSources.all, id: \.key) { Text($0.name).tag($0.key) }
                        }
                    } label: { Image(systemName: source.isEmpty ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if #available(iOS 18.0, *) {
                        Button { chinese.toggle() } label: {
                            Text(chinese ? "中" : "EN").font(.subheadline.bold())
                                .frame(width: 30, height: 30)
                                .background(chinese ? Color.white.opacity(0.22) : Color.octCard).clipShape(Circle())
                        }
                    }
                }
            }
            .modifier(NewsTranslator(enabled: chinese))
            .sheet(item: $reading) { item in
                if let u = URL(string: item.url) { SafariView(url: u).ignoresSafeArea() }
            }
        }
    }
}

enum NewsSources {
    static let all: [(key: String, name: String)] = [
        ("mmafighting", "MMA Fighting"), ("sherdog", "Sherdog"), ("mmamania", "MMA Mania"),
        ("bloodyelbow", "Bloody Elbow"), ("mmanews", "MMA News"), ("cagesidepress", "Cageside Press"),
    ]
}

struct NewsRow: View {
    let item: NewsItem
    let zh: NewsStore.Translated?
    let fans: [FavoriteFighter]
    @EnvironmentObject var spoiler: SpoilerStore

    var body: some View {
        if spoiler.hides(item) {
            HStack(spacing: 10) {
                Image(systemName: "eye.slash.fill").foregroundStyle(Color.octGold)
                VStack(alignment: .leading, spacing: 2) {
                    Text("可能含賽果的新聞（已隱藏）").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    Text("\(item.sourceName) · 點一下顯示標題").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        } else {
            content
        }
    }

    private var content: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(zh?.title ?? item.title)
                    .font(.headline).foregroundStyle(.white).lineLimit(3)
                if zh != nil {
                    Text(item.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                if let s = zh?.summary ?? item.summary, !s.isEmpty {
                    Text(s).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                HStack(spacing: 6) {
                    Text(item.sourceName).bold()
                    Text("·")
                    Text(item.publishedAt, format: .relative(presentation: .named))
                    if let also = item.alsoIn, !also.isEmpty { Text("· 另見 \(also.count) 家") }
                }
                .font(.caption).foregroundStyle(.secondary)
                if !fans.isEmpty {
                    Label(fans.map(\.name).joined(separator: "、"), systemImage: "star.fill")
                        .font(.caption.bold()).foregroundStyle(Color.octGold).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if let u = item.imageUrl.flatMap(URL.init(string:)) {
                RemoteImage(url: u) { Color.octBG }
                    .frame(width: 92, height: 92)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

struct SafariView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        let vc = SFSafariViewController(url: url)
        vc.preferredControlTintColor = .white
        return vc
    }
    func updateUIViewController(_ vc: SFSafariViewController, context: Context) {}
}

/// iOS 18 起用 Apple 內建翻譯把新標題與摘要翻成繁中；iOS 17 不做事（顯示原文）。
struct NewsTranslator: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.modifier(NewsTranslator18(enabled: enabled))
        } else {
            content
        }
    }
}

@available(iOS 18.0, *)
private struct NewsTranslator18: ViewModifier {
    let enabled: Bool
    @EnvironmentObject var news: NewsStore
    @State private var config: TranslationSession.Configuration?

    private var pendingKey: String { news.untranslated.map(\.id).joined() }

    func body(content: Content) -> some View {
        content
            .translationTask(config) { session in
                let items = news.untranslated
                guard !items.isEmpty else { return }
                var reqs: [TranslationSession.Request] = []
                for i in items {
                    reqs.append(.init(sourceText: i.title, clientIdentifier: "\(i.id)|t"))
                    if let s = i.summary, !s.isEmpty { reqs.append(.init(sourceText: s, clientIdentifier: "\(i.id)|s")) }
                }
                do {
                    var out: [String: NewsStore.Translated] = [:]
                    for try await r in session.translate(batch: reqs) {
                        guard let cid = r.clientIdentifier else { continue }
                        let parts = cid.split(separator: "|")
                        guard parts.count == 2 else { continue }
                        let id = String(parts[0])
                        var t = out[id] ?? NewsStore.Translated(title: "", summary: nil)
                        if parts[1] == "t" { t.title = r.targetText } else { t.summary = r.targetText }
                        out[id] = t
                    }
                    news.saveTranslations(out.filter { !$0.value.title.isEmpty })
                } catch {
                    // 使用者取消下載語言或翻譯失敗：顯示原文
                }
            }
            .onChange(of: enabled, initial: true) { _, _ in trigger() }
            .onChange(of: pendingKey) { _, _ in trigger() }
    }

    private func trigger() {
        guard enabled, !news.untranslated.isEmpty else { return }
        if config == nil {
            config = .init(source: Locale.Language(identifier: "en"), target: Locale.Language(identifier: "zh-Hant-TW"))
        } else {
            config?.invalidate()
        }
    }
}

// MARK: - 寬鬆解碼：單篇文章格式壞掉只略過那篇

extension NewsFile {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedAt = c.soft(Date.self, .generatedAt) ?? Date(timeIntervalSince1970: 0)
        sources = c.soft([String].self, .sources) ?? []
        items = c.lossy(NewsItem.self, .items)
    }
}
