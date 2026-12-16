import SwiftUI
import FloodedCore

/// Movies or Series: Continue watching, My list, Recently added and a row per category, each with "View all".
struct VodHomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    var kind: VodKind

    var body: some View {
        let m = Metrics(sizeClass)
        let section = model.section(kind)
        let items = section.catalog?.items ?? []
        let byCategory = section.itemsByCategory
        let rows = (section.catalog?.categories ?? []).compactMap { c -> CategoryRow? in
            guard let list = byCategory[c.id], !list.isEmpty else { return nil }
            return CategoryRow(category: c, items: list)
        }
        let continueList = model.continueWatching(kind)
        let myList = model.vodFavoriteItems(kind)
        let recent = section.recentlyAdded()

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                HeaderBar(title: kind == .movie ? "Movies" : "Series")

                if section.loading {
                    LoadingBox()
                } else if let error = section.error {
                    MessageCard(title: "Couldn't load \(kind == .movie ? "movies" : "series")", message: error, retry: { retry() })
                } else if section.catalog != nil && items.isEmpty {
                    MessageCard(title: "Nothing here yet", message: "Your provider has no \(kind == .movie ? "movies" : "series").")
                }

                if !continueList.isEmpty {
                    SectionHeader("Continue watching")
                    CardRow {
                        ForEach(continueList) { p in
                            Button { model.resume(p) } label: { VodContinueCard(progress: p, width: m.cardWidth) }.buttonStyle(.plain)
                        }
                    }
                }
                if !myList.isEmpty {
                    SectionHeader("My list", viewAll: .myList(kind))
                    posterRow(myList, m)
                }
                if !recent.isEmpty {
                    SectionHeader("Recently added", viewAll: .vodGrid(kind, VodGridView.recentId, "Recently added"))
                    posterRow(recent, m)
                }
                ForEach(rows) { row in
                    SectionHeader(row.category.name, viewAll: .vodGrid(kind, row.category.id, row.category.name))
                        .contextMenu {
                            Button(role: .destructive) { model.hideVodCategory(kind, row.category.id) } label: {
                                Label("Hide category", systemImage: "eye.slash")
                            }
                        }
                    posterRow(Array(row.items.prefix(20)), m)
                }
                if !items.isEmpty {
                    NavigationLink(value: Route.vodGrid(kind, nil, kind == .movie ? "All movies" : "All series")) {
                        HStack {
                            Text(kind == .movie ? "All movies" : "All series").font(.headline)
                            Spacer()
                            Text("\(items.count)").foregroundStyle(Brand.sectionGrey)
                            Image(systemName: "chevron.right").foregroundStyle(Brand.sectionGrey)
                        }
                        .foregroundStyle(.white)
                        .padding(16)
                        .background(Brand.cell, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 18)
                    .padding(.top, 26)
                }
                Color.clear.frame(height: 32)
            }
        }
        .background(Color.black)
        .toolbar(.hidden, for: .navigationBar)
        .task { model.loadVod(kind) }
    }

    private func retry() {
        if kind == .movie { model.movies = VodSection() } else { model.series = VodSection() }
        model.loadVod(kind)
    }

    private func posterRow(_ list: [VodItem], _ m: Metrics) -> some View {
        CardRow {
            ForEach(list) { item in
                Button { model.openDetails(item) } label: {
                    PosterCard(item: item, caption: item.year.map(String.init), width: m.posterWidth)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct CategoryRow: Identifiable {
    var category: VodCategory
    var items: [VodItem]
    var id: String { category.id }
}

/// All posters of a category (or of the whole library, or My list) in a grid, with its own filter.
struct VodGridView: View {
    static let recentId = "__recent"

    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    var kind: VodKind
    var categoryId: String?
    var title: String
    var myList = false
    @State private var query = ""

    var body: some View {
        let m = Metrics(sizeClass)
        let items = filtered()
        ScrollView {
            if items.isEmpty {
                EmptyMessage(text: query.isBlank ? "Nothing here." : "Nothing matches “\(query)”.").padding(.top, 60)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: m.columns + 1),
                      spacing: 20) {
                ForEach(items) { item in
                    Button { model.openDetails(item) } label: {
                        PosterCard(item: item, caption: item.year.map(String.init), width: nil)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Color.black)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.large)
        .darkNavigationBar()
        .toolbar(.visible, for: .navigationBar)
        .searchable(text: $query, prompt: "Filter \(title)")
    }

    private func filtered() -> [VodItem] {
        let section = model.section(kind)
        var items: [VodItem]
        if myList {
            items = model.vodFavoriteItems(kind)
        } else if categoryId == Self.recentId {
            items = section.recentlyAdded(200)
        } else if let categoryId {
            items = (section.catalog?.items ?? []).filter { $0.categoryIds.contains(categoryId) }
        } else {
            items = section.catalog?.items ?? []
        }
        let q = query.trimmed
        if !q.isEmpty { items = items.filter { $0.name.localizedCaseInsensitiveContains(q) } }
        return items
    }
}

/// Search across channels, what's on now, movies and series.
struct SearchView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var query = ""
    @State private var searching = false

    var body: some View {
        let m = Metrics(sizeClass)
        let q = query.trimmed
        let now = model.now
        let channels = q.isEmpty ? [] : Array(model.catalog.search(q, epg: model.epg, now: now).prefix(50))
        let movies = q.isEmpty ? [] : Array((model.movies.catalog?.items ?? []).filter { $0.name.localizedCaseInsensitiveContains(q) }.prefix(30))
        let series = q.isEmpty ? [] : Array((model.series.catalog?.items ?? []).filter { $0.name.localizedCaseInsensitiveContains(q) }.prefix(30))

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if q.isEmpty {
                    EmptyMessage(text: model.vodAvailable ? "Search channels, programmes on now, movies and series." : "Search channels and programmes on now.")
                        .padding(.top, 80)
                } else if channels.isEmpty && movies.isEmpty && series.isEmpty {
                    EmptyMessage(text: "Nothing matches “\(q)”.").padding(.top, 80)
                }
                if !channels.isEmpty {
                    SectionHeader("Channels")
                    ForEach(Array(channels.enumerated()), id: \.element.streamUrl) { i, c in
                        Button { model.play(channels, i) } label: {
                            ChannelRow(channel: c, programme: model.epg.now(c, at: now), now: now, favorite: model.isFavorite(c))
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 18)
                    }
                }
                if !movies.isEmpty {
                    SectionHeader("Movies")
                    posterRow(movies, m)
                }
                if !series.isEmpty {
                    SectionHeader("Series")
                    posterRow(series, m)
                }
                Color.clear.frame(height: 32)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.black)
        .navigationTitle("Search")
        .navigationBarTitleDisplayMode(.inline)
        .darkNavigationBar()
        .toolbar(.visible, for: .navigationBar)
        .searchable(text: $query, isPresented: $searching, placement: .navigationBarDrawer(displayMode: .always), prompt: "Channels, programmes, movies")
        .onAppear { if query.isEmpty { searching = true } } // ready to type
        .task {
            if model.vodAvailable {
                model.loadVod(.movie)
                model.loadVod(.series)
            }
        }
    }

    private func posterRow(_ list: [VodItem], _ m: Metrics) -> some View {
        CardRow {
            ForEach(list) { item in
                Button { model.openDetails(item) } label: {
                    PosterCard(item: item, caption: item.year.map(String.init), width: m.posterWidth * 0.85)
                }
                .buttonStyle(.plain)
            }
        }
    }
}
