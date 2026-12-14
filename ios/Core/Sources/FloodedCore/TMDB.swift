import Foundation

/// What TMDB knows about a movie or series. Any field can be missing.
public struct TMDBInfo: Hashable, Sendable {
    public var id: Int
    public var plot: String?
    public var genre: String?
    public var cast: String?
    public var director: String?
    public var duration: String?
    public var releaseDate: String?
    public var posterUrl: String?
    public var backdropUrl: String?
    public var rating: Double?
    public var year: Int?
}

public struct TMDBKeyError: LocalizedError {
    public var errorDescription: String? { "TMDB didn't accept the API key. Check it in Settings." }
}

/// Looks movies and series up on The Movie Database (themoviedb.org) with the user's own free API key.
/// Either kind of key works: the short "API key" or the long "API read access token".
/// Lookups are remembered for as long as the app runs. Port of the Android app's TmdbClient.
public actor TMDBClient {
    public typealias Fetch = @Sendable (_ url: String, _ headers: [String: String]) async throws -> Data
    private static let api = "https://api.themoviedb.org/3"

    private let key: String
    private let language: String
    private let fetch: Fetch
    private var found: [String: TMDBInfo?] = [:]

    public init(key: String, language: String = "en-US", fetch: @escaping Fetch) {
        self.key = key.trimmed
        self.language = language
        self.fetch = fetch
    }

    public init(http: HTTP, key: String, language: String = "en-US") {
        self.init(key: key, language: language) { try await http.data($0, headers: $1) }
    }

    /// The "API read access token" is a long JWT ("eyJ…"); the "API key" is 32 hex characters.
    private var isReadToken: Bool { key.count > 40 && key.hasPrefix("eyJ") }

    /// Finds the best match for a title from the provider, or nil when TMDB has no convincing one.
    public func find(_ kind: VodKind, name: String, year: Int?) async throws -> TMDBInfo? {
        let query = TMDBParser.query(name)
        if query.isEmpty { return nil }
        let cacheKey = "\(kind.rawValue)|\(query)|\(year ?? 0)"
        if let known = found[cacheKey] { return known }
        let info = try await lookUp(kind, query, year) // a failure (no connection, a bad key) is tried again next time
        found.updateValue(info, forKey: cacheKey)
        return info
    }

    private func lookUp(_ kind: VodKind, _ query: String, _ year: Int?) async throws -> TMDBInfo? {
        let type = kind == .movie ? "movie" : "tv"
        let q = XtreamAccount.escape(query)
        var id: Int?
        if let year {
            let yearParam = kind == .movie ? "primary_release_year" : "first_air_date_year"
            id = TMDBParser.bestMatch(try await get("/search/\(type)?query=\(q)&\(yearParam)=\(year)"), query: query, year: year)
        }
        if id == nil { id = TMDBParser.bestMatch(try await get("/search/\(type)?query=\(q)"), query: query, year: year) }
        guard let id else { return nil }
        return TMDBParser.details(try await get("/\(type)/\(id)?append_to_response=credits"), kind: kind)
    }

    private func get(_ path: String) async throws -> Any? {
        var url = "\(Self.api)\(path)&language=\(XtreamAccount.escape(language))"
        if !isReadToken { url += "&api_key=" + XtreamAccount.escape(key) }
        do {
            return XtreamParser.parse(try await fetch(url, isReadToken ? ["Authorization": "Bearer \(key)"] : [:]))
        } catch let e as HTTPError where e.status == 401 {
            throw TMDBKeyError()
        }
    }
}

