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

    public func loadGuide(_ source: String, from: Date? = nil, until: Date? = nil) async throws -> EPGIndex {
        let file = try await fetch(source)
        defer { file.cleanup() }
        try Task.checkCancellation()
        let programmes = XMLTVParser.parse(fileAt: file.url, from: from, until: until)
        try Task.checkCancellation()
        return EPGIndex(programmes)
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
