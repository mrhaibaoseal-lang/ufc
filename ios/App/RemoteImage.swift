import SwiftUI
import UIKit
import CryptoKit

/// 下載圖片並存到 Caches，離線也看得到；同一網址只抓一次。
actor ImageCache {
    static let shared = ImageCache()
    private let memory = NSCache<NSURL, UIImage>()
    private var failed: Set<URL> = []
    private let dir: URL = {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("images")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    func image(for url: URL) async -> UIImage? {
        if let img = memory.object(forKey: url as NSURL) { return img }
        if failed.contains(url) { return nil }
        let file = dir.appendingPathComponent(Self.key(url))
        if let data = try? Data(contentsOf: file), let img = UIImage(data: data) {
            memory.setObject(img, forKey: url as NSURL)
            return img
        }
        guard let result = try? await URLSession.shared.data(from: url),
              (result.1 as? HTTPURLResponse)?.statusCode == 200,
              let img = UIImage(data: result.0) else {
            failed.insert(url)  // 沒照片（404）就這次不再試
            return nil
        }
        try? result.0.write(to: file, options: .atomic)
        memory.setObject(img, forKey: url as NSURL)
        return img
    }

    private static func key(_ url: URL) -> String {
        SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

struct RemoteImage<Placeholder: View>: View {
    let url: URL?
    var contentMode: ContentMode = .fill
    @ViewBuilder var placeholder: () -> Placeholder
    @State private var image: UIImage?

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
            image = await ImageCache.shared.image(for: url)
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
        RemoteImage(url: fighter.headshotUrl.flatMap(URL.init(string:))) { fallback }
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

    var body: some View {
        if let b = bout {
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
