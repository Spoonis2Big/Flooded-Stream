import Foundation

/// The TV guide last loaded, kept between launches so the guide shows at once instead of waiting for the whole XMLTV
/// file again. A guide saved less than `freshFor` ago is used as it is; an older one shows while the fresh one
/// downloads. Only the latest guide source's copy is kept, and only programmes that haven't ended yet.
public struct GuideCache: Sendable {
    public let directory: URL

    /// A guide saved this recently isn't downloaded again at start-up.
    public static let freshFor: TimeInterval = 4 * 3600
    /// Programmes that ended longer ago than this are dropped (the guide grid starts 2 hours back).
    public static let keepPast: TimeInterval = 2 * 3600

    public init(directory: URL) { self.directory = directory }

    /// A saved guide and when it was downloaded.
    public struct Saved: Sendable {
        public let guide: EPGIndex
        public let savedAt: Date

        public func isFresh(now: Date = Date()) -> Bool {
            let age = now.timeIntervalSince(savedAt)
            return age >= 0 && age <= GuideCache.freshFor
        }
    }

    private struct Stored: Codable {
        var source: String // the digest: the source URL usually holds the password
        var savedAt: Double
        var channels: [StoredChannel]
        var programmes: [StoredProgramme]
    }

    private struct StoredChannel: Codable {
        var id: String
        var names: [String]
        var icon: String?
    }

    private struct StoredProgramme: Codable {
        var channel: String
        var start: Double
        var stop: Double
        var title: String
        var description: String?
        var subTitle: String?
        var category: String?
        var episode: String?
        var isNew: Bool?
    }

    /// The guide saved for `source` (its URL or file), without programmes that ended before `keepFrom`; or nil.
    public func load(source: String, keepFrom: Date = Date().addingTimeInterval(-GuideCache.keepPast)) -> Saved? {
        guard let data = try? Data(contentsOf: file(source)),
              let stored = try? JSONDecoder().decode(Stored.self, from: data),
              stored.source == ChannelCache.digest(source) else { return nil }
        let programmes = stored.programmes.compactMap { p -> Programme? in
            let stop = Date(timeIntervalSince1970: p.stop)
            guard stop > keepFrom else { return nil }
            return Programme(channelId: p.channel, start: Date(timeIntervalSince1970: p.start), stop: stop, title: p.title,
                             description: p.description, subTitle: p.subTitle, category: p.category, episode: p.episode,
                             isNew: p.isNew ?? false)
        }
        guard !programmes.isEmpty else { return nil }
        let channels = stored.channels.map { GuideChannel(id: $0.id, names: $0.names, iconUrl: $0.icon) }
        return Saved(guide: EPGIndex(programmes, channels: channels), savedAt: Date(timeIntervalSince1970: stored.savedAt))
    }

    /// Replaces what was saved, for any source.
    public func save(_ guide: EPGIndex, source: String, savedAt: Date = Date()) {
        guard !guide.isEmpty else { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        for old in (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [] where old.pathExtension == "json" {
            try? fm.removeItem(at: old)
        }
        let stored = Stored(
            source: ChannelCache.digest(source),
            savedAt: savedAt.timeIntervalSince1970,
            channels: guide.guideChannels.map { StoredChannel(id: $0.id, names: $0.names, icon: $0.iconUrl) },
            programmes: guide.allProgrammes.map {
                StoredProgramme(channel: $0.channelId, start: $0.start.timeIntervalSince1970, stop: $0.stop.timeIntervalSince1970,
                                title: $0.title, description: $0.description, subTitle: $0.subTitle, category: $0.category,
                                episode: $0.episode, isNew: $0.isNew ? true : nil)
            })
        guard let data = try? JSONEncoder().encode(stored) else { return }
        try? data.write(to: file(source), options: .atomic)
    }

    public func clear() { try? FileManager.default.removeItem(at: directory) }

    private func file(_ source: String) -> URL { directory.appendingPathComponent("guide-\(ChannelCache.digest(source)).json") }
}
