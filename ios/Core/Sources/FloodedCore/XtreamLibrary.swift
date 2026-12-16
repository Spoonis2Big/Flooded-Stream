import Foundation

/// Movies and series from an Xtream Codes account's player_api.php.
public struct XtreamLibrary: VodLibrary {
    private let http: HTTP
    private let account: XtreamAccount

    public init(http: HTTP, account: XtreamAccount) {
        self.http = http
        self.account = account
    }

    public func load(_ kind: VodKind) async throws -> VodCatalog {
        let (catAction, itemAction) = kind == .movie ? ("get_vod_categories", "get_vod_streams") : ("get_series_categories", "get_series")
        async let cats = http.data(account.apiUrl(catAction))
        async let items = http.data(account.apiUrl(itemAction))
        let itemsJson = XtreamParser.parse(try await items)
        return VodCatalog(
            categories: XtreamParser.categories(XtreamParser.parse(try await cats)),
            items: Duplicates.mergeVod(kind == .movie ? XtreamParser.movies(itemsJson, account: account) : XtreamParser.series(itemsJson))
        )
    }

    public func details(_ item: VodItem) async throws -> VodDetails {
        if item.kind == .movie {
            return XtreamParser.movieDetails(XtreamParser.parse(try await http.data(account.apiUrl("get_vod_info", extra: "&vod_id=\(XtreamAccount.escape(item.id))"))))
        }
        // A merged series lists its other versions' ids: use the first one that has episodes.
        var first: VodDetails?
        for id in [item.id] + item.alternates {
            let details: VodDetails
            do {
                let data = try await http.data(account.apiUrl("get_series_info", extra: "&series_id=\(XtreamAccount.escape(id))"))
                details = XtreamParser.seriesDetails(XtreamParser.parse(data), account: account)
            } catch {
                if error is CancellationError || id == item.id { throw error }
                continue // a backup version failed: keep what we have
            }
            if !details.seasons.isEmpty { return details }
            first = first ?? details
        }
        return first ?? .none
    }
}

