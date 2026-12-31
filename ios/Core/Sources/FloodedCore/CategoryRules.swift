import Foundation

/// How categories are scaled back and ordered, the same in every Flooded Stream app (tested against
/// samples/category-cases.tsv):
///
/// - **Look-alikes merge.** Groups that differ only by tags like HD, 4K, HEVC, Backup or VIP ("Sports",
///   "Sports HD", "Sports (Backup)") become one, named after the plain one when the playlist has it.
///   A group with no look-alike keeps its name.
/// - **Sections.** Live TV groups are folded by keyword into broad sections (Sports, News, Kids…). With several
///   countries the country stays in front ("US · Sports"). A group that matches no keyword stands on its own.
/// - **A–Z.** Categories sort by name, ignoring case and a leading "The", with numbers in number order.
public enum CategoryRules {
    /// Tags that don't make a category different. Compared upper-cased, without surrounding brackets.
    static let noiseWords: Set<String> = [
        "8K", "4K", "UHD", "FHD", "HD", "SD", "HEVC", "H265", "H.265", "H264", "H.264", "RAW",
        "BACKUP", "BACKUPS", "VIP", "PREMIUM", "ALT", "MULTI", "HQ", "LQ", "50FPS", "60FPS", "FPS",
    ]

    /// The name without its tags: "Sports HD (Backup)" → "Sports". Empty when it is all tags.
    public static func plain(_ name: String) -> String {
        var words = name.split(whereSeparator: \.isWhitespace).filter { word in
            !noiseWords.contains(word.trimmingCharacters(in: CharacterSet(charactersIn: "[](){}")).uppercased())
        }.map(String.init)
        while let last = words.last, ["-", "|", "/", "·", ":"].contains(last) { words.removeLast() }
        return words.joined(separator: " ")
    }

    /// What decides that two groups are look-alikes.
    static func familyKey(_ name: String) -> String {
        let p = plain(name)
        return (p.isEmpty ? name : p).lowercased()
    }

    /// The name each group is shown under once look-alikes are merged, keyed by the group's own name.
    /// Groups without a look-alike map to themselves.
    public static func families<S: Sequence>(_ groups: S) -> [String: String] where S.Element == String {
        var members: [String: [String]] = [:]
        var order: [String] = []
        for g in groups {
            let key = familyKey(g)
            if members[key] == nil { order.append(key) }
            if members[key]?.contains(g) != true { members[key, default: []].append(g) }
        }
        var result: [String: String] = [:]
        for key in order {
            let list = members[key]!
            if list.count == 1 {
                result[list[0]] = list[0]
                continue
            }
            // The plain one if the playlist has it, else the first one without its tags.
            let name = list.first { plain($0) == $0 } ?? plain(list[0]).nonEmpty ?? list[0]
            for g in list { result[g] = name }
        }
        return result
    }

    // MARK: sections

    /// Section names and the words that put a group in them, checked in this order.
    static let sections: [(name: String, words: Set<String>)] = [
        ("Kids", ["kids", "kid", "children", "childrens", "cartoon", "cartoons", "junior", "family", "infantil"]),
        ("Sports", ["sport", "sports", "nfl", "nba", "mlb", "nhl", "mls", "wnba", "ncaa", "ncaaf", "ncaab", "football", "soccer",
                    "basketball", "baseball", "hockey", "golf", "tennis", "cricket", "rugby", "boxing", "ufc", "wwe", "aew",
                    "mma", "racing", "motorsport", "motorsports", "f1", "nascar", "ppv", "epl", "laliga", "bundesliga",
                    "espn", "bein", "dazn", "olympics", "deportes", "deporte"]),
        ("News", ["news", "weather", "business", "politics", "noticias"]),
        ("Movies", ["movie", "movies", "cinema", "film", "films", "hbo", "cinemax", "showtime", "starz", "epix", "mgm",
                    "peliculas", "cine"]),
        ("Music", ["music", "radio", "mtv", "musica"]),
        ("Documentaries", ["documentary", "documentaries", "docs", "nature", "history", "science", "discovery", "education",
                           "educational"]),
        ("Local", ["local", "locals", "regional", "abc", "cbs", "nbc", "fox", "pbs", "cw"]),
        ("Religion", ["religion", "religious", "faith", "christian", "islamic", "gospel"]),
        ("Entertainment", ["entertainment", "general", "variety", "drama", "comedy", "lifestyle", "reality", "shows", "24/7"]),
    ]

    /// The broad sections, without a country, in the order they are offered.
    public static let sectionNames: [String] = sections.map(\.name)

    /// The country in front of a group or section ("UK" for "UK · Sports"), or nil.
    public static func country(_ name: String) -> String? {
        name.range(of: " · ").flatMap { String(name[..<$0.lowerBound]).nonEmpty }
    }

    /// The section a live TV group belongs in ("Sports", or "US · Sports" when the group has a country in front), or
    /// nil when no keyword matches.
    public static func section(_ group: String) -> String? {
        var country: String?
        var body = Substring(group)
        if let dot = group.range(of: " · ") {
            country = String(group[..<dot.lowerBound])
            body = group[dot.upperBound...]
        }
        let lower = body.lowercased()
        var words = Set(lower.split { !($0.isLetter || $0.isNumber) }.map(String.init))
        if lower.contains("24/7") { words.insert("24/7") }
        guard let found = sections.first(where: { !$0.words.isDisjoint(with: words) }) else { return nil }
        return country.map { "\($0) · \(found.name)" } ?? found.name
    }

    // MARK: order

    /// Sort key for A–Z: case ignored, a leading "The " ignored, numbers compared as numbers.
    public static func sortKey(_ name: String) -> String {
        var s = name.trimmed.lowercased()
        if s.hasPrefix("the ") { s.removeFirst(4) }
        var out = ""
        var digits = ""
        for c in s {
            if c.isASCII && c.isNumber {
                digits.append(c)
                continue
            }
            if !digits.isEmpty { out += String(repeating: "0", count: max(0, 8 - digits.count)) + digits; digits = "" }
            out.append(c)
        }
        if !digits.isEmpty { out += String(repeating: "0", count: max(0, 8 - digits.count)) + digits }
        return out
    }

    /// `items` A–Z by `name`; ties keep their order.
    public static func sortedAZ<T>(_ items: [T], by name: (T) -> String) -> [T] {
        items.map { (sortKey(name($0)), $0) }.enumerated()
            .sorted { a, b in a.element.0 != b.element.0 ? a.element.0 < b.element.0 : a.offset < b.offset }
            .map(\.element.1)
    }

    /// Movies and series newest first; those without a date keep their order after the dated ones.
    public static func newestFirst(_ items: [VodItem]) -> [VodItem] {
        items.enumerated().sorted { a, b in
            switch (a.element.added, b.element.added) {
            case let (x?, y?) where x != y: return x > y
            case (.some, nil): return true
            case (nil, .some): return false
            default: return a.offset < b.offset
            }
        }.map(\.element)
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
