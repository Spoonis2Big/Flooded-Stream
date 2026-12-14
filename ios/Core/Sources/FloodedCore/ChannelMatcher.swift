import Foundation

/// Finds which of a list of channels (from a TV guide or a channel directory) a playlist channel is: by its id
/// written another way ("SkyAtlantic.uk" for "Sky Atlantic"), by a US station's call sign ("(KCAL)"), or by name.
/// A match is only made when exactly one channel fits, after narrowing by country and network.
///
/// `strict` is for big, worldwide lists: a match also needs the playlist channel's country to agree with the id's
/// (a channel with no known country gets no match).
struct ChannelMatcher: Sendable {
    private let strict: Bool
    private var byId: [String: GuideChannel] = [:]
    private var byIdKey: [String: [String]] = [:]
    private var byNameKey: [String: [String]] = [:]
    private var byCallSign: [String: [String]] = [:]

    init(_ channels: [GuideChannel], strict: Bool = false) {
        self.strict = strict
        for channel in channels {
            let id = channel.id
            if byId[id.lowercased()] != nil { continue }
            byId[id.lowercased()] = channel
            let plain = Self.withoutCountry(id)
            Self.add(&byIdKey, Duplicates.key(plain), id)
            Self.add(&byNameKey, Self.nameKey(plain), id)
            Self.callSigns(id).forEach { Self.add(&byCallSign, $0, id) }
            for name in channel.names {
                Self.add(&byNameKey, Self.nameKey(name), id)
                Self.callSigns(name).forEach { Self.add(&byCallSign, $0, id) }
            }
        }
    }

    /// The id of the one channel that fits, or nil.
    func find(_ channel: Channel) -> String? {
        let country = Self.countryOf(channel)
        if strict && country == nil { return nil }
        let network = Self.firstWord(channel.name)
        let tries: [() -> [String]] = [
            { channel.tvgId.map { lookup(byIdKey, Duplicates.key(Self.withoutCountry($0))) } ?? [] },
            { (Self.callSigns(channel.originalName) + Self.callSigns(channel.tvgId)).flatMap { lookup(byCallSign, $0) } },
            { lookup(byNameKey, Self.nameKey(channel.originalName)) + lookup(byNameKey, Self.nameKey(channel.name)) },
            { lookup(byNameKey, Self.nameKey(channel.tvgName)) },
        ]
        for candidates in tries {
            var seen = Set<String>()
            let ids = candidates().filter { seen.insert($0.lowercased()).inserted }
            if let id = pick(ids, country, network) { return id }
        }
        return nil
    }

    /// The one candidate, narrowed by country and then by network name ("FOX" in "FOX 40 …") if needed.
    private func pick(_ candidates: [String], _ country: String?, _ network: String?) -> String? {
        func isLocal(_ id: String) -> Bool { Self.countryOfId(id)?.lowercased() == country?.lowercased() }
        var ids = strict ? candidates.filter(isLocal) : candidates
        if ids.count <= 1 { return ids.first }
        if country != nil {
            let local = ids.filter(isLocal)
            if local.count == 1 { return local[0] }
            if local.count > 1 { ids = local }
        }
        if let network {
            let named = ids.filter { id in namesOf(id).contains { Self.firstWord($0) == network } }
            if named.count == 1 { return named[0] }
        }
        return nil
    }

    private func namesOf(_ id: String) -> [String] {
        // "loc.FOX (WTWC-DT2) …" → "FOX (WTWC-DT2) …"
        let plain = Self.idPrefix.replace(in: Self.withoutCountry(id)) { _ in "" }
        return [plain] + (byId[id.lowercased()]?.names ?? [])
    }

    private func lookup(_ map: [String: [String]], _ key: String) -> [String] { key.isEmpty ? [] : map[key] ?? [] }

    private static func add(_ map: inout [String: [String]], _ key: String, _ id: String) {
        guard !key.isEmpty, map[key]?.contains(id) != true else { return }
        map[key, default: []].append(id)
    }

    /// "KCAL" in "CBS 9 Los Angeles CA (KCAL)", "loc.FOX (WTWC-DT2) Tallahassee, FL" or "KCAL.us".
    private static let callSign = Pattern(#"(?:\(|^|\.)([KW][A-Z]{2,3})(?:-[A-Z0-9]+)?(?:\)|\.[a-z]{2}$|$)"#)
    /// A two-letter country at either end of an id: "SkyAtlantic.uk", "uk.Eurosport 1".
    private static let idCountry = Pattern(#"^([a-zA-Z]{2})\.|\.([a-zA-Z]{2})$"#)
    /// A provider's own lower-case prefix on a guide id: "loc." in "loc.FOX (WTWC-DT2) Tallahassee, FL".
    private static let idPrefix = Pattern(#"^[a-z]{2,4}\."#)

    /// A name as a key: cleaned ("US: ESPN HD" → "ESPN"), then letters and digits only.
    private static func nameKey(_ name: String?) -> String {
        name.nonBlank.map { Duplicates.key(TitleCleaner.clean($0).title) } ?? ""
    }

    private static func callSigns(_ s: String?) -> [String] { s.map { callSign.all(in: $0).map { $0[1] } } ?? [] }

    private static func withoutCountry(_ id: String) -> String { idCountry.replace(in: id) { _ in "" } }

    private static func countryOfId(_ id: String) -> String? { idCountry.first(in: id).flatMap { $0.groups[1] ?? $0.groups[2] } }

    /// From the guide id, the provider's name ("UK| …"), or the group ("UK · Sports"), as ids write it.
    private static func countryOf(_ channel: Channel) -> String? {
        if let c = channel.tvgId.flatMap(countryOfId) { return c }
        if let c = TitleCleaner.clean(channel.originalName).country { return twoLetter(c) }
        guard let group = channel.group, group.dropFirst(2).hasPrefix(" · ") else { return nil }
        return twoLetter(String(group.prefix(2)))
    }

    /// Guide ids use "uk" and two-letter codes; playlists also write "GB", "USA", "CAN" …
    private static func twoLetter(_ code: String) -> String? {
        let c = code.uppercased()
        return ["GB": "UK", "USA": "US", "CAN": "CA", "AUS": "AU", "IND": "IN"][c] ?? (c.count == 2 ? c : nil)
    }

    private static func firstWord(_ name: String) -> String? {
        guard let word = TitleCleaner.clean(name).title.split(separator: " ").first else { return nil }
        return Optional(Duplicates.key(String(word))).nonBlank
    }
}