/// Parses Xtream API responses. Panels differ a lot (numbers sent as strings, "" instead of null,
/// arrays instead of objects), so every read is defensive. Port of FadedStreamz.Core.XtreamParser.
public enum XtreamParser {
    public static func parse(_ data: Data) -> Any? {
        try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    public static func parse(_ text: String) -> Any? { parse(Data(text.utf8)) }

    public static func categories(_ root: Any?) -> [VodCategory] {
        let categories = array(root).compactMap { c in
            str(c, "category_id").map { VodCategory(id: $0, name: str(c, "category_name") ?? "Other") }
        }
        let names = TitleCleaner.cleanGroups(categories.map(\.name))
        return categories.map { VodCategory(id: $0.id, name: names[$0.name] ?? $0.name) }
    }

    /// Live channels from get_live_streams, grouped by get_live_categories, in the shape M3UParser gives (names tidied,
    /// the provider's name kept as rawName). Channels keep the order of their categories, as the provider lists them;
    /// channels in no known category come last. Same as the Roku app's fsXtreamLiveChannels.
    /// `streamBase` is where the panel streams from, when its login answer says (see `streamBase(_:)`); each channel
    /// gets the other addresses it may be served at as alternates.
    public static func liveChannels(_ streams: Any?, categories: Any?, account: XtreamAccount, streamBase: String? = nil) -> [Channel] {
        let groups = Self.categories(categories)
        let names = Dictionary(groups.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        var byCategory: [String: [Channel]] = [:]
        var loose: [Channel] = []
        for s in array(streams) {
            guard let id = str(s, "stream_id") else { continue }
            let raw = str(s, "name") ?? ""
            var name = TitleCleaner.fixCaps(TitleCleaner.clean(raw).display)
            if name.isEmpty { name = raw.isEmpty ? "Untitled" : raw }
            let categoryId = str(s, "category_id")
            let group = categoryId.flatMap { names[$0] }
            let channel = Channel(name: name, streamUrl: account.liveUrl(id), group: group, logoUrl: url(str(s, "stream_icon")),
                                  tvgId: str(s, "epg_channel_id"), rawName: raw.isEmpty || raw == name ? nil : raw,
                                  alternates: account.liveAlternates(id, streamBase: streamBase))
            if let categoryId, group != nil { byCategory[categoryId, default: []].append(channel) } else { loose.append(channel) }
        }
        return groups.flatMap { byCategory.removeValue(forKey: $0.id) ?? [] } + loose
    }

    /// The host the panel streams from, from player_api.php's server_info ("http://cdn.example.com:8080"), or nil.
    public static func streamBase(_ login: Any?) -> String? {
        guard let info = obj(login, "server_info"), let host = str(info, "url") else { return nil }
        let https = str(info, "server_protocol")?.lowercased() == "https"
        let port = https ? str(info, "https_port") : str(info, "port")
        let scheme = https ? "https" : "http"
        if host.contains("://") { return host.hasSuffix("/") ? String(host.dropLast()) : host }
        guard let port, port != (https ? "443" : "80") else { return "\(scheme)://\(host)" }
        return "\(scheme)://\(host):\(port)"
    }

    public static func movies(_ root: Any?, account: XtreamAccount) -> [VodItem] {
        array(root).compactMap { m in
            guard let id = str(m, "stream_id") else { return nil }
            let name = str(m, "name") ?? "Untitled"
            let clean = TitleCleaner.clean(name)
            return VodItem(
                kind: .movie, id: id, name: clean.display,
                posterUrl: url(str(m, "stream_icon", "cover")),
                categoryId: str(m, "category_id"),
                rating: num(m, "rating"),
                year: VodText.year(name: name, releaseDate: str(m, "year", "releaseDate", "releasedate")) ?? clean.year,
                added: unix(m, "added"),
                streamUrl: account.movieUrl(id, ext: str(m, "container_extension"))
            )
        }
    }

    public static func series(_ root: Any?) -> [VodItem] {
        array(root).compactMap { s in
            guard let id = str(s, "series_id") else { return nil }
            let name = str(s, "name") ?? "Untitled"
            let clean = TitleCleaner.clean(name)
            return VodItem(
                kind: .series, id: id, name: clean.display,
                posterUrl: url(str(s, "cover", "stream_icon")),
                categoryId: str(s, "category_id"),
                rating: num(s, "rating"),
                year: VodText.year(name: name, releaseDate: str(s, "releaseDate", "release_date", "year")) ?? clean.year,
                added: unix(s, "last_modified", "added")
            )
        }
    }

    public static func movieDetails(_ root: Any?) -> VodDetails {
        guard let i = obj(root, "info") as? [String: Any] else { return .none } // some panels send "info": []
        return VodDetails(
            plot: str(i, "plot", "description"),
            genre: str(i, "genre"),
            cast: str(i, "cast", "actors"),
            director: str(i, "director"),
            duration: str(i, "duration"),
            releaseDate: str(i, "releasedate", "release_date", "releaseDate"),
            backdropUrl: url(firstOf(i, "backdrop_path") ?? str(i, "movie_image", "cover_big"))
        )
    }

    public static func seriesDetails(_ root: Any?, account: XtreamAccount) -> VodDetails {
        let info = obj(root, "info") as? [String: Any]
        var seasonNames: [Int: String] = [:]
        for s in array(obj(root, "seasons")) {
            if let n = num(s, "season_number").map({ Int($0) }), seasonNames[n] == nil, let name = str(s, "name") {
                seasonNames[n] = name
            }
        }

        // "episodes" is usually { "1": [...], "2": [...] } but some panels send [[...], [...]].
        let lists: [Any]
        switch obj(root, "episodes") {
        case let d as [String: Any]: lists = Array(d.values)
        case let a as [Any]: lists = a
        default: lists = []
        }

        let episodes: [Episode] = lists.flatMap { array($0) }.compactMap { e in
            guard let id = str(e, "id") else { return nil }
            let epInfo = obj(e, "info")
            let number = num(e, "episode_num").map { Int($0) } ?? 0
            return Episode(
                id: id,
                season: num(e, "season").map { Int($0) } ?? 1,
                number: number,
                title: TitleCleaner.episodeTitle(str(e, "title"), number: number),
                streamUrl: account.episodeUrl(id, ext: str(e, "container_extension")),
                plot: epInfo.flatMap { str($0, "plot") },
                duration: epInfo.flatMap { str($0, "duration") },
                imageUrl: epInfo.flatMap { url(str($0, "movie_image")) }
            )
        }

        let seasons = Dictionary(grouping: episodes, by: \.season).sorted { $0.key < $1.key }.map { n, eps in
            Season(number: n, name: seasonNames[n].nonBlank ?? "Season \(n)",
                   episodes: eps.sorted { ($0.number, $0.id) < ($1.number, $1.id) })
        }

        return VodDetails(
            plot: info.flatMap { str($0, "plot") },
            genre: info.flatMap { str($0, "genre") },
            cast: info.flatMap { str($0, "cast") },
            director: info.flatMap { str($0, "director") },
            releaseDate: info.flatMap { str($0, "releaseDate", "release_date") },
            backdropUrl: info.flatMap { url(firstOf($0, "backdrop_path") ?? str($0, "cover")) },
            seasons: seasons
        )
    }

    // MARK: tolerant JSON helpers

    private static func array(_ e: Any?) -> [Any] { e as? [Any] ?? [] }

    private static func obj(_ e: Any?, _ name: String) -> Any? {
        guard let v = (e as? [String: Any])?[name] else { return nil }
        return (v is [String: Any] || v is [Any]) ? v : nil
    }

    private static func scalar(_ v: Any?) -> String? {
        switch v {
        case let s as String: return s
        case let n as NSNumber: return n.stringValue
        default: return nil
        }
    }

    private static func str(_ e: Any?, _ names: String...) -> String? {
        guard let o = e as? [String: Any] else { return nil }
        for name in names {
            if let s = scalar(o[name])?.trimmed, !s.isEmpty { return s }
        }
        return nil
    }

    private static func num(_ e: Any?, _ name: String) -> Double? { str(e, name).flatMap(Double.init) }

    private static func unix(_ e: Any?, _ names: String...) -> Date? {
        guard let o = e as? [String: Any] else { return nil }
        for name in names {
            if let s = scalar(o[name])?.trimmed, !s.isEmpty {
                guard let t = Int64(s), t > 0 else { return nil }
                return Date(timeIntervalSince1970: TimeInterval(t))
            }
        }
        return nil
    }

    /// backdrop_path is an array of URLs on most panels, a plain string on some.
    private static func firstOf(_ e: Any?, _ name: String) -> String? {
        switch (e as? [String: Any])?[name] {
        case let a as [Any]: return a.lazy.compactMap { ($0 as? String).nonBlank }.first
        case let s as String: return s
        default: return nil
        }
    }

    private static func url(_ s: String?) -> String? {
        guard let s, s.lowercased().hasPrefix("http://") || s.lowercased().hasPrefix("https://") else { return nil }
        return s
    }
}