/// Reads TMDB responses. Port of the Android app's TmdbParser.
public enum TMDBParser {
    static let imageBase = "https://image.tmdb.org/t/p/"
    private static let countrySuffix = Pattern(#"\s*[(\[][A-Za-z]{2,3}[)\]]\s*$"#)

    /// What to search for: the cleaned title without quality, year or country ("The Office (US) HD" → "The Office").
    public static func query(_ name: String) -> String {
        countrySuffix.replace(in: TitleCleaner.clean(name).title) { _ in "" }.trimmed
    }

    /// Picks a search result: the first whose title (or original title) is the same as the query, preferring the
    /// right year. With no title match, a result of the right year in the top three will do. Otherwise none.
    public static func bestMatch(_ search: Any?, query: String, year: Int?) -> Int? {
        let key = Duplicates.key(query)
        var best: (id: Int, score: Int)?
        var index = 0
        for r in list(search, "results") {
            guard let id = int(r, "id") else { continue }
            let sameTitle = ["title", "name", "original_title", "original_name"].contains { str(r, $0).map(Duplicates.key) == key }
            var yearScore = 0
            if let year, let found = yearOf(str(r, "release_date") ?? str(r, "first_air_date")) {
                yearScore = [0: 2, 1: 1][abs(year - found)] ?? -10
            }
            let score = sameTitle ? 3 + yearScore : (yearScore == 2 && index < 3 ? 1 : 0)
            if score > best?.score ?? 0 {
                best = (id, score)
                if score >= 5 { break }
            }
            index += 1
        }
        return best?.id
    }

    public static func details(_ d: Any?, kind: VodKind) -> TMDBInfo {
        let credits = (d as? [String: Any])?["credits"]
        let directors = kind == .movie
            ? list(credits, "crew").filter { str($0, "job") == "Director" }.compactMap { str($0, "name") }.uniqued() : []
        let minutes = kind == .movie ? int(d, "runtime") : (list(d, "episode_run_time").first as? NSNumber)?.intValue
        let date = str(d, kind == .movie ? "release_date" : "first_air_date")
        let average = ((d as? [String: Any])?["vote_average"] as? NSNumber)?.doubleValue ?? 0
        return TMDBInfo(
            id: int(d, "id") ?? 0,
            plot: str(d, "overview"),
            genre: joined(list(d, "genres").compactMap { str($0, "name") }),
            cast: joined(list(credits, "cast").compactMap { str($0, "name") }.prefix(6)),
            director: joined(directors),
            duration: minutes.flatMap { $0 > 0 ? Self.minutes($0) : nil },
            releaseDate: date,
            posterUrl: str(d, "poster_path").map { imageBase + "w500" + $0 },
            backdropUrl: str(d, "backdrop_path").map { imageBase + "w1280" + $0 },
            rating: (int(d, "vote_count") ?? 0) > 0 && average > 0 ? (average * 10).rounded() / 10 : nil,
            year: yearOf(date)
        )
    }

    /// The provider's details, with the blanks filled in from TMDB. The provider's own values win.
    public static func fill(_ details: VodDetails, from info: TMDBInfo?) -> VodDetails {
        guard let info else { return details }
        var d = details
        d.plot = d.plot ?? info.plot
        d.genre = d.genre ?? info.genre
        d.cast = d.cast ?? info.cast
        d.director = d.director ?? info.director
        d.duration = d.duration ?? info.duration
        d.releaseDate = d.releaseDate ?? info.releaseDate
        d.backdropUrl = d.backdropUrl ?? info.backdropUrl
        d.posterUrl = d.posterUrl ?? info.posterUrl
        d.rating = d.rating ?? info.rating
        d.year = d.year ?? info.year
        return d
    }

    /// "1h 52m", "45m".
    static func minutes(_ m: Int) -> String { m >= 60 ? String(format: "%dh %02dm", m / 60, m % 60) : "\(m)m" }

    private static func joined(_ names: some Collection<String>) -> String? { names.isEmpty ? nil : names.joined(separator: ", ") }

    private static func yearOf(_ date: String?) -> Int? {
        guard let date, date.count >= 4, let y = Int(date.prefix(4)), y > 1800 else { return nil }
        return y
    }

    private static func list(_ e: Any?, _ name: String) -> [Any] { (e as? [String: Any])?[name] as? [Any] ?? [] }
    private static func str(_ e: Any?, _ name: String) -> String? { ((e as? [String: Any])?[name] as? String).nonBlank?.trimmed }
    private static func int(_ e: Any?, _ name: String) -> Int? { ((e as? [String: Any])?[name] as? NSNumber)?.intValue }
}
