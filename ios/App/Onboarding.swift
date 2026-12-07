import SwiftUI

enum Onboarding {
    static let key = "onboardingDone.v1"
}

/// 首次啟動導覽：幾頁介紹主要功能，最後一頁引導開通知。「我的」頁可重看。
struct OnboardingView: View {
    @Binding var done: Bool
    @EnvironmentObject var store: EventStore
    @EnvironmentObject var history: HistoryStore
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var favBouts: FavoriteBoutsStore
    @State private var page = 0
    @State private var denied = false

    private struct Page { let icon: String; let title: String; let text: String }
    private let pages: [Page] = [
        .init(icon: "flame.fill", title: "UFC 賽事一手掌握",
              text: "焦點頁顯示下一場賽事的海報、倒數、完整戰卡與賠率，時間一律是台灣時間。"),
        .init(icon: "dot.radiowaves.left.and.right", title: "即時戰況與轉播",
              text: "比賽時段每分鐘更新場次、回合與結果，還能一鍵跳到緯來體育 Twitch 轉播，鎖定畫面也有即時動態。"),
        .init(icon: "star.fill", title: "收藏選手與場次",
              text: "收藏喜歡的選手或單場，開打前會提醒你；排名升降、相關新聞也會幫你留意。"),
        .init(icon: "trophy.fill", title: "籠邊預言家",
              text: "賽前猜每場勝負，賽後自動對答案，累積連勝與成就徽章。"),
    ]

    var body: some View {
        ZStack {
            Color.octBG.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    if page < pages.count {
                        Button("略過") { finish() }.foregroundStyle(Color.ink2)
                    }
                }
                .frame(height: 44).padding(.horizontal)

                TabView(selection: $page) {
                    ForEach(pages.indices, id: \.self) { i in
                        pageView(pages[i].icon, pages[i].title, pages[i].text).tag(i)
                    }
                    notifyPage.tag(pages.count)
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .indexViewStyle(.page(backgroundDisplayMode: .always))

                bottomButton.padding(.horizontal, 24).padding(.bottom, 24)
            }
        }
        .preferredColorScheme(.dark)
    }

    private func pageView(_ icon: String, _ title: String, _ text: String) -> some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: icon).font(.system(size: 72)).foregroundStyle(Color.octRed)
                .accessibilityHidden(true)
            Text(title).font(.title.bold()).multilineTextAlignment(.center)
            Text(text).font(.body).foregroundStyle(Color.ink2).multilineTextAlignment(.center)
            Spacer(); Spacer()
        }
        .padding(.horizontal, 32)
    }

    private var notifyPage: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "bell.badge.fill").font(.system(size: 72)).foregroundStyle(Color.octGold)
                .accessibilityHidden(true)
            Text("別錯過開打時間").font(.title.bold())
            Text("開啟通知後，下一場賽事會在賽前 1 天、主卡前 30 分與開打時提醒你，收藏的選手出賽也會通知。通知時間之後可以在「我的」調整。")
                .font(.body).foregroundStyle(Color.ink2).multilineTextAlignment(.center)
            if denied {
                Text("通知權限沒開，之後可到「設定 > 通知」開啟，或在「我的」頁再試一次。")
                    .font(.footnote).foregroundStyle(Color.octGold).multilineTextAlignment(.center)
            }
            Spacer(); Spacer()
        }
        .padding(.horizontal, 32)
    }

    @ViewBuilder private var bottomButton: some View {
        if page < pages.count {
            Button { withAnimation { page += 1 } } label: { label("下一步") }
        } else {
            VStack(spacing: 12) {
                Button { Task { await enable() } } label: { label("開啟通知") }
                Button("先不要，直接開始") { finish() }.foregroundStyle(Color.ink2)
            }
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.headline).foregroundStyle(.white)
            .frame(maxWidth: .infinity).padding(.vertical, 14)
            .background(Color.octRed, in: RoundedRectangle(cornerRadius: 14))
    }

    private func enable() async {
        let ok = await NotificationScheduler.shared.requestPermission()
        guard ok else { denied = true; return }
        if let ev = store.nextEvent { await NotificationScheduler.shared.scheduleReminders(for: ev) }
        let events = history.upcomingMerged(with: store.file)
        await NotificationScheduler.shared.scheduleFavoriteAlerts(events: events, favorites: favorites.list)
        await NotificationScheduler.shared.scheduleBoutAlerts(events: events, bouts: favBouts.list)
        finish()
    }

    private func finish() { done = true }
}
