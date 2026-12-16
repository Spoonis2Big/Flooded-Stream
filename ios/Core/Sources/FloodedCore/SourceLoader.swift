import Foundation

/// Loads playlists and guides from a URL or a local file. Handles gzipped files.
public struct SourceLoader: Sendable {
    private let http: HTTP

    public init(http: HTTP) { self.http = http }

    public func loadPlaylist(_ source: String) async throws -> [Channel] {
        let file = try await fetch(source)
        defer { file.cleanup() }
        let data = try Data(contentsOf: file.url, options: .mappedIfSafe)
        try Task.checkCancellation()
        return M3UParser.parse(String(decoding: data, as: UTF8.self))
    }

    /// An Xtream account's live channels from its API: a fraction of the size of its M3U, which also lists every
    /// movie and episode. The categories and the channels download side by side.
    public func loadXtreamLive(_ account: XtreamAccount) async throws -> [Channel] {
        async let categories = http.data(account.apiUrl("get_live_categories"))
        async let streams = http.data(account.apiUrl("get_live_streams"))
        // The login answer says which host the panel streams from; not every panel gives one.
        async let login = try? http.data(account.apiUrl("").replacingOccurrences(of: "&action=", with: ""))
        let (c, s) = try await (categories, streams)
        let streamBase = await login.flatMap { XtreamParser.streamBase(XtreamParser.parse($0)) }
        try Task.checkCancellation()
        guard let streamsJson = XtreamParser.parse(s) as? [Any] else {
            throw SourceError(message: "The server didn't answer like an Xtream Codes server.")
        }
        return XtreamParser.liveChannels(streamsJson, categories: XtreamParser.parse(c), account: account, streamBase: streamBase)
    }

    public func loadGuide(_ source: String, from: Date? = nil, until: Date? = nil) async throws -> EPGIndex {
        let file = try await fetch(source)
        defer { file.cleanup() }
        try Task.checkCancellation()
        let guide = XMLTVParser.parseGuide(fileAt: file.url, from: from, until: until)
        try Task.checkCancellation()
        return EPGIndex(guide)
    }

    /// The source as a plain (decompressed) local file.
    private func fetch(_ source: String) async throws -> LocalFile {
        let s = source.trimmed
        let lower = s.lowercased()
        var file: LocalFile
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            file = LocalFile(url: try await http.download(s), temporary: true)
        } else {
            let url = lower.hasPrefix("file:") ? URL(string: s) : URL(fileURLWithPath: s)
            guard let url, FileManager.default.fileExists(atPath: url.path) else { throw SourceError(message: "File not found") }
            file = LocalFile(url: url, temporary: false)
        }
        if Gzip.isGzip(fileAt: file.url) {
            let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".xml")
            defer { file.cleanup() }
            do {
                try Gzip.decompress(fileAt: file.url, to: out)
            } catch {
                try? FileManager.default.removeItem(at: out)
                throw error
            }
            file = LocalFile(url: out, temporary: true)
        }
        return file
    }

    private struct LocalFile {
        var url: URL
        var temporary: Bool
        func cleanup() { if temporary { try? FileManager.default.removeItem(at: url) } }
    }
}
