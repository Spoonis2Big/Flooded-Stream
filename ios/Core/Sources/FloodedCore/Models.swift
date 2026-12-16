import Foundation

/// A single live channel from an M3U playlist. `name` is the name shown, tidied by `TitleCleaner`; `rawName` is the
/// name as the provider sent it, when it differs.
public struct Channel: Hashable, Sendable, Identifiable, Codable {
    public var name: String
    public var streamUrl: String
    public var group: String?
    public var logoUrl: String?
    public var tvgId: String?
    public var tvgName: String?
    public var rawName: String?
    /// Other versions of the same channel (another quality, a backup feed), tried in order when `streamUrl` fails.
    public var alternates: [String]

    public init(name: String, streamUrl: String, group: String? = nil, logoUrl: String? = nil, tvgId: String? = nil, tvgName: String? = nil,
                rawName: String? = nil, alternates: [String] = []) {
        self.name = name
        self.streamUrl = streamUrl
        self.group = group
        self.logoUrl = logoUrl
        self.tvgId = tvgId
        self.tvgName = tvgName
        self.rawName = rawName
        self.alternates = alternates
    }

    public var id: String { streamUrl }

    public var originalName: String { rawName ?? name }

    /// The preferred stream first, then the other versions.
    public var streamUrls: [String] { [streamUrl] + alternates }

    /// Favorites are saved under a stream URL: any version of the channel counts.
    public func isIn(_ favorites: Set<String>) -> Bool { favorites.contains(streamUrl) || alternates.contains(where: favorites.contains) }

    /// Key used to match this channel against XMLTV guide data.
    public var epgKey: String { tvgId.nonBlank ?? tvgName ?? originalName }
}

/// A channel as an XMLTV guide lists it: its id, its display names and its logo.
public struct GuideChannel: Hashable, Sendable {
    public var id: String
    public var names: [String]
    public var iconUrl: String?

    public init(id: String, names: [String], iconUrl: String? = nil) {
        self.id = id
        self.names = names
        self.iconUrl = iconUrl
    }
}

/// One programme (show) from XMLTV guide data.
public struct Programme: Hashable, Sendable {
    public var channelId: String
    public var start: Date
    public var stop: Date
    public var title: String
    public var description: String?
    /// The episode's own title ("The One with the Thumb").
    public var subTitle: String?
    public var category: String?
    /// "S2 E5", or the guide's own label.
    public var episode: String?
    /// A first showing (XMLTV <new/> or <premiere>).
    public var isNew: Bool

    public init(channelId: String, start: Date, stop: Date, title: String, description: String? = nil,
                subTitle: String? = nil, category: String? = nil, episode: String? = nil, isNew: Bool = false) {
        self.channelId = channelId
        self.start = start
        self.stop = stop
        self.title = title
        self.description = description
        self.subTitle = subTitle
        self.category = category
        self.episode = episode
        self.isNew = isNew
    }

    /// "New · S2 E5 · The One with the Thumb · Comedy", or nil when the guide has none of these.
    public var extra: String? {
        let parts = [isNew ? "New" : nil, episode, subTitle, category].compactMap { $0.nonBlank }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    public func isAiring(at time: Date) -> Bool { start <= time && time < stop }

    /// How far through the programme `time` is, 0...1.
    public func progress(at time: Date) -> Double {
        let total = stop.timeIntervalSince(start)
        guard total > 0 else { return 0 }
        return min(max(time.timeIntervalSince(start) / total, 0), 1)
    }
}

extension Optional where Wrapped == String {
    /// nil when nil, empty or only whitespace.
    var nonBlank: String? {
        guard let s = self, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return s
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var isBlank: Bool { trimmed.isEmpty }
}
