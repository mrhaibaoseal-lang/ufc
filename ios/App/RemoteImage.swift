import SwiftUI
import UIKit
import CryptoKit
import ImageIO

/// 頭像索引：data 分支 headshots.json（pipeline/build_headshots.py 在 Actions 上 HEAD 檢查 ESPN 頭像）。
/// 列在 missing 的選手沒有照片，App 直接顯示縮寫，不發請求。
final class HeadshotIndex: @unchecked Sendable {
    static let shared = HeadshotIndex()
    static let url = URL(string: "https://raw.githubusercontent.com/mrhaibaoseal-lang/ufc/data/headshots.json")!
    private struct File: Decodable { let missing: [String: String] }
    private let lock = NSLock()
    private var missing: Set<String> = []
    private var fetchedAt: Date?

    init() {
        if let d = LocalStore.read("headshots.json"), let f = try? JSONDecoder().decode(File.self, from: d) {
            missing = Set(f.missing.keys)
        }
    }

    func refresh() async {
        if let t = fetchedAt, Date().timeIntervalSince(t) < 3600 { return }
        guard let d = await LocalStore.download(Self.url), let f = try? JSONDecoder().decode(File.self, from: d) else { return }
        lock.lock(); missing = Set(f.missing.keys); fetchedAt = Date(); lock.unlock()
        LocalStore.write(d, "headshots.json")
    }

    /// ESPN 固定路徑 .../players/full/{id}.png 且 id 在 missing 名單
    func isMissing(_ url: URL) -> Bool {
        guard url.host == "a.espncdn.com", url.path.contains("/headshots/mma/players/") else { return false }
        let id = url.deletingPathExtension().lastPathComponent
        lock.lock(); defer { lock.unlock() }
        return missing.contains(id)
    }
}

