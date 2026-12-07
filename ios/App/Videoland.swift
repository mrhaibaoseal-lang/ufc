import SwiftUI
import UIKit
import UserNotifications

/// 緯來在 Twitch 的直播狀態與影片，由排程（pipeline/build_twitch.py）寫進 data 分支的 twitch.json。
struct TwitchStatus: Codable {
    struct Stream: Codable {
        let title: String?
        let gameName: String?
        let startedAt: Date?
        let viewerCount: Int?
    }
    struct Video: Codable, Identifiable {
        let id: String
        let title: String?
        let type: String?
        let createdAt: Date?
        let duration: String?
        let url: String?
    }

    let generatedAt: Date
    let channel: String
    let live: Bool
    let stream: Stream?
    let videos: [Video]

    /// 排程最多 30 分鐘跑一次；超過 45 分鐘的「直播中」就不信了
    var isLiveNow: Bool { live && Date().timeIntervalSince(generatedAt) < 45 * 60 }

    /// 這場賽事的回放：早場前 3 小時到主卡後 10 小時之間建立的影片，優先直播存檔
    func replay(for event: FightEvent) -> Video? {
        guard let start = event.startAt ?? event.mainCardAt else { return nil }
        let end = (event.mainCardAt ?? start).addingTimeInterval(10 * 3600)
        let inWindow = videos.filter {
            guard let c = $0.createdAt else { return false }
            return c >= start.addingTimeInterval(-3 * 3600) && c <= end
        }
        return inWindow.first { $0.type == "archive" } ?? inWindow.first
    }

    static func decode(_ data: Data) throws -> TwitchStatus {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .custom { d in
            let s = try d.singleValueContainer().decode(String.self)
            if let date = EventsDecoder.parseDate(s) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: d.codingPath, debugDescription: "bad date \(s)"))
        }
        return try dec.decode(TwitchStatus.self, from: data)
    }
}

/// 開緯來的各種入口。Twitch 有裝就用 App 開，沒裝就開網頁。
enum Videoland {
    static let channel = "vlsportofficial1"
    static let twitchDataURL = URL(string: "https://raw.githubusercontent.com/mrhaibaoseal-lang/ufc/data/twitch.json")!

    static var liveAppURL: URL { URL(string: "twitch://stream/\(channel)")! }
    static var liveWebURL: URL { URL(string: "https://www.twitch.tv/\(channel)")! }
    static var videosWebURL: URL { URL(string: "https://www.twitch.tv/\(channel)/videos")! }

    /// 緯來電視網 App（App Store id6756598143）。查不到公開的 URL scheme，
    /// 所以開 App Store 頁面：已安裝時那頁會直接出現「打開」。
    static let videolandAppStoreURL = URL(string: "itms-apps://apps.apple.com/tw/app/id6756598143")!
    static let videolandWebURL = URL(string: "https://sport.videoland.com.tw/")!

    @MainActor static func openLive() { open(app: liveAppURL, web: liveWebURL) }

    @MainActor static func openVideo(_ v: TwitchStatus.Video?) {
        guard let v else { return open(app: nil, web: videosWebURL) }
        let web = v.url.flatMap(URL.init(string:)) ?? URL(string: "https://www.twitch.tv/videos/\(v.id)")!
        open(app: URL(string: "twitch://video/\(v.id)"), web: web)
    }

    @MainActor static func openVideolandApp() {
        UIApplication.shared.open(videolandAppStoreURL) { ok in
            if !ok { UIApplication.shared.open(videolandWebURL) }
        }
    }

    /// 給通知用：userInfo 裡的 openURL 是 twitch://…，失敗就換成網頁版
    @MainActor static func openFromNotification(_ s: String) {
        guard let url = URL(string: s) else { return }
        if url.scheme == "twitch", url.host == "video" {
            let id = url.lastPathComponent
            open(app: url, web: URL(string: "https://www.twitch.tv/videos/\(id)")!)
        } else if url.scheme == "twitch" {
            open(app: url, web: liveWebURL)
        } else {
            UIApplication.shared.open(url)
        }
    }

