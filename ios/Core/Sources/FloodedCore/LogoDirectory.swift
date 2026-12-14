import Foundation

/// Channel logos from the iptv-org database (https://github.com/iptv-org/database), for channels that neither the
/// playlist nor the TV guide gives one. The two lists are about 14 MB, so they are downloaded at most once a week
/// and kept as a much smaller file: one line per channel with a usable logo.
public struct LogoDirectory: Sendable {
    public static let channelsUrl = "https://iptv-org.github.io/api/channels.json"
    public static let logosUrl = "https://iptv-org.github.io/api/logos.json"
    public static let maxAge: TimeInterval = 7 * 86_400

    private let channels: [String: GuideChannel]
    private let matches = LockedCache<String?>()
    private let matcher: LockedLazy<ChannelMatcher>

    public init(_ channels: [GuideChannel]) {
        let usable = Dictionary(channels.filter { $0.iconUrl != nil }.map { ($0.id.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
        self.channels = usable
        matcher = LockedLazy { ChannelMatcher(Array(usable.values), strict: true) }
    }

    public var count: Int { channels.count }

    /// The logo for a channel: by its guide id, else by call sign or name in the channel's own country.
    public func logo(for channel: Channel) -> String? {
        if channels.isEmpty { return nil }
        if let exact = channel.tvgId.flatMap({ channels[$0.lowercased()] }) { return exact.iconUrl }
        let id = matches.value(channel.streamUrl + "\n" + channel.epgKey) { matcher.value.find(channel) }
        return id.flatMap { channels[$0.lowercased()]?.iconUrl }
    }

    private struct IptvChannel: Decodable {
        var id: String?
        var name: String?
        var alt_names: [String]?
        var is_nsfw: Bool?
    }

    private struct IptvLogo: Decodable {
        var channel: String?
        var feed: String?
        var in_use: Bool?
        var width: Double?
        var format: String?
        var url: String?

        var isPng: Bool { format?.uppercased() == "PNG" }

        /// Formats every app can show (not SVG); only web addresses.
        var isImage: Bool {
            guard let url = url?.lowercased(), url.hasPrefix("https://") || url.hasPrefix("http://") else { return false }
            return ["PNG", "JPEG", "JPG"].contains(format?.uppercased())
        }

        /// Lowest is best: the channel's main logo (not one feed's), one still in use, PNG, about 512 px wide.
        var order: (Int, Int, Int, Double) {
            (feed == nil ? 0 : 1, in_use == false ? 1 : 0, isPng ? 0 : 1, abs((width ?? 0) - 512))
        }
    }

    /// Reads iptv-org's channels.json and logos.json. Adult channels are left out.
    public static func fromIptvOrg(channels: Data, logos: Data) throws -> LogoDirectory {
        var best: [String: IptvLogo] = [:]
        for logo in try JSONDecoder().decode([IptvLogo].self, from: logos) where logo.isImage {
            guard let key = logo.channel?.lowercased() else { continue }
            if let current = best[key], current.order <= logo.order { continue }
            best[key] = logo
        }
        return LogoDirectory(try JSONDecoder().decode([IptvChannel].self, from: channels).compactMap { c in
            guard let id = c.id, c.is_nsfw != true, let logo = best[id.lowercased()] else { return nil }
            let names = ([c.name] + (c.alt_names ?? [])).compactMap { $0 }.filter { !$0.isEmpty }
            return GuideChannel(id: id, names: names, iconUrl: logo.url)
        })
    }

    /// The cache file: id, logo, names, tab-separated.
    public var cacheText: String {
        channels.values.sorted { $0.id < $1.id }.map { c in
            ([c.id, c.iconUrl!] + c.names)
                .map { $0.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ") }
                .joined(separator: "\t") + "\n"
        }.joined()
    }

    public init(cacheText: String) {
        self.init(cacheText.split(whereSeparator: \.isNewline).compactMap { line in
            let parts = line.components(separatedBy: "\t")
            return parts.count >= 2 ? GuideChannel(id: parts[0], names: Array(parts.dropFirst(2)), iconUrl: parts[1]) : nil
        })
    }

    /// The cached directory when it is under a week old; otherwise a fresh download, saved to `cacheFile`. When
    /// the download fails, an old cache is better than none; with no cache at all the error is thrown.
    /// `download` fetches a URL (tests pass their own).
    public static func load(cacheFile: URL, now: Date = Date(), download: (String) async throws -> Data) async throws -> LogoDirectory {
        let modified = (try? FileManager.default.attributesOfItem(atPath: cacheFile.path))?[.modificationDate] as? Date
        func cached() throws -> LogoDirectory { LogoDirectory(cacheText: try String(contentsOf: cacheFile, encoding: .utf8)) }
        if let modified, now.timeIntervalSince(modified) < maxAge { return try cached() }
        do {
            let logos = try await download(logosUrl)
            let directory = try fromIptvOrg(channels: try await download(channelsUrl), logos: logos)
            try FileManager.default.createDirectory(at: cacheFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try directory.cacheText.write(to: cacheFile, atomically: true, encoding: .utf8)
            return directory
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if modified != nil { return try cached() }
            throw error
        }
    }
}
