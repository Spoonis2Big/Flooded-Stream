import Foundation

/// Fast lookup of guide data per channel. Channel ids match case-insensitively.
public struct EPGIndex: Sendable {
    private let byChannel: [String: [Programme]]

    public init(_ programmes: [Programme]) {
        byChannel = Dictionary(grouping: programmes, by: { $0.channelId.lowercased() })
            .mapValues { $0.sorted { $0.start < $1.start } }
    }

    public static let empty = EPGIndex([])

    public var channelCount: Int { byChannel.count }
    public var isEmpty: Bool { byChannel.isEmpty }

    public func programmes(for channel: Channel) -> [Programme] { byChannel[channel.epgKey.lowercased()] ?? [] }

    public func now(_ channel: Channel, at time: Date) -> Programme? { programmes(for: channel).first { $0.isAiring(at: time) } }

    public func next(_ channel: Channel, at time: Date) -> Programme? { programmes(for: channel).first { $0.start > time } }
}