    @MainActor static func open(app: URL?, web: URL) {
        guard let app else { return UIApplication.shared.open(web) }
        UIApplication.shared.open(app) { ok in
            if !ok { UIApplication.shared.open(web) }
        }
    }
}

/// 不用金鑰判斷緯來有沒有在播：Twitch 的公開預覽圖，沒在播時會轉址到 404_preview 圖。
enum TwitchPreview {
    static func url(_ bust: Bool = true) -> URL {
        // 加分鐘數讓 CDN 每分鐘給新的截圖
        let t = bust ? "?t=\(Int(Date().timeIntervalSince1970 / 60))" : ""
        return URL(string: "https://static-cdn.jtvnw.net/previews-ttv/live_user_\(Videoland.channel)-640x360.jpg\(t)")!
    }

    /// 在播就回傳截圖，沒在播或抓不到回傳 nil
    static func fetch() async -> UIImage? {
        var req = URLRequest(url: url())
        req.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              !(http.url?.absoluteString.contains("404_preview") ?? false),
              let img = UIImage(data: data) else { return nil }
        return img
    }
}

/// 賽事頁的轉播卡：像 YouTube 首頁一樣大縮圖＋標題，點了開 Twitch 直播（賽後開回放）。
struct WatchCard: View {
    let event: FightEvent
    let twitch: TwitchStatus?
    @State private var preview: UIImage?

    private var finished: Bool { event.status == "post" }
    /// 預覽圖抓得到＝真的在播；有金鑰時 twitch.json 也能說在播
    private var isLive: Bool { !finished && (preview != nil || twitch?.isLiveNow == true) }
    /// 賽程上的轉播時段（早場前 15 分～賽事結束）
    private var inWindow: Bool { !finished && event.isInLiveWindow() }
    private var posterURL: URL? { (event.thumbUrl ?? event.posterUrl).flatMap(URL.init(string:)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 10) {
                    thumbnail
                    info
                }
            }
            .buttonStyle(.plain)

