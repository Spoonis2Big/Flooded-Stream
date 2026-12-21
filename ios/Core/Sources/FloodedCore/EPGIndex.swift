import Foundation

/// Fast lookup of guide data per channel. A channel is matched by its guide id (tvg-id) when the guide has it,
/// otherwise by `ChannelMatcher`. Ids match case-insensitively.
public struct EPGIndex: Sendable {
    private let byChannel: [String: [Programme]]
    private let channels: [String: GuideChannel]
    private let matches = LockedCache<String?>()
    /// Built the first time a channel needs a fuzzy match. Only guide channels that have programmes count.
    private let matcher: LockedLazy<ChannelMatcher>

    public init(_ programmes: [Programme], channels: [GuideChannel] = []) {
        let byChannel = Dictionary(grouping: programmes, by: { $0.channelId.lowercased() })
            .mapValues { $0.sorted { $0.start < $1.start } }
        let known = Dictionary(channels.map { ($0.id.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
        self.byChannel = byChannel
        self.channels = known
        matcher = LockedLazy {
            ChannelMatcher(byChannel.map { key, list in
                GuideChannel(id: list[0].channelId, names: known[key]?.names ?? [], iconUrl: known[key]?.iconUrl)
            })
        }
    }

    public init(_ guide: XMLTVGuide) { self.init(guide.programmes, channels: guide.channels) }

    public static let empty = EPGIndex([])

    public var channelCount: Int { byChannel.count }
    public var isEmpty: Bool { byChannel.isEmpty }

    /// Every programme, grouped by channel (for saving the guide).
    public var allProgrammes: [Programme] { byChannel.values.flatMap { $0 } }

    /// The guide's channels (for saving the guide).
    public var guideChannels: [GuideChannel] { Array(channels.values) }

    public func programmes(for channel: Channel) -> [Programme] { guideId(channel).flatMap { byChannel[$0.lowercased()] } ?? [] }

    public func now(_ channel: Channel, at time: Date) -> Programme? { programmes(for: channel).first { $0.isAiring(at: time) } }

    public func next(_ channel: Channel, at time: Date) -> Programme? { programmes(for: channel).first { $0.start > time } }

    /// The guide's logo for a channel, for channels the playlist gives none.
    public func logo(for channel: Channel) -> String? { guideId(channel).flatMap { channels[$0.lowercased()]?.iconUrl } }

    /// The guide's id for a channel, or nil when it has none that fits.
    public func guideId(_ channel: Channel) -> String? {
        if byChannel.isEmpty { return nil }
        for exact in [channel.tvgId, channel.epgKey, channel.tvgName, channel.originalName, channel.name] {
            if let key = exact.nonBlank, let list = byChannel[key.lowercased()] { return list[0].channelId } // the guide's spelling
        }
        return matches.value(channel.streamUrl + "\n" + channel.epgKey) { matcher.value.find(channel) }
    }
}
