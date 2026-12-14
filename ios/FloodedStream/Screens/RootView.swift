import SwiftUI
import FloodedCore

/// Screens pushed over the tabs.
enum Route: Hashable {
    case guide(String)
    case vodGrid(VodKind, String?, String) // kind, category (nil: all), title
    case myList(VodKind)
    case search
    case settings
}

/// Tabs, with the details page and the players over them.
struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            if model.settings.isConfigured {
                MainTabs()
            } else {
                NavigationStack { SettingsView(firstRun: true) }
            }

            if let details = model.details {
                DetailsView(state: details)
                    .transition(.move(edge: .bottom))
                    .zIndex(1)
            }
            if let playing = model.playing {
                LivePlayerView(playing: playing)
                    .transition(.opacity)
                    .zIndex(2)
            }
            if model.multiview != nil {
                MultiviewView()
                    .transition(.opacity)
                    .zIndex(2)
            }
            if let playback = model.vodPlayback {
                VodPlayerView(playback: playback)
                    .id(playback.id)
                    .transition(.opacity)
                    .zIndex(3)
            }
        }
        .animation(.spring(duration: 0.35), value: model.details?.item)
        .animation(.easeInOut(duration: 0.2), value: model.playing?.id)
        .animation(.easeInOut(duration: 0.2), value: model.vodPlayback?.id)
        .animation(.easeInOut(duration: 0.2), value: model.multiview != nil)
        .onChange(of: model.playing != nil || model.vodPlayback != nil || model.multiview != nil) { _, playing in
            Orientation.landscapeForPlayback(playing) // iPhone: players are full-screen landscape
        }
        .background(Color.black)
        .preferredColorScheme(.dark)
        .tint(Brand.accent)
    }
}

/// Home, Live TV, Series and Movies (only Home and Live TV when the source has no on-demand library).
/// A native tab bar: on iPad it moves to the top and can become a sidebar.
struct MainTabs: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.selectedTab) {
            NavigationStack { HomeView().withRoutes() }
                .tabItem { Label("Home", systemImage: "house") }
                .tag(MainTab.home)
            NavigationStack { LiveTVView().withRoutes() }
                .tabItem { Label("Live TV", systemImage: "play.tv") }
                .tag(MainTab.live)
            if model.vodAvailable {
                NavigationStack { VodHomeView(kind: .series).withRoutes() }
                    .tabItem { Label("Series", systemImage: "tv") }
                    .tag(MainTab.series)
                NavigationStack { VodHomeView(kind: .movie).withRoutes() }
                    .tabItem { Label("Movies", systemImage: "film") }
                    .tag(MainTab.movies)
            }
        }
        .onChange(of: model.vodAvailable) { _, available in
            if !available, model.selectedTab == .series || model.selectedTab == .movies { model.selectedTab = .home }
        }
    }
}

extension View {
    /// Every tab can push the same screens.
    func withRoutes() -> some View {
        navigationDestination(for: Route.self) { route in
            switch route {
            case .guide(let category): GuideView(initialCategory: category)
            case .vodGrid(let kind, let category, let title): VodGridView(kind: kind, categoryId: category, title: title)
            case .myList(let kind): VodGridView(kind: kind, categoryId: nil, title: "My list", myList: true)
            case .search: SearchView()
            case .settings: SettingsView()
            }
        }
    }
}

/// Phone or tablet sizes for cards and grids.
struct Metrics {
    var wide: Bool
    var posterWidth: CGFloat { wide ? 170 : 146 }
    var cardWidth: CGFloat { wide ? 340 : 262 }
    var columns: Int { wide ? 4 : 2 }

    init(_ sizeClass: UserInterfaceSizeClass?) { wide = sizeClass == .regular }
}
