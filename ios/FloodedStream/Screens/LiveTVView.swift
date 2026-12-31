import SwiftUI
import FloodedCore

/// Continue watching, favorites, a TV Guide preview and every category as a grid.
struct LiveTVView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let m = Metrics(sizeClass)
        let now = model.now
        let recents = model.recentChannels
        let favorites = model.favoriteChannels
        let categories = model.categories.filter { $0.id != ChannelCategory.favorites || $0.count > 0 }

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                HeaderBar(title: "Live TV")

                if model.loading && model.catalog.channels.isEmpty {
                    LoadingBox()
                } else if let error = model.error {
                    MessageCard(title: "Couldn't load your channels", message: error, retry: model.reload, showSettings: true)
                }
                if let guideError = model.guideError {
                    Text(guideError).font(.footnote).foregroundStyle(Brand.secondary).padding(.horizontal, 20).padding(.top, 8)
                }

                if !recents.isEmpty {
                    SectionHeader("Continue watching")
                    CardRow {
                        ForEach(Array(recents.enumerated()), id: \.element.streamUrl) { i, c in
                            Button { model.play(recents, i) } label: {
                                LiveContinueCard(channel: c, programme: model.epg.now(c, at: now), now: now, width: m.cardWidth)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if !favorites.isEmpty {
                    SectionHeader("Favorites", viewAll: .guide(ChannelCategory.favorites))
                    CardRow {
                        ForEach(Array(favorites.enumerated()), id: \.element.streamUrl) { i, c in
                            Button { model.play(favorites, i) } label: {
                                FavoriteChannelCard(channel: c, programme: model.epg.now(c, at: now), now: now, width: m.cardWidth * 0.72)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if !model.catalog.channels.isEmpty {
                    let preview = Array(uniqueChannels(favorites + model.catalog.channels).prefix(4))
                    SectionHeader("TV Guide", viewAll: .guide(ChannelCategory.all))
                    ForEach(Array(preview.enumerated()), id: \.element.streamUrl) { i, c in
                        Button { model.play(preview, i) } label: {
                            GuidePreviewRow(channel: c, current: model.epg.now(c, at: now), next: model.epg.next(c, at: now), now: now)
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 3)
                    }

                    SectionHeader("Categories")
                    if model.hiddenCategories.isEmpty && model.movedCategories.isEmpty {
                        Text("Touch and hold a category to move it to another one, or hide it.")
                            .font(.footnote).foregroundStyle(Brand.secondary)
                            .padding(.horizontal, 20).padding(.bottom, 8)
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: m.columns), spacing: 10) {
                        ForEach(categories) { c in
                            NavigationLink(value: Route.guide(c.id)) { CategoryTile(name: c.name, count: c.count) }
                                .buttonStyle(.plain)
                                .categoryMenu(c)
                        }
                    }
                    .padding(.horizontal, 18)
                }

                Color.clear.frame(height: 32)
            }
        }
        .refreshable { model.reload() }
        .background(Color.black)
        .toolbar(.hidden, for: .navigationBar)
    }
}

extension View {
    /// Touch and hold: move this group or section to another section, or hide it (not All channels or Favorites).
    func categoryMenu(_ category: ChannelCategory) -> some View {
        modifier(CategoryMenu(category: category))
    }
}

private struct CategoryMenu: ViewModifier {
    @Environment(AppModel.self) private var model
    var category: ChannelCategory

    func body(content: Content) -> some View {
        if category.isBuiltIn {
            content
        } else {
            content.contextMenu {
                Menu {
                    if model.catalog.isMoved(category.id) {
                        Button("Back to where it was") { model.moveCategory(category.id, to: nil) }
                    }
                    if model.catalog.canStandAlone(category.id) {
                        Button("On its own") { model.moveCategory(category.id, to: "") }
                    }
                    ForEach(model.catalog.moveTargets(for: category.id), id: \.self) { section in
                        Button(section) { model.moveCategory(category.id, to: section) }
                    }
                } label: {
                    Label(category.isSection ? "Move all its groups to" : "Move to", systemImage: "folder")
                }
                Button(role: .destructive) { model.hideCategory(category.id) } label: {
                    Label("Hide \(category.isSection ? "section" : "category")", systemImage: "eye.slash")
                }
            }
        }
    }
}
