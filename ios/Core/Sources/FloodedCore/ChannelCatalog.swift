import Foundation

/// A category entry: All channels, Favorites, or one playlist group.
public struct ChannelCategory: Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var count: Int

    public static let all = "__all"
    public static let favorites = "__favorites"
}

/// Groups live channels the way every Flooded Stream app shows them: categories first, in the provider's order.
public struct ChannelCatalog: Sendable {
    public static let other = "Other"

    public let channels: [Channel]
    private let groupOrder: [String]
    private let byGroup: [String: [Channel]]

    public init(_ channels: [Channel]) {
        self.channels = channels
        var order: [String] = []
        var groups: [String: [Channel]] = [:]
        for c in channels {
            let g = c.group ?? Self.other
            if groups[g] == nil { order.append(g) }
            groups[g, default: []].append(c)
        }
        groupOrder = order
        byGroup = groups
    }

    public static let empty = ChannelCatalog([])

    public func categories(favorites: Set<String>) -> [ChannelCategory] {
        [ChannelCategory(id: ChannelCategory.all, name: "All channels", count: channels.count),
         ChannelCategory(id: ChannelCategory.favorites, name: "Favorites", count: channels.filter { favorites.contains($0.streamUrl) }.count)]
            + groupOrder.map { ChannelCategory(id: $0, name: $0, count: byGroup[$0]?.count ?? 0) }
    }

    public func channels(in categoryId: String, favorites: Set<String>) -> [Channel] {
        switch categoryId {
        case ChannelCategory.all: return channels
        case ChannelCategory.favorites: return channels.filter { favorites.contains($0.streamUrl) }
        default: return byGroup[categoryId] ?? []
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
