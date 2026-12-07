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

/// 選手大頭照：圓形，缺圖時顯示姓名縮寫，外框用紅／藍角顏色。
struct Headshot: View {
    let fighter: Fighter
    let color: Color
    var size: CGFloat = 44

    var body: some View {
        RemoteImage(url: fighter.headshotUrl.flatMap(URL.init(string:))) {
            ZStack {
                Color.octCard
                Text(initials).font(.system(size: size * 0.36, weight: .heavy)).foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size, alignment: .top)
        .background(Color.octCard)
        .clipShape(Circle())
        .overlay(Circle().stroke(color, lineWidth: 2))
    }

    private var initials: String {
        fighter.name.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined()
    }
}
