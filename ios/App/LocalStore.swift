import Foundation

/// 離線資料：最後一份成功下載的 JSON 存在 Application Support/data（系統空間不足時不會被清掉，Caches 會）。
/// 讀取時找不到就退回舊版放在 Caches 的檔案，升級後第一次開 App 也有資料。
enum LocalStore {
    static let dir: URL = {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("data", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        var u = d
        var rv = URLResourceValues()
        rv.isExcludedFromBackup = true
        try? u.setResourceValues(rv)
        return d
    }()

    private static var legacy: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    }

    /// name 可以帶子資料夾，例如 "years/2026.json"
    static func read(_ name: String) -> Data? {
        if let d = try? Data(contentsOf: dir.appendingPathComponent(name)) { return d }
        return try? Data(contentsOf: legacy.appendingPathComponent(name))
    }

    static func write(_ data: Data, _ name: String) {
        let url = dir.appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    /// 下載 JSON（不吃 URLCache），200 才回傳
    static func download(_ url: URL) async -> Data? {
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 20
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}