/// 下載圖片並存到 Caches，離線也看得到；同一網址只抓一次。
/// - 記憶體快取依顯示尺寸用 ImageIO 縮圖，不把原圖整張解碼放著。
/// - 404 的網址記在磁碟（failed.json）7 天，重開 App 也不再重抓。
/// - 磁碟快取超過 150 MB 時，啟動後在背景刪最久沒用的。
actor ImageCache {
    static let shared = ImageCache()
    static let diskLimit = 150 * 1024 * 1024
    private static let failTTL: TimeInterval = 7 * 86400

    private let memory = NSCache<NSString, UIImage>()
    private var failed: [String: Date] = [:]
    private var inflight: [String: Task<UIImage?, Never>] = [:]
    private let dir: URL = {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("images")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()
    private var failedFile: URL { dir.deletingLastPathComponent().appendingPathComponent("image-failed.json") }

    init() {
        memory.totalCostLimit = 64 * 1024 * 1024
        let file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("image-failed.json")
        if let d = try? Data(contentsOf: file), let m = try? JSONDecoder().decode([String: Date].self, from: d) {
            let cutoff = Date().addingTimeInterval(-Self.failTTL)
            failed = m.filter { $0.value > cutoff }
        }
        Task { await self.trimDisk() }
    }

    /// maxPixel：顯示邊長 × 螢幕倍率；nil 表示用原圖（海報、新聞圖）
    func image(for url: URL, maxPixel: CGFloat? = nil) async -> UIImage? {
        let mkey = maxPixel.map { "\(url.absoluteString)#\(Int($0))" } ?? url.absoluteString
        if let img = memory.object(forKey: mkey as NSString) { return img }
        if HeadshotIndex.shared.isMissing(url) { return nil }
        let fkey = url.absoluteString
        if let t = failed[fkey], Date().timeIntervalSince(t) < Self.failTTL { return nil }

        let task: Task<UIImage?, Never>
        if let t = inflight[mkey] { task = t } else {
            task = Task { await self.load(url, maxPixel: maxPixel) }
            inflight[mkey] = task
        }
        let img = await task.value
        inflight[mkey] = nil
        if let img {
            memory.setObject(img, forKey: mkey as NSString, cost: Int(img.size.width * img.size.height * img.scale * img.scale * 4))
        }
        return img
    }

    /// 預抓：只下載到磁碟，不解碼進記憶體
    func prefetch(_ urls: [URL]) async {
        for url in urls where !HeadshotIndex.shared.isMissing(url) {
            let file = dir.appendingPathComponent(Self.key(url))
            if FileManager.default.fileExists(atPath: file.path) { continue }
            if let t = failed[url.absoluteString], Date().timeIntervalSince(t) < Self.failTTL { continue }
            _ = await download(url, to: file)
        }
    }

    private func load(_ url: URL, maxPixel: CGFloat?) async -> UIImage? {
        let file = dir.appendingPathComponent(Self.key(url))
        if !FileManager.default.fileExists(atPath: file.path) {
            guard await download(url, to: file) else { return nil }
        } else {
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
        }
        if let maxPixel, let img = Self.downsample(file, maxPixel: maxPixel) { return img }
        guard let data = try? Data(contentsOf: file), let img = UIImage(data: data) else {
            try? FileManager.default.removeItem(at: file)
            return nil
        }
        return img
    }

    private func download(_ url: URL, to file: URL) async -> Bool {
        guard let (data, resp) = try? await URLSession.shared.data(from: url), let code = (resp as? HTTPURLResponse)?.statusCode else {
            return false  // 網路問題：不記失敗，下次再試
        }
        guard code == 200, UIImage(data: data) != nil else {
            if code == 404 || code == 410 || code == 200 { markFailed(url) }
            return false
        }
        try? data.write(to: file, options: .atomic)
        return true
    }

    private func markFailed(_ url: URL) {
        failed[url.absoluteString] = Date()
        if let d = try? JSONEncoder().encode(failed) { try? d.write(to: failedFile, options: .atomic) }
    }

    nonisolated private static func downsample(_ file: URL, maxPixel: CGFloat) -> UIImage? {
        guard let src = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }

    private func trimDisk() {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else { return }
        var items = files.compactMap { u -> (URL, Int, Date)? in
            guard let v = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) else { return nil }
            return (u, v.fileSize ?? 0, v.contentModificationDate ?? .distantPast)
        }
        var total = items.reduce(0) { $0 + $1.1 }
        guard total > Self.diskLimit else { return }
        items.sort { $0.2 < $1.2 }
        for (u, size, _) in items where total > Self.diskLimit * 8 / 10 {
            try? fm.removeItem(at: u)
            total -= size
        }
    }

    private static func key(_ url: URL) -> String {
        SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

struct RemoteImage<Placeholder: View>: View {
    let url: URL?
    var contentMode: ContentMode = .fill
    /// 顯示邊長（pt），有值就縮圖；nil 用原圖
    var targetSize: CGFloat? = nil
    @ViewBuilder var placeholder: () -> Placeholder
    @State private var image: UIImage?
    @Environment(\.displayScale) private var scale

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            guard let url else { return }
            image = await ImageCache.shared.image(for: url, maxPixel: targetSize.map { $0 * scale })
        }
    }
}

/// 國家名（ESPN 的 flag alt，如 "United States"）轉國旗 emoji；對不到回 nil。
enum CountryFlag {
    private static let table: [String: String] = {
        var t: [String: String] = [:]
        let en = Locale(identifier: "en_US")
        for code in Locale.Region.isoRegions.map(\.identifier) where code.count == 2 {
            if let name = en.localizedString(forRegionCode: code) { t[name.lowercased()] = code }
        }
        let alias = ["usa": "US", "united states of america": "US", "russian federation": "RU", "czech republic": "CZ",
                     "south korea": "KR", "korea": "KR", "england": "GB", "scotland": "GB", "wales": "GB",
                     "northern ireland": "GB", "uk": "GB", "ivory coast": "CI", "cape verde": "CV", "taiwan": "TW"]
        for (k, v) in alias { t[k] = v }
        return t
    }()

