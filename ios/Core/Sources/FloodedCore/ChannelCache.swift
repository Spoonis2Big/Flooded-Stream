import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// The live channels last loaded (already tidied and merged), kept between launches so the app can show them at once
/// while the fresh list downloads. One file per source; a different login or playlist never sees another's channels.
public struct ChannelCache: Sendable {
    public let directory: URL

    public init(directory: URL) { self.directory = directory }

    private struct Saved: Codable {
        var source: String // the digest: the source URL usually holds the password
        var channels: [Channel]
    }

    /// The channels saved for `source` (the playlist URL or the account's), or nil.
    public func load(source: String) -> [Channel]? {
        guard let data = try? Data(contentsOf: file(source)),
              let saved = try? JSONDecoder().decode(Saved.self, from: data),
              saved.source == Self.digest(source), !saved.channels.isEmpty else { return nil }
        return saved.channels
    }

    /// Replaces what was saved, for any source: only the latest one is kept.
    public func save(_ channels: [Channel], source: String) {
        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        for old in (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [] where old.pathExtension == "json" {
            try? fm.removeItem(at: old)
        }
        guard let data = try? JSONEncoder().encode(Saved(source: Self.digest(source), channels: channels)) else { return }
        try? data.write(to: file(source), options: .atomic)
    }

    public func clear() { try? FileManager.default.removeItem(at: directory) }

    private func file(_ source: String) -> URL { directory.appendingPathComponent("channels-\(Self.digest(source)).json") }

    /// A file name for the source that doesn't show its password.
    static func digest(_ s: String) -> String {
        #if canImport(CryptoKit)
        return SHA256.hash(data: Data(s.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        #else
        var h: UInt64 = 0xcbf29ce484222325 // FNV-1a
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return String(h, radix: 16)
        #endif
    }
}
