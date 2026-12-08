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

/// One of Movies / Series, loaded when first shown.
struct VodSection {
    var loading = false
    var catalog: VodCatalog?
    var error: String?

    func categoryName(_ id: String?) -> String? {
        guard let id else { return nil }
        return catalog?.categories.first { $0.id == id }?.name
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
}

/// A movie or episode being played. `record` is saved as the position moves.
struct VodPlayback: Identifiable {
    let id = UUID()
    var record: WatchProgress
    var start: Double
    var next: (() -> Void)?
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

    /// Movies / Series exist for this source (an Xtream login, or VOD entries in the playlist).
    var vodAvailable = false
    var movies = VodSection()
    var series = VodSection()
    var details: DetailsState?
    var progress: [WatchProgress]
    var vodFavorites: Set<String>
    var vodPlayback: VodPlayback?

    var selectedTab = MainTab.home
    /// Ticks every 30 s, so "on now" and progress bars move.
    var now = Date()

    private let http: HTTP
    private let loader: SourceLoader
    @ObservationIgnored private var vodLibrary: (any VodLibrary)?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var vodTasks: [VodKind: Task<Void, Never>] = [:]
    @ObservationIgnored private var detailsTask: Task<Void, Never>?

    init(preview: Bool = false) {
        let http = HTTP()
        self.http = http
        loader = SourceLoader(http: http)
        settings = preview ? SourceSettings() : Store.source
        favorites = preview ? [] : Store.favorites
        recentChannelUrls = preview ? [] : Store.recentChannels
        progress = preview ? [] : Store.progress
        vodFavorites = preview ? [] : Store.vodFavorites
        guard !preview else { return }
        if settings.isConfigured { load() }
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

    private func load() {
        loadTask?.cancel()
        vodTasks.values.forEach { $0.cancel() }
        vodTasks = [:]
        let s = settings
        loadTask = Task { [weak self] in
            guard let self else { return }
            loading = true
            error = nil
            guideError = nil
            do {
                let (live, playlistLibrary) = PlaylistLibrary.split(try await loader.loadPlaylist(s.playlistSource))
                if let account = s.account {
                    vodLibrary = XtreamLibrary(http: http, account: account)
                } else if !playlistLibrary.isEmpty {
                    vodLibrary = playlistLibrary
                } else {
                    vodLibrary = nil
                }
                vodAvailable = vodLibrary != nil
                movies = VodSection()
                series = VodSection()
                catalog = ChannelCatalog(live)
                epg = .empty
                loading = false
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                loading = false
                self.error = error.localizedDescription
                return
            }

            // The guide comes second: channels are usable while it loads, and a guide failure isn't fatal.
            guard let guide = s.guideSource else { return }
            do {
                let start = Date()
                epg = try await loader.loadGuide(guide, from: start.addingTimeInterval(-2 * 3600), until: start.addingTimeInterval(24 * 3600))
            } catch is CancellationError {
            } catch {
                if !Task.isCancelled { guideError = "TV guide couldn't be loaded: \(error.localizedDescription)" }
            }
        }
    }

    // MARK: live TV

    var categories: [ChannelCategory] { catalog.categories(favorites: favorites) }

    func categoryName(_ id: String) -> String { categories.first { $0.id == id }?.name ?? "TV Guide" }

    /// Channels watched recently, newest first, for Continue Watching.
    var recentChannels: [Channel] {
        let byUrl = Dictionary(catalog.channels.map { ($0.streamUrl, $0) }, uniquingKeysWith: { a, _ in a })
        return recentChannelUrls.compactMap { byUrl[$0] }
    }

    var favoriteChannels: [Channel] { catalog.channels(in: ChannelCategory.favorites, favorites: favorites) }

    func isFavorite(_ c: Channel) -> Bool { favorites.contains(c.streamUrl) }

    func toggleFavorite(_ c: Channel) {
        if favorites.contains(c.streamUrl) { favorites.remove(c.streamUrl) } else { favorites.insert(c.streamUrl) }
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
                self?.setSection(kind, VodSection(catalog: catalog))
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
        detailsTask = Task { [weak self] in
            do {
                let d = try await library.details(item)
                if self?.details?.item == item { self?.details = DetailsState(item: item, loading: false, details: d) }
            } catch is CancellationError {
            } catch {
                if self?.details?.item == item { self?.details = DetailsState(item: item, loading: false, error: error.localizedDescription) }
            }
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
        start(record, fromStart: fromStart)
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
        start(record, fromStart: fromStart, next: next)
    }

    func resume(_ p: WatchProgress) {
        var r = p
        r.updatedAt = Date()
        start(r, fromStart: false)
    }

    private func start(_ record: WatchProgress, fromStart: Bool, next: (() -> Void)? = nil) {
        vodPlayback = VodPlayback(record: record, start: !fromStart && record.resumable ? record.position : 0, next: next)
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
