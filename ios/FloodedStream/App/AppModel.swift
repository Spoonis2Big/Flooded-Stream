import Foundation
import Observation
import FloodedCore

/// What's being watched: the list it was picked from (for channel up / down) and the position in it.
struct Playing: Identifiable, Equatable {
    var channels: [Channel]
    var index: Int
    var channel: Channel { channels[index] }
    var id: String { channel.streamUrl }
}

/// Up to four channels on screen at once. `tiles` always has `slots` entries; nil is an empty slot.
/// Only the `audio` slot is heard. `expanded` fills the screen with one slot while the others keep playing, muted.
/// `picking` is the slot whose channel is being chosen. `returnTo` is the player multiview was opened from.
struct Multiview: Equatable {
    static let slots = 4
    var tiles: [Channel?] = Array(repeating: nil, count: Multiview.slots)
    var audio = 0
    var expanded: Int?
    var picking: Int?
    var returnTo: Playing?

    var count: Int { tiles.compactMap { $0 }.count }

    /// Sound moves to a channel just added; when the heard one is removed, to the first left.
    func withTile(_ slot: Int, _ channel: Channel?) -> Multiview {
        var m = self
        m.tiles[slot] = channel
        if channel != nil {
            m.audio = slot
        } else if slot == audio {
            m.audio = m.tiles.firstIndex { $0 != nil } ?? 0
        }
        if let e = m.expanded, m.tiles[e] == nil { m.expanded = nil }
        m.picking = nil
        return m
    }
}

/// One of Movies / Series, loaded when first shown.
struct VodSection {
    var loading = false
    /// What the screens show: look-alike categories merged, A–Z, hidden ones left out, newest first.
    var catalog: VodCatalog?
    var error: String?
    /// The catalog as the provider sent it, kept so hiding or showing a category needs no reload.
    var provided: VodCatalog?

    init(loading: Bool = false, provided: VodCatalog? = nil, hidden: Set<String> = [], error: String? = nil) {
        self.loading = loading
        self.provided = provided
        self.catalog = provided?.tidied(hidden: hidden)
        self.error = error
    }

    func categoryName(_ id: String?) -> String? {
        guard let id else { return nil }
        return catalog?.categories.first { $0.id == id }?.name
    }

    /// A merged item listed in several categories appears in each.
    var itemsByCategory: [String: [VodItem]] {
        var map: [String: [VodItem]] = [:]
        for item in catalog?.items ?? [] { for id in item.categoryIds { map[id, default: []].append(item) } }
        return map
    }

    /// Newest first; only items with a date.
    func recentlyAdded(_ limit: Int = 20) -> [VodItem] {
        Array((catalog?.items ?? []).filter { $0.added != nil }.sorted { $0.added! > $1.added! }.prefix(limit))
    }
}

struct DetailsState {
    var item: VodItem
    var loading = true
    var details = VodDetails.none
    var error: String?
    /// Why TMDB couldn't fill in the blanks (a rejected key, no connection), shown under the details.
    var notice: String?
}

/// A movie or episode being played. `record` is saved as the position moves.
struct VodPlayback: Identifiable {
    let id = UUID()
    var record: WatchProgress
    var start: Double
    var next: (() -> Void)?
    /// Other versions of the movie or episode, tried in order if `record`'s stream fails.
    var alternates: [String] = []
    var streamUrls: [String] { [record.streamUrl] + alternates }
}

enum MainTab: Hashable { case home, live, series, movies }

/// State shared by every screen: channels, guide, favorites, recent channels, movies and series, resume points and
/// what's playing. Same shape as the Android app's AppViewModel.
@MainActor
@Observable
final class AppModel {
    var settings: SourceSettings
    var loading = false
    var error: String?
    var guideError: String?
    var catalog = ChannelCatalog.empty
    var epg = EPGIndex.empty
    var favorites: Set<String>
    var recentChannelUrls: [String]
    var playing: Playing?
    var multiview: Multiview?

    /// Movies / Series exist for this source (an Xtream login, or VOD entries in the playlist).
    var vodAvailable = false
    var movies = VodSection()
    var series = VodSection()
    var details: DetailsState?
    var progress: [WatchProgress]
    var vodFavorites: Set<String>
    var vodPlayback: VodPlayback?
    /// Live TV categories hidden by the user (group names and section ids).
    var hiddenCategories: Set<String>
    /// Live TV groups the user moved to another section (see ChannelCatalog.moved).
    var movedCategories: [String: String]
    /// Movie and series categories hidden by the user ("Movie:<id>", "Series:<id>").
    var hiddenVodCategories: Set<String>