    static func emoji(_ country: String?) -> String? {
        guard let c = country?.trimmingCharacters(in: .whitespaces).lowercased(), !c.isEmpty,
              let code = table[c] else { return nil }
        let base: UInt32 = 0x1F1E6 - 65
        let scalars = code.uppercased().unicodeScalars.compactMap { Unicode.Scalar(base + $0.value) }
        guard scalars.count == 2 else { return nil }
        var out = ""
        scalars.forEach { out.unicodeScalars.append($0) }
        return out
    }
}

/// 選手大頭照：圓形。缺圖依序用「縮寫＋國旗」、再用剪影；外框用紅／藍角顏色。
/// dimmed = 賽後敗方，灰階變暗；showFlag 在缺圖時於右下角加國旗徽章。
struct Headshot: View {
    let fighter: Fighter
    let color: Color
    var size: CGFloat = 44
    var dimmed = false
    var showFlag = false

    var body: some View {
        RemoteImage(url: fighter.headshotUrl.flatMap(URL.init(string:)), targetSize: size) { fallback }
            .frame(width: size, height: size, alignment: .top)
            .background(Color.octCard)
            .clipShape(Circle())
            .overlay(Circle().stroke(color, lineWidth: 2))
            .overlay(alignment: .bottomTrailing) {
                if showFlag, let f = CountryFlag.emoji(fighter.country) {
                    Text(f).font(.system(size: size * 0.3))
                        .padding(1).background(Circle().fill(Color.octBG)).offset(x: 2, y: 2)
                }
            }
            .saturation(dimmed ? 0 : 1)
            .opacity(dimmed ? 0.55 : 1)
    }

    @ViewBuilder private var fallback: some View {
        ZStack {
            LinearGradient(colors: [Color.octCard2, Color.octCard], startPoint: .top, endPoint: .bottom)
            if initials.isEmpty {
                Image(systemName: "person.fill").font(.system(size: size * 0.5)).foregroundStyle(Color.ink3)
            } else {
                Text(initials).font(.system(size: size * 0.36, weight: .heavy)).foregroundStyle(Color.ink2)
            }
        }
    }

    private var initials: String {
        fighter.name.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined()
    }
}

/// 賽程列右側：主賽兩位重疊頭像。賽後勝方金框在前、敗方灰階；戰卡未公布顯示「?」。
struct MainEventAvatars: View {
    let bout: Bout?
    let finished: Bool
    var size: CGFloat = 34
    var sideBySide = false
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var spoiler: SpoilerStore

    var body: some View {
        if let raw = bout {
            let b = spoiler.masked(raw)
            let winner = finished ? b.winner : nil
            HStack(spacing: sideBySide ? 6 : -size * 0.3) {
                avatar(b.red, corner: .cornerRed, side: "red", winner: winner)
                if sideBySide {
                    Text("VS").font(.system(size: 10, weight: .heavy)).foregroundStyle(Color.ink3)
                }
                avatar(b.blue, corner: .cornerBlue, side: "blue", winner: winner)
            }
        } else {
            ZStack {
                Circle().fill(Color.octCard2)
                Text("?").font(.system(size: size * 0.45, weight: .heavy)).foregroundStyle(Color.ink3)
            }
            .frame(width: size, height: size)
            .overlay(Circle().stroke(Color.hairline, lineWidth: 2))
        }
    }

    private func avatar(_ f: Fighter, corner: Color, side: String, winner: String?) -> some View {
        let won = winner == side
        let lost = winner != nil && winner != side && winner != "draw"
        let frame: Color = won || favorites.contains(f.id) ? .octGold : corner
        return Headshot(fighter: f, color: frame, size: size, dimmed: lost, showFlag: false)
            .zIndex(won ? 1 : 0)
    }
}
