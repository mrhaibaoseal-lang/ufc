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

/// 賽事頁的「去哪看」卡片
struct WatchCard: View {
    let event: FightEvent
    let twitch: TwitchStatus?

    private var finished: Bool { event.status == "post" }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "tv").foregroundStyle(Color.octGold)
                Text("緯來體育 轉播").font(.headline)
                Spacer()
                if !finished, twitch?.isLiveNow == true {
                    Text("● 直播中").font(.caption.bold()).foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color.octRed).clipShape(Capsule())
                }
            }
            if !finished, twitch?.isLiveNow == true, let t = twitch?.stream?.title, !t.isEmpty {
                Text(t).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }

            if finished {
                let vod = twitch?.replay(for: event)
                Button { Videoland.openVideo(vod) } label: {
                    label(vod == nil ? "到緯來 Twitch 找回放" : "在 Twitch 看回放", icon: "play.rectangle.fill", color: .twitch)
                }
                if let v = vod, let title = v.title {
                    Text(title).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            } else {
                Button { Videoland.openLive() } label: {
                    label("在 Twitch 看緯來", icon: "play.tv.fill", color: .twitch)
                }
            }
            Button { Videoland.openVideolandApp() } label: {
                label("緯來電視網 App", icon: "arrow.up.forward.app", color: Color.white.opacity(0.12))
            }
        }
        .padding()
        .background(Color.octCard)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func label(_ text: String, icon: String, color: Color) -> some View {
        HStack {
            Image(systemName: icon)
            Text(text).bold()
            Spacer()
            Image(systemName: "chevron.right").font(.caption)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(color)
        .clipShape(RoundedRectangle(cornerRadius: 12))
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
