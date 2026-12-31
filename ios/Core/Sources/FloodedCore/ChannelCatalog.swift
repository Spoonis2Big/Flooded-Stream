import Foundation

/// A category entry: All channels, Favorites, a section (several playlist groups under one heading), or one group.
public struct ChannelCategory: Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var count: Int
    /// The section this group is listed under, or nil for a top-level entry.
    public var parent: String?
    /// A section: its channels are those of the groups under it.
    public var isSection: Bool

    public init(id: String, name: String, count: Int, parent: String? = nil, isSection: Bool = false) {
        self.id = id
        self.name = name
        self.count = count
        self.parent = parent
        self.isSection = isSection
    }

    public static let all = "__all"
    public static let favorites = "__favorites"
    static let sectionPrefix = "__section:"

    /// All channels and Favorites, which can't be hidden.
    public var isBuiltIn: Bool { id == Self.all || id == Self.favorites }
}

/// Groups live channels the way every Flooded Stream app shows them: groups are folded into sections (see
/// `CategoryRules`), and sections and groups are listed A–Z, with channels in the provider's order. Categories in
/// `hidden` (group names or section ids) are left out, and so are their channels, except from Favorites.
///
/// `moved` holds the groups the user put somewhere else: group name → section name, or "" for on its own. It wins over
/// the keyword rules, and a section something was moved to shows even with that one group.
public struct ChannelCatalog: Sendable {
    public static let other = "Other"

    /// The channels shown: those in hidden categories are left out.
    public let channels: [Channel]
    /// Every channel, hidden or not (Favorites and Continue watching keep theirs).
    public let everyChannel: [Channel]
    public let hidden: Set<String>
    public let moved: [String: String]
    /// Top-level entries A–Z: sections and the groups in none.
    private let topLevel: [ChannelCategory]
    /// Section id → its visible groups, A–Z.
    private let children: [String: [ChannelCategory]]
    private let byGroup: [String: [Channel]]
    /// Group → the id of the section it is in, hidden ones too.
    private let sectionOf: [String: String]
    /// Hidden categories this playlist has, A–Z, for the settings screen.
    public let hiddenCategories: [ChannelCategory]

    public init(_ channels: [Channel], hidden: Set<String> = [], moved: [String: String] = [:]) {
        everyChannel = channels
        self.hidden = hidden
        self.moved = moved
        var order: [String] = []
        var groups: [String: [Channel]] = [:]
        for c in channels {
            let g = c.group ?? Self.other
            if groups[g] == nil { order.append(g) }
            groups[g, default: []].append(c)
        }
        byGroup = groups

        // Sections with at least two groups; a lone group stands on its own, unless the user moved it there.
        var sectionGroups: [String: [String]] = [:]
        for g in order { if let s = moved[g] ?? CategoryRules.section(g), !s.isEmpty { sectionGroups[s, default: []].append(g) } }
        sectionGroups = sectionGroups.filter { $0.value.count > 1 || $0.value.contains { moved[$0] != nil } }
        var sectionOf: [String: String] = [:]
        for (s, list) in sectionGroups { for g in list { sectionOf[g] = ChannelCategory.sectionPrefix + s } }

        func isHidden(_ g: String) -> Bool { hidden.contains(g) || sectionOf[g].map(hidden.contains) == true }
        func entry(_ g: String, parent: String?) -> ChannelCategory {
            ChannelCategory(id: g, name: g, count: groups[g]?.count ?? 0, parent: parent)
        }

        var top: [ChannelCategory] = []
        var kids: [String: [ChannelCategory]] = [:]
        var hiddenList: [ChannelCategory] = []
        for g in order where sectionOf[g] == nil {
            if hidden.contains(g) { hiddenList.append(entry(g, parent: nil)) } else { top.append(entry(g, parent: nil)) }
        }
        for (s, list) in sectionGroups {
            let id = ChannelCategory.sectionPrefix + s
            let visible = CategoryRules.sortedAZ(list.filter { !hidden.contains($0) }, by: { $0 }).map { entry($0, parent: id) }
            let section = ChannelCategory(id: id, name: s, count: visible.reduce(0) { $0 + $1.count }, isSection: true)
            hiddenList += list.filter(hidden.contains).map { entry($0, parent: id) }
            if hidden.contains(id) {
                hiddenList.append(section)
            } else if !visible.isEmpty {
                top.append(section)
                kids[id] = visible
            }
        }
        self.sectionOf = sectionOf
        topLevel = CategoryRules.sortedAZ(top, by: \.name)
        children = kids
        hiddenCategories = CategoryRules.sortedAZ(hiddenList, by: \.name)
        self.channels = hidden.isEmpty ? channels : channels.filter { !isHidden($0.group ?? Self.other) }
    }

