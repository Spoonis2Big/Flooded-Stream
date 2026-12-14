import Foundation

/// Movies and series found inside an M3U playlist. Xtream-style playlists put on-demand entries at
/// …/movie/… and …/series/… URLs; episodes are grouped into shows by "S01E02"-style names.
public struct PlaylistLibrary: VodLibrary {
    private let movies: [Channel]
    private let episodes: [Channel]
    private let episodesByShow: [String: [Episode]]

    public init(movies: [Channel], episodes: [Channel]) {
        self.movies = movies
        self.episodes = episodes
        var byShow: [String: [Episode]] = [:]
        for (index, c) in episodes.enumerated() {
            let p = Self.parseEpisode(TitleCleaner.clean(c.originalName).title)
            // No "S01E02": a one-episode show, named as it is.
            let number = p.episode == 0 ? index + 1 : p.episode
            let title = p.episode == 0 ? p.show : p.title
            let ep = Episode(id: c.streamUrl, season: p.season, number: number,
                             title: title.isBlank ? "Episode \(number)" : title, streamUrl: c.streamUrl, imageUrl: c.logoUrl)
            byShow[p.show.lowercased(), default: []].append(ep)
        }
        episodesByShow = byShow.mapValues(Duplicates.mergeEpisodes)
    }

    public var isEmpty: Bool { movies.isEmpty && episodes.isEmpty }

    public func load(_ kind: VodKind) async throws -> VodCatalog {
        kind == .movie ? movieCatalog() : seriesCatalog()
    }

    public func details(_ item: VodItem) async throws -> VodDetails {
        guard item.kind == .series else { return .none }
        let seasons = Dictionary(grouping: episodesByShow[item.id] ?? [], by: \.season)
            .sorted { $0.key < $1.key }
            .map { Season(number: $0.key, name: "Season \($0.key)", episodes: $0.value.stableSorted { $0.number < $1.number }) }
        return VodDetails(seasons: seasons)
    }

    private func movieCatalog() -> VodCatalog {
        VodCatalog(
            categories: Self.categories(of: movies),
            items: Duplicates.mergeVod(movies.map {
                VodItem(kind: .movie, id: $0.streamUrl, name: $0.name, posterUrl: $0.logoUrl, categoryId: $0.group,
                        year: TitleCleaner.clean($0.originalName).year ?? VodText.year(name: $0.originalName), streamUrl: $0.streamUrl)
            })
        )
    }

    private func seriesCatalog() -> VodCatalog {
        VodCatalog(
            categories: Self.categories(of: episodes),
            items: episodes.orderedGroups(by: Self.showKey).map { key, group in
                let first = group[0]
                let clean = TitleCleaner.clean(first.originalName)
                return VodItem(kind: .series, id: key, name: Self.parseEpisode(clean.title).show, posterUrl: first.logoUrl,
                               categoryId: first.group, year: clean.year ?? VodText.year(name: first.originalName),
                               moreCategoryIds: group.compactMap(\.group).uniqued().filter { $0 != first.group })
            }
        )
    }

    public struct ParsedEpisode: Equatable {
        public var show: String
        public var season: Int
        public var episode: Int
        public var title: String
    }

    // show, season, episode, title
    private static let episodePattern = try! NSRegularExpression(
        pattern: #"^(.+?)[\s._\-:]*S(\d{1,2})[\s._\-]*E(\d{1,3})\b[\s._\-:]*(.*)$"#, options: [.caseInsensitive])

    /// Splits a playlist into live channels and on-demand entries. Live channels listed twice are merged.
    public static func split(_ channels: [Channel]) -> (live: [Channel], library: PlaylistLibrary) {
        var live: [Channel] = []
        var movies: [Channel] = []
        var episodes: [Channel] = []
        for c in channels {
            switch classify(c.streamUrl) {
            case .movie: movies.append(c)
            case .series: episodes.append(c)
            case nil: live.append(c)
            }
        }
        return (Duplicates.mergeChannels(live), PlaylistLibrary(movies: movies, episodes: episodes))
    }

    public static func classify(_ url: String) -> VodKind? {
        guard let comps = URLComponents(string: url), comps.scheme != nil else { return nil }
        let path = comps.path.lowercased()
        if path.contains("/movie/") { return .movie }
        if path.contains("/series/") { return .series }
        return nil
    }

    /// "Show Name S02 E05 Title" → ("Show Name", 2, 5, "Title"). Unmatched names are one-episode shows.
    public static func parseEpisode(_ name: String) -> ParsedEpisode {
        let text = name.trimmed
        let ns = text as NSString
        guard let m = episodePattern.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else {
            return ParsedEpisode(show: text, season: 1, episode: 0, title: "")
        }
        func group(_ i: Int) -> String { ns.substring(with: m.range(at: i)) }
        return ParsedEpisode(
            show: group(1).trimmingCharacters(in: CharacterSet(charactersIn: " -._:")),
            season: Int(group(2)) ?? 1,
            episode: Int(group(3)) ?? 0,
            title: group(4).trimmed
        )
    }

    /// Episodes are grouped by the cleaned show name, so "EN - Show (2019) S01E01" and "Show S01E02" match.
    private static func showKey(_ episode: Channel) -> String {
        parseEpisode(TitleCleaner.clean(episode.originalName).title).show.lowercased()
    }

    private static func categories(of entries: [Channel]) -> [VodCategory] {
        entries.compactMap(\.group).uniqued().map { VodCategory(id: $0, name: $0) }
    }
}

extension Array {
    /// Swift's sort isn't guaranteed stable; ties keep their original order here.
    func stableSorted(by less: (Element, Element) -> Bool) -> [Element] {
        enumerated().sorted { a, b in
            less(a.element, b.element) || (!less(b.element, a.element) && a.offset < b.offset)
        }.map(\.element)
    }
}
