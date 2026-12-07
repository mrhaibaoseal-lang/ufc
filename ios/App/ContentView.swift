import SwiftUI

enum AppTab: Hashable { case focus, schedule, news, rankings, me }

struct ContentView: View {
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var search: SearchStore
    @EnvironmentObject var picks: PicksStore
    @State private var tab: AppTab = .focus

    var body: some View {
        TabView(selection: $tab) {
            Tab("焦點", systemImage: "flame.fill", value: AppTab.focus) { EventHomeView().liveBar() }
            Tab("賽程", systemImage: "calendar", value: AppTab.schedule) { EventListView().liveBar() }
            Tab("新聞", systemImage: "newspaper.fill", value: AppTab.news) { NewsView().liveBar() }
            Tab("排名", systemImage: "trophy.fill", value: AppTab.rankings) { RankingsView().liveBar() }
            Tab("我的", systemImage: "person.crop.circle.fill", value: AppTab.me) { MeView().liveBar() }
                .badge(picks.newlyGraded)
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tint(.white)
        .sheet(isPresented: $search.presented) { SearchView() }
    }
}

/// 海報大圖：保持原比例完整顯示不裁切，可雙指縮放、點兩下放大／還原。
struct PosterViewer: View {
    let url: URL?
    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1
    @State private var base: CGFloat = 1

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            RemoteImage(url: url, contentMode: .fit) { ProgressView().tint(.white) }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .scaleEffect(scale)
                .gesture(MagnifyGesture()
                    .onChanged { scale = max(1, min(4, base * $0.magnification)) }
                    .onEnded { _ in base = scale })
                .onTapGesture(count: 2) {
                    withAnimation { scale = scale > 1 ? 1 : 2; base = scale }
                }
                .padding(.vertical, 24)
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill").font(.title).foregroundStyle(.white.opacity(0.8))
            }
            .padding()
        }
        .presentationDragIndicator(.visible)
    }
}

/// 沒網路時的提示：資料是上次下載的，倒數照常走
struct OfflineBanner: View {
    let updatedAt: Date?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.slash")
            Text("離線中，顯示" + (updatedAt.map { " \(TW.time($0)) " } ?? "上次") + "下載的資料")
            Spacer()
        }
        .font(.footnote.bold())
        .foregroundStyle(.black)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Color.octGold)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}
