import Foundation

/// Merges entries a playlist lists more than once: "ESPN FHD", "ESPN HD" and "ESPN 4K" become one channel that
/// plays the preferred version and keeps the others as backups. Movies and series listed in several categories,
/// or in several qualities, become one item too. Same rules as the Android, Windows and Roku apps.
public enum Duplicates {
    /// Which version plays first: full HD, HD, unmarked, then 4K, 8K and SD. HEVC and raw feeds go last.
    private static let preference = ["FHD", "HD", "", "4K", "8K", "SD"]
    private static let qualityWords: Set<String> = ["8K", "4K", "UHD", "FHD", "HD", "SD", "HEVC", "H265", "H.265", "H264", "RAW"]
    private static let slowWords: Set<String> = ["HEVC", "H265", "H.265", "RAW"]

    /// Empty event slots share names like "No Event Streaming"; they are different channels.
    private static let placeholder = Pattern(#"\b(no event|no stream|offline|coming soon)"#, ignoreCase: true)

    private struct ChannelKey: Hashable { var group: String?; var name: String }

    /// Merges live channels with the same name in the same group. Groups that differ only by a quality word
    /// ("UK · Entertainment HEVC") are folded into the plain group when the playlist has one.
    /// Channels whose guide ids differ are different channels and are never merged.
    public static func mergeChannels(_ channels: [Channel]) -> [Channel] {
        let groups = Set(channels.compactMap(\.group))
        var families: [String: String] = [:]
        for g in groups {
            let plain = withoutQuality(g)
            families[g] = !plain.isEmpty && groups.contains(plain) ? plain : g
        }
        func family(_ group: String?) -> String? { group.flatMap { families[$0] } }

        var open: [ChannelKey: Int] = [:]
        var clusters: [[Channel]] = []
        for c in channels {
            let name = key(c.name)
            if name.isEmpty || placeholder.matches(c.name) {
                clusters.append([c])
                continue
            }
            let at = ChannelKey(group: family(c.group), name: name)
            if let i = open[at], clusters[i].allSatisfy({ sameGuide($0, c) }) {
                clusters[i].append(c)
                continue
            }
            open[at] = clusters.count
            clusters.append([c])
        }

        return clusters.map { list in
            let sorted = list.count == 1 ? list : list.stableSorted { rank($0.name) < rank($1.name) }
            var best = sorted[0]
            best.group = family(list[0].group)
            if list.count == 1 { return best }
            best.logoUrl = best.logoUrl ?? list.firstValue(\.logoUrl)
            best.tvgId = best.tvgId ?? list.firstValue(\.tvgId)
            best.tvgName = best.tvgName ?? list.firstValue(\.tvgName)
            best.alternates += sorted.dropFirst().flatMap(\.streamUrls)
            return best
        }
    }

    private struct VodKey: Hashable { var name: String; var year: Int? }

    /// Merges movies (or series) with the same name and year, wherever they are listed. An entry without a year
    /// joins the one with the same name, when only one year is listed for it.
    /// For movies the other versions' stream URLs become `VodItem.alternates`; for series, their ids.
    public static func mergeVod(_ items: [VodItem]) -> [VodItem] {
        var byKey: [VodKey: Int] = [:]
        var clusters: [[VodItem]] = []
        for item in items {
            let name = key(item.name)
            let at = VodKey(name: name, year: item.year)
            if !name.isEmpty, let i = byKey[at] {
                clusters[i].append(item)
                continue
            }
            if !name.isEmpty { byKey[at] = clusters.count }
            clusters.append([item])
        }

        // A name with no year joins the only dated entry of that name.
        var dated: [String: [Int]] = [:]
        for (key, i) in byKey where key.year != nil { dated[key.name, default: []].append(i) }
        for (key, i) in byKey where key.year == nil {
            guard let targets = dated[key.name], targets.count == 1 else { continue }
            clusters[targets[0]] += clusters[i]
            clusters[i] = []
        }
        return clusters.filter { !$0.isEmpty }.map(merge)
    }

    private static func merge(_ list: [VodItem]) -> VodItem {
        if list.count == 1 { return list[0] }
        let sorted = list.stableSorted { rank($0.name) < rank($1.name) }
        var best = sorted[0]
        let others = best.kind == .movie
            ? sorted.flatMap(\.streamUrls).filter { $0 != best.streamUrl }
            : sorted.dropFirst().map(\.id) + sorted.flatMap(\.alternates)
        let categories = sorted.flatMap(\.categoryIds).uniqued()
        best.posterUrl = best.posterUrl ?? list.firstValue(\.posterUrl)
        best.categoryId = best.categoryId ?? categories.first
        best.rating = best.rating ?? list.firstValue(\.rating)
        best.year = best.year ?? list.firstValue(\.year)
        best.added = list.compactMap(\.added).max()
        best.alternates = others.uniqued()
        best.moreCategoryIds = categories.filter { $0 != best.categoryId }
        return best
    }

    /// Keeps one episode per season and number; the others become its backup streams.
    public static func mergeEpisodes(_ episodes: [Episode]) -> [Episode] {
        var result: [Episode] = []
        var seen: [[Int]: Int] = [:]
        for e in episodes {
            if e.number > 0 {
                if let at = seen[[e.season, e.number]] {
                    result[at].alternates += e.streamUrls
                    continue
                }
                seen[[e.season, e.number]] = result.count
            }
            result.append(e)
        }
        return result
    }

    /// What makes two names the same: letters and digits, ignoring case, spacing, punctuation and quality words.
    /// "+" is kept, so "Channel 4 +1" stays apart from "Channel 4".
    public static func key(_ name: String) -> String {
        var out = String.UnicodeScalarView()
        for word in name.split(separator: " ") where !qualityWords.contains(tagWord(word)) {
            for c in word.unicodeScalars where c == "+" || isLetterOrDigit(c) { out.append(c) }
        }
        return String(out).lowercased()
    }

    private static func isLetterOrDigit(_ c: Unicode.Scalar) -> Bool {
        if c.isASCII { return (48...57).contains(c.value) || (65...90).contains(c.value) || (97...122).contains(c.value) }
        switch c.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber: return true
        default: return false
        }
    }

    /// "[4k]" → "4K"
    private static func tagWord(_ word: Substring) -> String {
        word.trimmingCharacters(in: CharacterSet(charactersIn: "[]()")).uppercased()
    }

    private static func withoutQuality(_ group: String) -> String {
        group.split(separator: " ").filter { !qualityWords.contains($0.uppercased()) }.joined(separator: " ")
    }

    private static func sameGuide(_ a: Channel, _ b: Channel) -> Bool {
        guard let x = a.tvgId, let y = b.tvgId else { return true }
        return x.lowercased() == y.lowercased()
    }

    /// Lower plays first. Judged on the name's quality words.
    private static func rank(_ name: String) -> Int {
        var quality = ""
        var slow = false
        for word in name.split(separator: " ") {
            let w = tagWord(word)
            if slowWords.contains(w) { slow = true } else if w == "UHD" { quality = "4K" } else if !w.isEmpty, preference.contains(w) { quality = w }
        }
        return preference.firstIndex(of: quality)! * 2 + (slow ? 1 : 0)
    }
}

extension Sequence {
    func firstValue<T>(_ value: (Element) -> T?) -> T? {
        for e in self { if let v = value(e) { return v } }
        return nil
    }
}

extension Sequence where Element: Hashable {
    /// Without repeats, in the order each first appears.
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
