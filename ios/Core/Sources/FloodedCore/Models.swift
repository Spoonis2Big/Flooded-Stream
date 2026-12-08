import Foundation

/// A single live channel from an M3U playlist.
public struct Channel: Hashable, Sendable, Identifiable {
    public var name: String
    public var streamUrl: String
    public var group: String?
    public var logoUrl: String?
    public var tvgId: String?
    public var tvgName: String?

    public init(name: String, streamUrl: String, group: String? = nil, logoUrl: String? = nil, tvgId: String? = nil, tvgName: String? = nil) {
        self.name = name
        self.streamUrl = streamUrl
        self.group = group
        self.logoUrl = logoUrl
        self.tvgId = tvgId
        self.tvgName = tvgName
    }

    public var id: String { streamUrl }

    /// Key used to match this channel against XMLTV guide data.
    public var epgKey: String { tvgId.nonBlank ?? tvgName ?? name }
}

/// One programme (show) from XMLTV guide data.
public struct Programme: Hashable, Sendable {
    public var channelId: String
    public var start: Date
    public var stop: Date
    public var title: String
    public var description: String?

    public init(channelId: String, start: Date, stop: Date, title: String, description: String? = nil) {
        self.channelId = channelId
        self.start = start
        self.stop = stop
        self.title = title
        self.description = description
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
