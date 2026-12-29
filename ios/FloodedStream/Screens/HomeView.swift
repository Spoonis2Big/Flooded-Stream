import SwiftUI
import FloodedCore

/// What the hero carousel shows: new movies and series, or channels when there is no on-demand library.
private enum Hero: Identifiable {
    case vod(VodItem)
    case live(Channel, [Channel], Int)

    var id: String {
        switch self {
        case .vod(let item): return "v:\(item.kind.rawValue):\(item.id)"
        case .live(let c, _, _): return "c:\(c.streamUrl)"
        }
    }
}

/// A swipeable hero, then Continue watching, a TV Guide preview, colourful category cards and favorite channels.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let m = Metrics(sizeClass)
        let now = model.now
        let recents = model.recentChannels
        let favorites = model.favoriteChannels
        let guideChannels = Array(uniqueChannels(favorites + recents + model.catalog.channels).prefix(5))
        let heroes = makeHeroes(guideChannels)
        let groups = model.categories.filter { $0.id != ChannelCategory.all && $0.id != ChannelCategory.favorites }
        let continueVod = model.continueWatching()

        GeometryReader { geo in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if heroes.isEmpty {
                        HeaderBar(title: "Home").padding(.top, geo.safeAreaInsets.top)
                        if model.loading {
                            LoadingBox()
                        } else if let error = model.error {
                            MessageCard(title: "Couldn't load your channels", message: error, retry: model.reload, showSettings: true)
                        } else {
                            MessageCard(title: "No channels yet", message: "Your playlist didn't contain any live channels.")
                        }
                    } else {
                        let height = m.wide ? min(geo.size.height * 0.62, 520) : min(geo.size.width * 1.32, geo.size.height * 0.72)
                        HeroCarousel(heroes: heroes, topInset: geo.safeAreaInsets.top)
                            .frame(height: height + geo.safeAreaInsets.top)
                    }

                    if !continueVod.isEmpty || !recents.isEmpty {
                        SectionHeader("Continue watching")
                        CardRow {
                            ForEach(continueVod) { p in
                                Button { model.resume(p) } label: { VodContinueCard(progress: p, width: m.cardWidth) }
                                    .buttonStyle(.plain)
                            }
                            ForEach(Array(recents.enumerated()), id: \.element.streamUrl) { i, c in
                                Button { model.play(recents, i) } label: {
                                    LiveContinueCard(channel: c, programme: model.epg.now(c, at: now), now: now, width: m.cardWidth)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if !guideChannels.isEmpty {
                        SectionHeader("TV Guide", viewAll: .guide(favorites.isEmpty ? ChannelCategory.all : ChannelCategory.favorites))
                        ForEach(Array(guideChannels.enumerated()), id: \.element.streamUrl) { i, c in
                            Button { model.play(guideChannels, i) } label: {
                                GuidePreviewRow(channel: c, current: model.epg.now(c, at: now), next: model.epg.next(c, at: now), now: now)
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 3)
                        }
                    }

                    if !groups.isEmpty {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Categories").font(.system(size: 22, weight: .bold)).foregroundStyle(Brand.sectionGrey)
                            Spacer()
                            Button("View all") { model.selectedTab = .live }
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(Brand.sectionGrey)
                        }
                        .padding(.horizontal, 20).padding(.top, 26).padding(.bottom, 10)
                        CardRow {
                            ForEach(groups) { g in
                                NavigationLink(value: Route.guide(g.id)) {
                                    GradientCategoryCard(name: g.name, count: g.count, width: m.cardWidth * 0.72)
                                }
                                .buttonStyle(.plain)
                                .hideCategoryMenu(g)
                            }
                        }
                    }

                    if !favorites.isEmpty {
                        SectionHeader("Favorite channels", viewAll: .guide(ChannelCategory.favorites))
                        CardRow {
                            ForEach(Array(favorites.enumerated()), id: \.element.streamUrl) { i, c in
                                Button { model.play(favorites, i) } label: {
                                    FavoriteChannelCard(channel: c, programme: model.epg.now(c, at: now), now: now, width: m.cardWidth * 0.72)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Color.clear.frame(height: 32)
                }
            }
            .ignoresSafeArea(edges: .top)
            .refreshable { model.reload() }
        }
        .background(Color.black)
        .toolbar(.hidden, for: .navigationBar)
        .task(id: model.vodAvailable) {
            if model.vodAvailable {
                model.loadVod(.movie)
                model.loadVod(.series)
            }
        }
    }

    private func makeHeroes(_ guideChannels: [Channel]) -> [Hero] {
        let newest = (model.movies.recentlyAdded(5) + model.series.recentlyAdded(5)).sorted { ($0.added ?? .distantPast) > ($1.added ?? .distantPast) }
        if !newest.isEmpty { return newest.prefix(6).map { .vod($0) } }
        return guideChannels.prefix(5).enumerated().map { .live($1, guideChannels, $0) }
    }
}

func uniqueChannels(_ list: [Channel]) -> [Channel] {
    var seen = Set<String>()
    return list.filter { seen.insert($0.streamUrl).inserted }
}

private struct HeroCarousel: View {
    @Environment(AppModel.self) private var model
    var heroes: [Hero]
    var topInset: CGFloat
    @State private var page = 0

    var body: some View {
        ZStack(alignment: .top) {
            TabView(selection: $page) {
                ForEach(Array(heroes.enumerated()), id: \.element.id) { i, hero in
                    heroPage(hero).tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: heroes.count > 1 ? .always : .never))

            HeaderBar(title: "Home").padding(.top, topInset)
        }
    }

    @ViewBuilder
    private func heroPage(_ hero: Hero) -> some View {
        switch hero {
        case .vod(let item):
            ZStack(alignment: .bottom) {
                PosterImage(url: item.posterUrl, title: item.name, showTitle: false, alignment: .top, maxPixels: 2000)
                HeroShade()
                HeroText(chip: item.kind == .movie ? "New movie" : "New series",
                         title: item.name,
                         meta: [item.kind == .movie ? "Movie" : "Series", item.year.map(String.init), item.ratingText].compactMap { $0 }.joined(separator: "  ·  "),
                         button: "More info", icon: "info.circle.fill") { model.openDetails(item) }
            }
            .contentShape(Rectangle())
            .onTapGesture { model.openDetails(item) }
        case .live(let channel, let list, let index):
            let programme = model.epg.now(channel, at: model.now)
            ZStack(alignment: .bottom) {
                LogoArea(channel: channel, initialsSize: 72, padding: 70).padding(.bottom, 140)
                HeroShade()
                HeroText(chip: "On now", title: programme?.title ?? channel.name,
                         meta: [channel.name, programme.map { Fmt.range($0.start, $0.stop) }].compactMap { $0 }.joined(separator: "  ·  "),
                         button: "Watch live", icon: "play.fill") { model.play(list, index) }
            }
            .contentShape(Rectangle())
            .onTapGesture { model.play(list, index) }
        }
    }
}

/// Shade so the white text reads over any artwork: dark at the very top (status bar) and fading into black below.
private struct HeroShade: View {
    var body: some View {
        LinearGradient(stops: [.init(color: .black.opacity(0.5), location: 0), .init(color: .clear, location: 0.18),
                               .init(color: .clear, location: 0.5), .init(color: .black.opacity(0.85), location: 0.82),
                               .init(color: .black, location: 1)],
                       startPoint: .top, endPoint: .bottom)
    }
}

private struct HeroText: View {
    var chip: String
    var title: String
    var meta: String
    var button: String
    var icon: String
    var action: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Text(chip)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10).padding(.vertical, 3)
                .background(.white.opacity(0.2), in: RoundedRectangle(cornerRadius: 8))
            Text(title)
                .font(.system(size: 36, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .padding(.top, 10)
            Text(meta)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
                .padding(.top, 6)
            Button(action: action) {
                Label(button, systemImage: icon)
                    .font(.headline)
                    .foregroundStyle(.black)
                    .padding(.horizontal, 22)
                    .frame(height: 44)
                    .background(.white, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, 16)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 40)
    }
}