            Button { Videoland.openVideolandApp() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.up.forward.app")
                    Text("改用緯來電視網 App")
                }
                .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .task(id: finished) {
            guard !finished else { preview = nil; return }
            while !Task.isCancelled {
                preview = await TwitchPreview.fetch()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    private var thumbnail: some View {
        Color.octCard
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                if let preview {
                    // 直播中：Twitch 即時截圖
                    Image(uiImage: preview).resizable().aspectRatio(contentMode: .fill)
                } else {
                    // 還沒開播／已結束：宣傳圖壓暗當底，上面放專屬畫面
                    ZStack {
                        if posterURL != nil {
                            RemoteImage(url: posterURL, contentMode: .fill) { Color.octCard }
                                .blur(radius: 3)
                        } else {
                            LinearGradient(colors: [Color.twitch.opacity(0.6), Color.octCard],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)
                        }
                        Color.black.opacity(0.62)
                        if finished { replayScreen } else { notStartedScreen }
                    }
                }
            }
            .overlay(alignment: .topLeading) { badge.padding(10) }
            .overlay(alignment: .bottomTrailing) {
                Text(finished ? "回放" : "Twitch")
                    .font(.caption2.bold()).foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(.black.opacity(0.75)).clipShape(RoundedRectangle(cornerRadius: 4))
                    .padding(8)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .stroke(isLive ? Color.octRed : Color.white.opacity(0.08), lineWidth: isLive ? 2 : 1)
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
    }

    /// 尚未開播的專屬畫面：大字「尚未開播」＋開播倒數，和直播截圖一眼分得出來
    private var notStartedScreen: some View {
        let target = event.startAt ?? event.mainCardAt
        return VStack(spacing: 6) {
            Image(systemName: inWindow ? "antenna.radiowaves.left.and.right" : "tv.slash")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
            Text(inWindow ? "等待直播訊號" : "尚未開播")
                .font(.octHeavy(26)).foregroundStyle(.white)
            if let target, !inWindow {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(countdown(to: target, now: ctx.date))
                        .font(.system(size: 22, weight: .heavy, design: .monospaced))
                        .foregroundStyle(Color.octGold)
                }
                Text("\(event.startAt != nil ? "早場" : "主卡") \(TW.time(target)) 開打")
                    .font(.caption).foregroundStyle(.white.opacity(0.75))
            } else if inWindow {
                Text("緯來開播後這裡會出現直播畫面").font(.caption).foregroundStyle(.white.opacity(0.75))
            }
        }
        .padding()
    }

    private var replayScreen: some View {
        VStack(spacing: 6) {
            Image(systemName: "play.circle.fill").font(.system(size: 50)).foregroundStyle(.white.opacity(0.9))
            Text("觀看回放").font(.octHeavy(22)).foregroundStyle(.white)
        }
    }

    private func countdown(to date: Date, now: Date) -> String {
        let s = max(0, Int(date.timeIntervalSince(now)))
        let d = s / 86_400, h = s % 86_400 / 3600, m = s % 3600 / 60, sec = s % 60
        return d > 0 ? String(format: "%d 天 %02d:%02d:%02d", d, h, m, sec) : String(format: "%02d:%02d:%02d", h, m, sec)
    }

    @ViewBuilder private var badge: some View {
        if isLive {
            tag("● 直播中", Color.octRed)
        } else if inWindow {
            tag("轉播時段", Color.octRed.opacity(0.8))
        } else if finished {
            tag("賽事已結束", Color.black.opacity(0.7))
        }
    }

    private func tag(_ text: String, _ color: Color) -> some View {
        Text(text).font(.caption.bold()).foregroundStyle(.white)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(color).clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private var info: some View {
        HStack(alignment: .top, spacing: 10) {
            Text("緯").font(.system(size: 17, weight: .heavy)).foregroundStyle(.white)
                .frame(width: 38, height: 38).background(Color.twitch).clipShape(Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline).foregroundStyle(.white).lineLimit(2)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    private var title: String {
        if finished { return "\(event.title) 回放" }
        if isLive, let t = twitch?.stream?.title, !t.isEmpty { return t }
        return event.title
    }

    private var subtitle: String {
        if finished {
            if let v = twitch?.replay(for: event), let c = v.createdAt { return "緯來體育 · Twitch · \(TW.time(c))" }
            return "緯來體育 · 到 Twitch 影片頁找回放"
        }
        if isLive {
            if let n = twitch?.stream?.viewerCount { return "緯來體育 · 直播中 · \(n) 人觀看" }
            return "緯來體育 · Twitch 直播中"
        }
        if let main = event.mainCardAt { return "緯來體育 · Twitch · 主卡 \(TW.time(main))" }
        return "緯來體育 · Twitch"
    }

    private func open() {
        if finished { Videoland.openVideo(twitch?.replay(for: event)) } else { Videoland.openLive() }
    }
}

extension Color {
    static let twitch = Color(red: 0.57, green: 0.27, blue: 1.0)   // Twitch 紫 #9146FF
}

/// 點通知時打開 Twitch；App 在前景時通知也照樣跳出來。
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let s = response.notification.request.content.userInfo["openURL"] as? String else { return }
        await MainActor.run { Videoland.openFromNotification(s) }
    }
}

// MARK: - 寬鬆解碼：twitch.json 欄位缺漏時當作沒在直播

extension TwitchStatus {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedAt = c.soft(Date.self, .generatedAt) ?? Date(timeIntervalSince1970: 0)
        channel = c.soft(String.self, .channel) ?? Videoland.channel
        live = c.soft(Bool.self, .live) ?? false
        stream = c.soft(Stream.self, .stream)
        videos = c.lossy(Video.self, .videos)
    }
}
