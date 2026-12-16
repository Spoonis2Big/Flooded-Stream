import Foundation

public enum VodKind: String, Codable, Sendable, CaseIterable {
    case movie = "Movie"
    case series = "Series"
}

public struct VodCategory: Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// A movie or a series in the on-demand library.
public struct VodItem: Hashable, Sendable, Identifiable {
    public var kind: VodKind
    public var id: String
    public var name: String
    public var posterUrl: String?
    public var categoryId: String?
    public var rating: Double?
    public var year: Int?
    public var added: Date?
    /// Movies only; series are played per episode.
    public var streamUrl: String?
    /// Other versions: stream URLs of a movie, ids of a series.
    public var alternates: [String]
    /// Other categories a merged movie or series was listed in.
    public var moreCategoryIds: [String]

    public init(kind: VodKind, id: String, name: String, posterUrl: String? = nil, categoryId: String? = nil,
                rating: Double? = nil, year: Int? = nil, added: Date? = nil, streamUrl: String? = nil,
                alternates: [String] = [], moreCategoryIds: [String] = []) {
        self.kind = kind
        self.id = id
        self.name = name
        self.posterUrl = posterUrl
        self.categoryId = categoryId
        self.rating = rating
        self.year = year
        self.added = added
        self.streamUrl = streamUrl
        self.alternates = alternates
        self.moreCategoryIds = moreCategoryIds
    }

    /// Every category the item is listed in.
    public var categoryIds: [String] { (categoryId.map { [$0] } ?? []) + moreCategoryIds }

    /// A movie's preferred stream first, then its other versions.
    public var streamUrls: [String] { streamUrl.map { [$0] + alternates } ?? [] }

    public var ratingText: String? {
        guard let rating, rating > 0 else { return nil }
        return "★ " + String(format: "%.1f", rating)
    }

    public var subtitle: String? {
        let parts = [year.map(String.init), ratingText].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: "  ·  ")
    }
}

public struct VodCatalog: Sendable {
    public var categories: [VodCategory]
    public var items: [VodItem]
    public init(categories: [VodCategory], items: [VodItem]) {
        self.categories = categories
        self.items = items
    }
    public static let empty = VodCatalog(categories: [], items: [])

    /// The catalog as the apps show it: look-alike categories merged (see `CategoryRules.families`), categories A–Z,
    /// those in `hidden` (category ids) left out with the items listed only there, and items newest first.
    public func tidied(hidden: Set<String> = []) -> VodCatalog {
        let names = CategoryRules.families(categories.map(\.name))
        var canonical: [String: String] = [:] // category id -> the id its family is shown under
        var firstOfFamily: [String: String] = [:] // family name -> first id
        var merged: [VodCategory] = []
        for c in categories {
            let name = names[c.name] ?? c.name
            if let first = firstOfFamily[name] {
                canonical[c.id] = first
            } else {
                firstOfFamily[name] = c.id
                canonical[c.id] = c.id
                merged.append(VodCategory(id: c.id, name: name))
            }
        }
        let shown = merged.filter { !hidden.contains($0.id) }
        let list = items.compactMap { item -> VodItem? in
            var ids = item.categoryIds.map { canonical[$0] ?? $0 }.uniqued()
            if !hidden.isEmpty {
                let before = ids.count
                ids = ids.filter { !hidden.contains($0) }
                if before > 0 && ids.isEmpty { return nil }
            }
            var i = item
            i.categoryId = ids.first
            i.moreCategoryIds = Array(ids.dropFirst())
            return i
        }
        return VodCatalog(categories: CategoryRules.sortedAZ(shown, by: \.name), items: CategoryRules.newestFirst(list))
    }

    /// Categories that `tidied(hidden:)` would leave out, merged and A–Z, for the settings screen.
    public func hiddenCategories(_ hidden: Set<String>) -> [VodCategory] {
        CategoryRules.sortedAZ(VodCatalog(categories: categories, items: []).tidied().categories.filter { hidden.contains($0.id) }, by: \.name)
    }
}

public struct Episode: Hashable, Sendable, Identifiable {
    public var id: String
    public var season: Int
    public var number: Int
    public var title: String
    public var streamUrl: String
    public var plot: String?
    public var duration: String?
    public var imageUrl: String?
    /// Other versions of the same episode, tried in order when `streamUrl` fails.
    public var alternates: [String]

    public init(id: String, season: Int, number: Int, title: String, streamUrl: String,
                plot: String? = nil, duration: String? = nil, imageUrl: String? = nil, alternates: [String] = []) {
        self.id = id
        self.season = season
        self.number = number
        self.title = title
        self.streamUrl = streamUrl
        self.plot = plot
        self.duration = duration
        self.imageUrl = imageUrl
        self.alternates = alternates
    }

    public var streamUrls: [String] { [streamUrl] + alternates }

    public var label: String { String(format: "S%02dE%02d", season, number) }
}

public struct Season: Hashable, Sendable, Identifiable {
    public var number: Int
    public var name: String
    public var episodes: [Episode]
    public var id: Int { number }
    public init(number: Int, name: String, episodes: [Episode]) {
        self.number = number
        self.name = name
        self.episodes = episodes
    }
}

/// Extra information loaded when a movie or series is opened.
public struct VodDetails: Hashable, Sendable {
    public var plot: String?
    public var genre: String?
    public var cast: String?
    public var director: String?
    public var duration: String?
    public var releaseDate: String?
    public var backdropUrl: String?
    public var seasons: [Season]
    /// From TMDB, when the provider has none.
    public var posterUrl: String?
    public var rating: Double?
    public var year: Int?

    public init(plot: String? = nil, genre: String? = nil, cast: String? = nil, director: String? = nil, duration: String? = nil,
                releaseDate: String? = nil, backdropUrl: String? = nil, seasons: [Season] = []) {
        self.plot = plot
        self.genre = genre
        self.cast = cast
        self.director = director
        self.duration = duration
        self.releaseDate = releaseDate
        self.backdropUrl = backdropUrl
        self.seasons = seasons
    }

    public static let none = VodDetails()
}

/// Where movies and series come from: an Xtream Codes account, or the M3U playlist itself.
public protocol VodLibrary: Sendable {
    func load(_ kind: VodKind) async throws -> VodCatalog
    func details(_ item: VodItem) async throws -> VodDetails
}

public enum VodText {
    private static let yearInName = try! NSRegularExpression(pattern: #"[(\[]((19|20)\d\d)[)\]]"#)

    /// Year from a release date ("2019-05-01") or, failing that, from the title ("Movie (2019)").
    public static func year(name: String?, releaseDate: String? = nil) -> Int? {
        if let r = releaseDate, r.count >= 4, let y = Int(r.prefix(4)), (1901...2099).contains(y) { return y }
        guard let name else { return nil }
        let ns = name as NSString
        guard let m = yearInName.firstMatch(in: name, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return Int(ns.substring(with: m.range(at: 1)))
    }
}

extension Array {
    /// Groups by key, keeping the order in which keys first appear (like Kotlin's groupBy).
    func orderedGroups<K: Hashable>(by key: (Element) -> K) -> [(key: K, values: [Element])] {
        var order: [K] = []
        var map: [K: [Element]] = [:]
        for e in self {
            let k = key(e)
            if map[k] == nil { order.append(k) }
            map[k, default: []].append(e)
        }
        return order.map { ($0, map[$0]!) }
    }
}
