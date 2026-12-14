import Foundation

/// Parses extended M3U / M3U8 IPTV playlists. Port of FadedStreamz.Core.M3uParser.
public enum M3UParser {
    private static let attributeRegex = try! NSRegularExpression(pattern: #"([\w-]+)\s*=\s*"([^"]*)""#)

    public static func parse(_ text: String) -> [Channel] {
        var channels: [Channel] = []
        var pendingInfo: String?
        var pendingGroup: String?

        var body = Substring(text)
        if body.hasPrefix("\u{FEFF}") { body = body.dropFirst() }

        // Split on \n, \r\n and \r alike ("\r\n" is a single Character in Swift).
        for raw in body.split(omittingEmptySubsequences: true, whereSeparator: { $0.isNewline }) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            let upper = line.uppercased()
            if upper.hasPrefix("#EXTINF") {
                pendingInfo = line
                pendingGroup = nil
            } else if upper.hasPrefix("#EXTGRP:") {
                pendingGroup = String(line.dropFirst(8)).trimmed
            } else if line.hasPrefix("#") {
                continue // #EXTM3U header, #EXTVLCOPT, etc.
            } else {
                channels.append(buildChannel(info: pendingInfo, extGroup: pendingGroup, url: line))
                pendingInfo = nil
                pendingGroup = nil
            }
        }
        return tidy(channels)
    }

    /// Clean channel and group names (see `TitleCleaner`); the original name is kept for guide matching.
    /// Live TV, movies and series are tidied separately, so that "|EN|" movie groups lose their prefix even when
    /// live TV mixes US and UK groups. Live channel names in capitals are tidied too ("FOX NEWS" → "FOX News").
    static func tidy(_ channels: [Channel]) -> [Channel] {
        let kinds = channels.map { PlaylistLibrary.classify($0.streamUrl) }
        var groups: [VodKind?: [String: String]] = [:]
        for (kind, list) in Dictionary(grouping: channels.indices, by: { kinds[$0] }) {
            groups[kind] = TitleCleaner.cleanGroups(list.map { channels[$0].group })
        }
        return zip(channels, kinds).map { channel, kind in
            var c = channel
            var name = TitleCleaner.clean(c.name).display
            if kind == nil { name = TitleCleaner.fixCaps(name) }
            if !name.isEmpty, name != c.name {
                c.rawName = c.name
                c.name = name
            }
            c.group = c.group.flatMap { groups[kind]?[$0] }
            return c
        }
    }

    private static func buildChannel(info: String?, extGroup: String?, url: String) -> Channel {
        guard let info else { return Channel(name: url, streamUrl: url, group: extGroup) }

        let chars = Array(info)
        let comma = findTitleComma(chars)
        let header = comma.map { String(chars[..<$0]) } ?? info
        var name = comma.map { String(chars[($0 + 1)...]) } ?? ""

        var attributes: [String: String] = [:]
        let ns = header as NSString
        for m in attributeRegex.matches(in: header, range: NSRange(location: 0, length: ns.length)) {
            attributes[ns.substring(with: m.range(at: 1)).lowercased()] = ns.substring(with: m.range(at: 2))
        }

        let tvgName = attributes["tvg-name"]
        if name.isBlank { name = tvgName ?? url }

        return Channel(
            name: name.trimmed,
            streamUrl: url,
            group: attributes["group-title"].nonBlank ?? extGroup.nonBlank,
            logoUrl: attributes["tvg-logo"].nonBlank,
            tvgId: attributes["tvg-id"].nonBlank,
            tvgName: tvgName.nonBlank
        )
    }

    /// The display title is everything after the first comma that is not inside quotes.
    private static func findTitleComma(_ chars: [Character]) -> Int? {
        var inQuotes = false
        for (i, c) in chars.enumerated() {
            if c == "\"" { inQuotes.toggle() } else if c == ",", !inQuotes { return i }
        }
        return nil
    }
}