    public static let empty = ChannelCatalog([])

    /// All channels, Favorites, then the sections and groups A–Z. With `subcategories`, each section is followed by
    /// its groups (their `parent` is set).
    public func categories(favorites: Set<String>, subcategories: Bool = false) -> [ChannelCategory] {
        var list = [ChannelCategory(id: ChannelCategory.all, name: "All channels", count: channels.count),
                    ChannelCategory(id: ChannelCategory.favorites, name: "Favorites", count: everyChannel.filter { $0.isIn(favorites) }.count)]
        for c in topLevel {
            list.append(c)
            if subcategories, c.isSection { list += children[c.id] ?? [] }
        }
        return list
    }

    /// The groups in a section, A–Z (empty for anything else).
    public func subcategories(of id: String) -> [ChannelCategory] { children[id] ?? [] }

    /// The section a group is listed under, if any.
    public func parent(of id: String) -> ChannelCategory? {
        topLevel.first { $0.isSection && children[$0.id]?.contains { $0.id == id } == true }
    }

    // MARK: moving categories

    /// The groups moved with a category: itself, or the groups shown in a section.
    private func groups(of id: String) -> [String] { children[id]?.map(\.id) ?? [id] }

    /// The sections a category can be moved to: the broad ones of its own country, the broad ones without a country,
    /// then the others this playlist has, A–Z. The one it is in and hidden ones are left out.
    public func moveTargets(for id: String) -> [String] {
        let prefix = ChannelCategory.sectionPrefix
        let name = id.hasPrefix(prefix) ? String(id.dropFirst(prefix.count)) : id
        let current = children[id] != nil ? id : sectionOf[id]
        var names: [String] = []
        if let country = CategoryRules.country(name) { names += CategoryRules.sectionNames.map { "\(country) · \($0)" } }
        names += CategoryRules.sectionNames
        names += topLevel.filter(\.isSection).map(\.name)
        var seen = Set<String>()
        return names.filter { seen.insert($0).inserted && prefix + $0 != current && !hidden.contains(prefix + $0) }
    }

    /// True for a group inside a section, which can be taken out to stand on its own.
    public func canStandAlone(_ id: String) -> Bool { children[id] == nil && sectionOf[id] != nil }

    /// True when the user moved this category (or a group in it), so it can go back to where it was sorted by itself.
    public func isMoved(_ id: String) -> Bool { groups(of: id).contains { moved[$0] != nil } }

    /// `from` (`moved`, unless given) once a category is moved to `section` ("": on its own; nil: back to where the rules put it).
    public func afterMoving(_ id: String, to section: String?, from: [String: String]? = nil) -> [String: String] {
        var result = from ?? moved
        for g in groups(of: id) { result[g] = section }
        return result
    }

    public func channels(in categoryId: String, favorites: Set<String>) -> [Channel] {
        switch categoryId {
        case ChannelCategory.all: return channels
        case ChannelCategory.favorites: return everyChannel.filter { $0.isIn(favorites) }
        default:
            if let groups = children[categoryId] { return groups.flatMap { byGroup[$0.id] ?? [] } }
            return hidden.contains(categoryId) ? [] : byGroup[categoryId] ?? []
        }
    }

    /// Channels whose name, or whose programme on now, contains `query`.
    public func search(_ query: String, epg: EPGIndex, now: Date) -> [Channel] {
        let q = query.trimmed
        guard !q.isEmpty else { return channels }
        return channels.filter { c in
            c.name.localizedCaseInsensitiveContains(q) || (epg.now(c, at: now)?.title.localizedCaseInsensitiveContains(q) ?? false)
        }
    }
}