    var selectedTab = MainTab.home
    /// Ticks every 30 s, so "on now" and progress bars move.
    var now = Date()

    private let http: HTTP
    private let loader: SourceLoader
    private let channelCache = ChannelCache(directory: URL.cachesDirectory.appending(path: "channels"))
    private let guideCache = GuideCache(directory: URL.cachesDirectory.appending(path: "guide"))
    @ObservationIgnored private var vodLibrary: (any VodLibrary)?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var vodTasks: [VodKind: Task<Void, Never>] = [:]
    @ObservationIgnored private var detailsTask: Task<Void, Never>?
    /// The channels as the playlist has them, before logos from elsewhere are filled in.
    @ObservationIgnored private var liveChannels: [Channel] = []
    /// Bumped whenever liveChannels is replaced, so a logo pass over an older list is dropped.
    @ObservationIgnored private var channelsVersion = 0
    @ObservationIgnored private var logoDirectory: LogoDirectory?
    @ObservationIgnored private var tmdb: (key: String, client: TMDBClient)?

    init(preview: Bool = false) {
        let http = HTTP()
        self.http = http
        loader = SourceLoader(http: http)
        settings = preview ? SourceSettings() : Store.source
        favorites = preview ? [] : Store.favorites
        recentChannelUrls = preview ? [] : Store.recentChannels
        progress = preview ? [] : Store.progress
        vodFavorites = preview ? [] : Store.vodFavorites
        hiddenCategories = preview ? [] : Store.hiddenCategories
        movedCategories = preview ? [:] : Store.movedCategories
        hiddenVodCategories = preview ? [] : Store.hiddenVodCategories
        guard !preview else { return }
        if settings.isConfigured { load(atLaunch: true) }
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                self?.now = Date()
            }
        }
    }

    // MARK: source

    func save(_ s: SourceSettings) {
        settings = s
        Store.source = s
        load()
    }

    func reload() { if settings.isConfigured { load() } }

    /// Loads the channels and guide. At launch a guide saved in the last few hours is used without downloading it
    /// again; a reload asked for by the user always downloads it.
    private func load(atLaunch: Bool = false) {
        loadTask?.cancel()
        vodTasks.values.forEach { $0.cancel() }
        vodTasks = [:]
        let s = settings
        let (http, loader, cache) = (http, loader, channelCache)
        loadTask = Task { [weak self] in
            guard let self else { return }
            error = nil
            guideError = nil
            epg = .empty
            logoDirectory = nil
            movies = VodSection()
            series = VodSection()

            // The list saved at the last launch shows at once; the fresh one replaces it when it differs.
            let saved = await Task.detached(priority: .userInitiated) { cache.load(source: s.playlistSource) }.value
            guard !Task.isCancelled else { return }
            if let saved {
                show(saved, library: s.account.map { XtreamLibrary(http: http, account: $0) })
            } else {
                catalog = .empty
                liveChannels = []
                vodLibrary = nil
                vodAvailable = false
                loading = true
            }

            // The guide and the iptv-org logos load side by side with the channels: none of them waits for the others,
            // and neither failing is fatal.
            async let logos: Void = loadLogos(s)
            async let guide: Void = loadGuide(s, atLaunch: atLaunch)
            do {
                let (live, playlistLibrary) = try await Self.fetchChannels(s, loader: loader)
                try Task.checkCancellation()
                let library: (any VodLibrary)? = s.account.map { XtreamLibrary(http: http, account: $0) } ?? playlistLibrary
                if live != saved {
                    show(live, library: library)
                    adoptSavedUrls(live)
                    await fillLogos()
                } else {
                    vodLibrary = library
                    vodAvailable = library != nil
                }
                loading = false
                Task.detached(priority: .utility) { cache.save(live, source: s.playlistSource) }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                loading = false
                guard saved != nil else {
                    self.error = error.localizedDescription
                    return // no channels: the guide and logos are cancelled
                }
                // The saved list stays: say so quietly instead of replacing the channels.
                guideError = "Channel list couldn't be updated: \(error.localizedDescription)"
            }
            _ = await (logos, guide)
        }
    }

    /// Shows `live` as the channel list, with Movies / Series from `library`.
    private func show(_ live: [Channel], library: (any VodLibrary)?) {
        vodLibrary = library
        vodAvailable = library != nil
        liveChannels = live
        channelsVersion += 1
        catalog = ChannelCatalog(live, hidden: hiddenCategories, moved: movedCategories)
    }

    /// The live channels, merged, and the movies and series a plain playlist holds. An Xtream account's channels come
    /// from its API, which is far smaller than its M3U (that lists every movie and episode too); its Movies / Series
    /// come from the API anyway. If the API doesn't answer, the M3U is used as before.
    nonisolated private static func fetchChannels(_ s: SourceSettings, loader: SourceLoader) async throws -> ([Channel], PlaylistLibrary?) {
        if let account = s.account {
            do {
                let channels = try await loader.loadXtreamLive(account)
                if !channels.isEmpty {
                    return (await Task.detached(priority: .userInitiated) { Duplicates.mergeChannels(channels) }.value, nil)
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // Not every panel offers the API: fall back to the playlist.
            }
        }
        let channels = try await loader.loadPlaylist(s.playlistSource)
        try Task.checkCancellation()
        // Merging duplicates in a big playlist takes a moment: not on the main thread.
        let (live, library) = await Task.detached(priority: .userInitiated) { PlaylistLibrary.split(channels) }.value
        return (live, library.isEmpty ? nil : library)
    }

    /// Favorites and recent channels saved under a URL the channel no longer has (the account's M3U writes some as
    /// …/user/pass/123, the API as …/live/user/pass/123.ts) are moved to the channel with the same server and stream id.
    private func adoptSavedUrls(_ channels: [Channel]) {
        var known = Set<String>()
        var byStream: [String: String] = [:]
        for c in channels {
            for url in c.streamUrls {
                known.insert(url)
                if let key = Self.streamKey(url), byStream[key] == nil { byStream[key] = c.streamUrl }
            }
        }
        func adopt(_ url: String) -> String { known.contains(url) ? url : Self.streamKey(url).flatMap { byStream[$0] } ?? url }

        let newFavorites = Set(favorites.map(adopt))
        if newFavorites != favorites {
            favorites = newFavorites
            Store.favorites = newFavorites
        }
        var seen = Set<String>()
        let newRecents = recentChannelUrls.map(adopt).filter { seen.insert($0).inserted }
        if newRecents != recentChannelUrls {
            recentChannelUrls = newRecents
            Store.recentChannels = newRecents
        }
    }

    /// "host/123" for a URL whose last path part is a number, with or without an extension.
    nonisolated private static func streamKey(_ url: String) -> String? {
        guard let u = URL(string: url), let host = u.host?.lowercased() else { return nil }
        let id = u.deletingPathExtension().lastPathComponent
        guard !id.isEmpty, id.allSatisfy(\.isNumber) else { return nil }
        return "\(host):\(u.port ?? 0)/\(id)"
    }

    private func loadGuide(_ s: SourceSettings, atLaunch: Bool) async {
        guard let source = s.guideSource else { return }
        let cache = guideCache
        // The guide saved last time shows at once; it is downloaded again only when it's a few hours old.
        let saved = await Task.detached(priority: .userInitiated) { cache.load(source: source) }.value
        guard !Task.isCancelled else { return }
        if let saved {
            let channels = liveChannels
            await Task.detached(priority: .userInitiated) { for c in channels { _ = saved.guide.guideId(c) } }.value
            guard !Task.isCancelled else { return }
            epg = saved.guide
            await fillLogos()
            if atLaunch && saved.isFresh() { return }
        }
        do {
            let start = Date()
            let guide = try await loader.loadGuide(source, from: start.addingTimeInterval(-2 * 3600), until: start.addingTimeInterval(24 * 3600))
            // Match every channel now, in the background, so that scrolling never waits for it.
            let channels = liveChannels
            await Task.detached(priority: .userInitiated) { for c in channels { _ = guide.guideId(c) } }.value
            guard !Task.isCancelled else { return }
            epg = guide
            await fillLogos()
            Task.detached(priority: .utility) { cache.save(guide, source: source) }
        } catch is CancellationError {
        } catch {
            guard !Task.isCancelled else { return }
            let what = saved != nil ? "TV guide couldn't be updated" : "TV guide couldn't be loaded"
            guideError = "\(what): \(error.localizedDescription)"
        }
    }

    private func loadLogos(_ s: SourceSettings) async {
        guard s.iptvOrgLogos else { return }
        let cache = URL.cachesDirectory.appending(path: "iptv-org-logos.tsv")
        let http = http
        // On failure there are no logos this time; the channels have their initials.
        let directory = try? await Task.detached(priority: .utility) {
            try await LogoDirectory.load(cacheFile: cache) { try await http.data($0) }
        }.value
        guard let directory, !Task.isCancelled else { return }
        logoDirectory = directory
        await fillLogos()
    }

    /// Channels the playlist gives no logo get the guide's, else iptv-org's. Runs after each of the two loads, always
    /// from the playlist's own channels, so the guide's logo wins whichever finishes first.
    private func fillLogos() async {
        let (base, guide, directory, version) = (liveChannels, epg, logoDirectory, channelsVersion)
        guard !base.isEmpty else { return }
        let filled = await Task.detached(priority: .userInitiated) {
            base.map { channel in
                guard channel.logoUrl == nil, let logo = guide.logo(for: channel) ?? directory?.logo(for: channel) else { return channel }
                var c = channel
                c.logoUrl = logo
                return c
            }
        }.value
        // The other load (or a fresh channel list) finished meanwhile: its own run sees both.
        guard !Task.isCancelled, version == channelsVersion, guide.channelCount == epg.channelCount, directory?.count == logoDirectory?.count else { return }
        if filled != base { catalog = ChannelCatalog(filled, hidden: hiddenCategories, moved: movedCategories) }
    }

    // MARK: live TV

    /// All channels, Favorites, then sections and groups A–Z.
    var categories: [ChannelCategory] { catalog.categories(favorites: favorites) }

    /// The same with each section's groups after it, for pickers.
    var categoriesWithGroups: [ChannelCategory] { catalog.categories(favorites: favorites, subcategories: true) }

    func categoryName(_ id: String) -> String { categoriesWithGroups.first { $0.id == id }?.name ?? "TV Guide" }

    /// Hides a group or section: it and its channels leave every list but Favorites. Settings brings it back.
    func hideCategory(_ id: String) {
        guard id != ChannelCategory.all, id != ChannelCategory.favorites else { return }
        setHidden(hiddenCategories.union([id]))
    }

    func showCategory(_ id: String) { setHidden(hiddenCategories.subtracting([id])) }

    private func setHidden(_ hidden: Set<String>) {
        guard hidden != hiddenCategories else { return }
        hiddenCategories = hidden
        Store.hiddenCategories = hidden
        catalog = ChannelCatalog(catalog.everyChannel, hidden: hidden, moved: movedCategories)
    }

    /// Moves a group, or every group of a section, to `section` ("": on its own; nil: back to where it was sorted).
    func moveCategory(_ id: String, to section: String?) {
        let moved = catalog.afterMoving(id, to: section, from: movedCategories)
        guard moved != movedCategories else { return }
        movedCategories = moved
        Store.movedCategories = moved
        catalog = ChannelCatalog(catalog.everyChannel, hidden: hiddenCategories, moved: moved)
    }

    nonisolated static func vodCategoryKey(_ kind: VodKind, _ id: String) -> String { "\(kind.rawValue):\(id)" }

    /// The hidden category ids of one kind, as VodCatalog.tidied takes them.
    func hiddenVodIds(_ kind: VodKind) -> Set<String> {
        let prefix = kind.rawValue + ":"
        return Set(hiddenVodCategories.filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) })
    }

    func hideVodCategory(_ kind: VodKind, _ id: String) { setVodHidden(hiddenVodCategories.union([Self.vodCategoryKey(kind, id)])) }

    func showVodCategory(_ kind: VodKind, _ id: String) { setVodHidden(hiddenVodCategories.subtracting([Self.vodCategoryKey(kind, id)])) }

    private func setVodHidden(_ hidden: Set<String>) {
        guard hidden != hiddenVodCategories else { return }
        hiddenVodCategories = hidden
        Store.hiddenVodCategories = hidden
        for kind in VodKind.allCases {
            let s = section(kind)
            if let provided = s.provided { setSection(kind, VodSection(provided: provided, hidden: hiddenVodIds(kind))) }
        }
    }

    /// Channels watched recently, newest first, for Continue Watching.
    var recentChannels: [Channel] {
        let wanted = Set(recentChannelUrls)
        var byUrl: [String: Channel] = [:]
        for c in catalog.everyChannel { for url in c.streamUrls where wanted.contains(url) { byUrl[url] = c } }
        return uniqueChannels(recentChannelUrls.compactMap { byUrl[$0] })
    }

    var favoriteChannels: [Channel] { catalog.channels(in: ChannelCategory.favorites, favorites: favorites) }

    func isFavorite(_ c: Channel) -> Bool { c.isIn(favorites) }

    /// A favorite saved under any version of the channel is removed; otherwise the preferred one is added.
    func toggleFavorite(_ c: Channel) {
        if c.isIn(favorites) { favorites.subtract(c.streamUrls) } else { favorites.insert(c.streamUrl) }
        Store.favorites = favorites
    }

    func play(_ channels: [Channel], _ index: Int) {
        guard channels.indices.contains(index) else { return }
        playing = Playing(channels: channels, index: index)
        let url = channels[index].streamUrl
        recentChannelUrls = [url] + recentChannelUrls.filter { $0 != url }
        Store.recentChannels = recentChannelUrls
    }

    /// Channel up / down within the list it was picked from, wrapping around.
    func step(_ delta: Int) {
        guard let p = playing else { return }
        let n = p.channels.count
        play(p.channels, ((p.index + delta) % n + n) % n)
    }

    func stopPlaying() { playing = nil }

    // MARK: multiview

    /// Opens multiview with the channel playing (if any) in the first slot.
    func startMultiview() {
        var m = Multiview(returnTo: playing).withTile(0, playing?.channel)
        if playing == nil { m.picking = 0 }
        playing = nil
        multiview = m
    }

    /// Back to the single player, on the channel that was heard.
    func exitMultiview() {
        guard let m = multiview else { return }
        multiview = nil
        guard let heard = m.tiles[m.audio] else { playing = nil; return }
        if let back = m.returnTo, back.channel == heard {
            playing = back
        } else {
            let shown = m.tiles.compactMap { $0 }
            playing = Playing(channels: shown, index: shown.firstIndex(of: heard) ?? 0)
        }
    }

    // MARK: movies and series

    func section(_ kind: VodKind) -> VodSection { kind == .movie ? movies : series }

    private func setSection(_ kind: VodKind, _ s: VodSection) {
        if kind == .movie { movies = s } else { series = s }
    }

    func loadVod(_ kind: VodKind) {
        guard let library = vodLibrary else { return }
        let s = section(kind)
        guard s.catalog == nil, !s.loading else { return }
        setSection(kind, VodSection(loading: true))
        vodTasks[kind] = Task { [weak self] in
            do {
                let catalog = try await library.load(kind)
                guard let self else { return }
                setSection(kind, VodSection(provided: catalog, hidden: hiddenVodIds(kind)))
            } catch is CancellationError {
            } catch {
                self?.setSection(kind, VodSection(error: error.localizedDescription))
            }
        }
    }

    func openDetails(_ item: VodItem) {
        detailsTask?.cancel()
        details = DetailsState(item: item, loading: vodLibrary != nil)
        guard let library = vodLibrary else { return }
        let tmdb = tmdbClient()
        detailsTask = Task { [weak self] in
            do {
                async let lookup = Self.lookUp(item, tmdb)
                let own = try await library.details(item)
                let (info, notice) = await lookup
                let d = TMDBParser.fill(own, from: info)
                // TMDB's poster, year and rating show wherever the item does, when the provider has none.
                var shown = item
                shown.posterUrl = item.posterUrl ?? d.posterUrl
                shown.year = item.year ?? d.year
                shown.rating = item.rating ?? d.rating
                if self?.details?.item == item { self?.details = DetailsState(item: shown, loading: false, details: d, notice: notice) }
            } catch is CancellationError {
            } catch {
                if self?.details?.item == item { self?.details = DetailsState(item: item, loading: false, error: error.localizedDescription) }
            }
        }
    }

    /// A client for the key in settings, or nil when there is none. Kept, with what it has found, while the key stays the same.
    private func tmdbClient() -> TMDBClient? {
        let key = settings.tmdbKey.trimmed
        if key.isEmpty { return nil }
        if let tmdb, tmdb.key == key { return tmdb.client }
        let client = TMDBClient(http: http, key: key, language: Locale.preferredLanguages.first ?? "en-US")
        tmdb = (key, client)
        return client
    }

    /// TMDB's details for an item, or why there are none.
    nonisolated private static func lookUp(_ item: VodItem, _ tmdb: TMDBClient?) async -> (TMDBInfo?, String?) {
        do {
            return (try await tmdb?.find(item.kind, name: item.name, year: item.year), nil)
        } catch let error as TMDBKeyError {
            return (nil, error.localizedDescription)
        } catch {
            return (nil, "Couldn't reach TMDB: \(error.localizedDescription)")
        }
    }

    func closeDetails() {
        detailsTask?.cancel()
        details = nil
    }

    func progressFor(_ streamUrl: String?) -> WatchProgress? {
        guard let streamUrl else { return nil }
        return progress.first { $0.streamUrl == streamUrl }
    }

    /// In-progress movies and series (one entry per series: its latest episode), newest first.
    func continueWatching(_ kind: VodKind? = nil) -> [WatchProgress] {
        var seen = Set<String>()
        return progress.filter { p in
            p.resumable && (kind == nil || p.kind == kind) && seen.insert("\(p.kind.rawValue):\(p.itemId)").inserted
        }
    }

    static func favoriteKey(_ item: VodItem) -> String { "\(item.kind.rawValue):\(item.id)" }

    func isVodFavorite(_ item: VodItem) -> Bool { vodFavorites.contains(Self.favoriteKey(item)) }

    func toggleVodFavorite(_ item: VodItem) {
        let key = Self.favoriteKey(item)
        if vodFavorites.contains(key) { vodFavorites.remove(key) } else { vodFavorites.insert(key) }
        Store.vodFavorites = vodFavorites
    }

    /// My list, in library order.
    func vodFavoriteItems(_ kind: VodKind) -> [VodItem] {
        (section(kind).catalog?.items ?? []).filter { vodFavorites.contains(Self.favoriteKey($0)) }
    }

    func playMovie(_ item: VodItem, fromStart: Bool = false) {
        guard let url = item.streamUrl else { return }
        let saved = progressFor(url)
        let record = WatchProgress(streamUrl: url, kind: .movie, itemId: item.id, title: item.name, subtitle: item.year.map(String.init),
                                   posterUrl: item.posterUrl, position: saved?.position ?? 0, duration: saved?.duration ?? 0,
                                   updatedAt: Date())
        start(record, fromStart: fromStart, alternates: item.alternates)
    }

    func playEpisode(_ series: VodItem, _ episode: Episode, fromStart: Bool = false) {
        let saved = progressFor(episode.streamUrl)
        let record = WatchProgress(streamUrl: episode.streamUrl, kind: .series, itemId: series.id, title: series.name,
                                   subtitle: "\(episode.label) · \(episode.title)", posterUrl: series.posterUrl,
                                   position: saved?.position ?? 0, duration: saved?.duration ?? 0, updatedAt: Date(),
                                   episodeId: episode.id)
        // The next episode starts by itself, as on Roku and Android.
        let all = (details?.item.id == series.id ? details?.details.seasons ?? [] : []).flatMap(\.episodes)
        var next: (() -> Void)?
        if let i = all.firstIndex(where: { $0.streamUrl == episode.streamUrl }), i + 1 < all.count {
            let n = all[i + 1]
            next = { [weak self] in self?.playEpisode(series, n, fromStart: true) }
        }
        start(record, fromStart: fromStart, next: next, alternates: episode.alternates)
    }

    func resume(_ p: WatchProgress) {
        var r = p
        r.updatedAt = Date()
        start(r, fromStart: false)
    }

    private func start(_ record: WatchProgress, fromStart: Bool, next: (() -> Void)? = nil, alternates: [String] = []) {
        vodPlayback = VodPlayback(record: record, start: !fromStart && record.resumable ? record.position : 0, next: next, alternates: alternates)
    }

    func saveProgress(position: Double, duration: Double) {
        guard var playback = vodPlayback, position.isFinite, duration.isFinite else { return }
        playback.record.position = position
        playback.record.duration = duration
        playback.record.updatedAt = Date()
        vodPlayback = playback
        progress = [playback.record] + progress.filter { $0.streamUrl != playback.record.streamUrl }
        Store.progress = progress
    }

    func stopVod() { vodPlayback = nil }
}
