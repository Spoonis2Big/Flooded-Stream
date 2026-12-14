import Foundation

/// A provider's name split into a clean title and the tags that were around it.
public struct CleanName: Equatable, Sendable {
    public var title: String
    public var quality: String?
    public var year: Int?
    public var country: String?

    /// What the app shows: the title, plus the quality so that "ESPN HD" and "ESPN 4K" stay apart.
    public var display: String { quality.map { "\(title) \($0)" } ?? title }
}

/// Tidies the names IPTV providers send: "|US| ESPN ᴴᴰ ★" becomes "ESPN HD", "EN - The Matrix (1999) [4K]"
/// becomes "The Matrix 4K" (year 1999), "|UK| SPORTS" becomes the group "Sports".
/// It only removes things it recognises: country and language prefixes, quality tags, years in brackets,
/// provider tags like VIP, decorative symbols and superscript letters. Letter case of titles is never changed.
/// Port of the Android app's TitleCleaner (also in C# and BrightScript): keep the four in step. All are tested
/// against samples/title-cleaner-cases.tsv.
public enum TitleCleaner {
    private static func words(_ s: String) -> Set<String> { Set(s.split(whereSeparator: \.isWhitespace).map(String.init)) }

    /// Country, language and region codes providers put in front of names ("US:", "|FR|", "[AR]").
    private static let codes = words("""
        US USA UK GB CA CAN AU AUS NZ IE IN IND PK BD LK NP AF
        AR ARA ARAB EN ENG FR FRA DE GER ES ESP SP IT ITA PT POR BR
        BRA NL NED BE CH AT PL POL RO HU CZ SK GR TR TUR RU RUS
        UA SE SW SWE NO NOR DK DEN FI FIN IL IR IQ SA AE UAE EG
        MA DZ TN LB SY JO KW QA NG ZA KE GH MX MEX LAT LATAM LATINO NA
        CO CL PE VE AL ALB BG HR RS SRB BA MK SI EX-YU EXYU YU PH
        ID MY TH VN CN JP KR KOR HK TW CARIB AFR ASIA EU INT KU KUR
        PER SO SOM ET SN CM CI
        """)

    /// Provider tags that say nothing about the content. Only removed in brackets or as a prefix, in capitals.
    /// The last few are streaming-service labels.
    private static let noise = words("""
        VIP PREMIUM BACKUP ALT MULTI MULTISUB MULTI-SUB SUB SUBS DUB DUBBED NEW
        RAW VOD LIVE HEVC H265 H.265 H264 H.264 X265 X264 HDR HDR10 HQ LQ
        50FPS 60FPS FPS EXCLUSIVE NF AMZ DSNP ATVP HMAX
        """)

    /// Quality tags, upper-cased, and the label shown for each.
    private static let qualities = [
        "8K": "8K", "4320P": "8K",
        "4K": "4K", "UHD": "4K", "2160P": "4K",
        "FHD": "FHD", "1080P": "FHD", "1080I": "FHD",
        "HD": "HD", "720P": "HD",
        "SD": "SD", "480P": "SD", "576P": "SD",
    ]

    private static let qualityRank = ["SD": 0, "HD": 1, "FHD": 2, "4K": 3, "8K": 4]

    /// Capitalised words that stay in capitals when a SHOUTING name is tidied ("CBS 9 LOS ANGELES" → "CBS 9 Los Angeles").
    private static let acronyms = words("""
        FHD UHD HDR HEVC PPV VIP ABC CBS NBC PBS FOX CNN BBC BBCI ITV STV
        RTE HBO AMC TNT TBS TLC MTV BET CMT GSN QVC HSN TCM IFC FXX USA
        NFL NBA MLB NHL MLS NCAA NCAAF NCAAB UFC WWE AEW PGA ATP WTA ESPN
        ESPNU CNBC MSNBC HGTV DIY EPIX DAZN UEFA FIFA EFL EPL SPL GAA IMDB
        MXGP ALLBLK TVNZ SBS CBC CTV TSN RDS NHK CCTV RAI ZDF ARD ORF TVP
        TVE RTL SVT NRK TRT MBC OSN TMZ AXS OWN NASA NASCAR WNBA CBBC AFC
        NFC SEC ACC XFL UFL PFL AFCON CONCACAF
        """)

    /// Two-letter words that are not acronyms ("NO EVENT" → "No Event"); other short words stay as they are.
    private static let shortWords = words("NO OF ON TO AT GO UP BY AN AS SO DO WE BE FI")

    /// Brands written their own way.
    private static let spellings = ["VS": "vs", "BEIN": "beIN", "MOTOGP": "MotoGP", "LALIGA": "LaLiga"]

    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    private static let bracketRegex = Pattern(#"[\[({]\s*([^\[\](){}]{1,20}?)\s*[\])}]"#)
    private static let wrappedPrefixRegex = Pattern(#"^\s*[|\[({]\s*([^|\[\](){}]{1,12}?)\s*[|\])}]\s*"#)
    private static let codePrefixRegex = Pattern(#"^\s*([A-Z0-9][A-Z0-9+.]{1,5}(-[A-Z0-9+]{2,6})?)\s*([:|])\s*"#)
    private static let dashPrefixRegex = Pattern(#"^\s*([A-Z0-9][A-Z0-9+.]{1,5}(-[A-Z]{2,4})?)(\s+-\s*|\s*-\s+)"#)
    private static let eventPrefixRegex = Pattern(#"^\s*([A-Z]{2,3})\s*\(([^()]{1,20})\)\s*\|?\s*"#)
    private static let eventDateRegex = Pattern(#"\(\s*(19|20)\d\d-(\d\d)-(\d\d)[ T](\d\d?):(\d\d)(:\d\d)?\s*\)"#)
    private static let yearAndNotesRegex = Pattern(#"^(.*?\S)\s*[(\[]((19|20)\d\d)(\s*[-–]\s*((19|20)\d\d)?)?\s*[)\]](.*)$"#)
    private static let countryBracketRegex = Pattern(#"[(\[]\s*([A-Z]{2,3})\s*[)\]]"#)
    private static let episodeTailRegex = Pattern(#"\bS\d{1,2}\s*E\d{1,3}\b.*$"#, ignoreCase: true)
    private static let wordRegex = Pattern("[A-Za-z0-9]+")
    private static let lastWordRegex = Pattern(#"[\s|\-:]+([A-Za-z0-9.+]+)\s*$"#)
    private static let yearRegex = Pattern(#"^(19|20)\d\d$"#)
    private static let emptyBracketsRegex = Pattern(#"[\[({]\s*[\])}]"#)
    private static let repeatedBarsRegex = Pattern(#"(\s*\|\s*){2,}"#)
    private static let spacesRegex = Pattern(#"\s+"#)
    private static let trimSet = CharacterSet(charactersIn: " |-:_,/")

    public static func clean(_ raw: String?) -> CleanName {
        let original = raw?.trimmed ?? ""
        if original.isEmpty { return CleanName(title: "") }

        var quality: String?
        var year: Int?
        var country: String?

        var s = decorations(original.replacingOccurrences(of: "`", with: "'"))

        // Playlists run to 100,000 names: here and below, patterns that can't match are skipped.
        if hasAny(s, "([{") {
            // Event times: "(2026-12-12 10:50:00)" → "· Dec 12 10:50".
            s = eventDateRegex.replace(in: s) { m in
                guard let month = Int(m[2]), (1...12).contains(month), let day = Int(m[3]) else { return m[0] }
                return " · \(months[month - 1]) \(day) \(m[4].count < 2 ? "0" : "")\(m[4]):\(m[5])"
            }

            // A year in brackets ends the title: what follows is the provider's notes ("(FRENCH ENG-SUB)", "VAN DAMME"),
            // except an episode number, a country in brackets ("Shameless (US)") and a quality.
            if let notes = yearAndNotesRegex.first(in: s) {
                year = Int(notes[2])
                let rest = notes[7]
                let episode = episodeTailRegex.first(in: rest)
                let before = episode.map { (rest as NSString).substring(to: $0.range.location) } ?? rest
                var kept = notes[1]
                for c in countryBracketRegex.all(in: before) where codes.contains(c[1]) { kept += " (\(c[1]))" }
                for w in wordRegex.all(in: before) {
                    if let q = qualities[w[0].uppercased()] { quality = best(quality, q) }
                }
                s = episode.map { "\(kept) \($0[0])" } ?? kept
            }

            // Bracketed years, quality and provider tags, anywhere.
            s = bracketRegex.replace(in: s) { m in
                let tag = m[1].trimmed
                if yearRegex.matches(tag) {
                    if year == nil { year = Int(tag) }
                    return " "
                }
                guard let q = tagListQuality(tag) else { return m[0] }
                if !q.isEmpty { quality = best(quality, q) }
                return " "
            }
        }

        // Prefixes, possibly several: "|EN| VIP | The Matrix", "PRIME| ", "US (Peacock 077) | ".
        for _ in 0..<4 {
            guard let (length, tag) = prefix(of: s) else { break }
            switch tag {
            case .country(let c): if country == nil { country = c }
            case .quality(let q): quality = best(quality, q)
            case .noise: break
            }
            s = (s as NSString).substring(from: length)
        }

        // Parts between bars that are only tags: "… | 8K EXCLUSIVE | …" (marketing, so not taken as the quality).
        if s.contains("|") {
            s = s.components(separatedBy: "|").map(\.trimmed)
                .filter { $0.isEmpty || tagListQuality($0) == nil }
                .joined(separator: " | ")
        }

        // Quality words at the end: "ESPN FHD", "Movie 1080p".
        for _ in 0..<3 {
            guard endsInQuality(s), let m = lastWordRegex.first(in: s), let q = qualities[m[1].uppercased()] else { break }
            quality = best(quality, q)
            s = (s as NSString).substring(to: m.range.location)
        }

        if hasAny(s, "([{") { s = emptyBracketsRegex.replace(in: s) { _ in " " } }
        if hasAny(s, "|") { s = repeatedBarsRegex.replace(in: s) { _ in " | " } }
        if needsSpacing(s) { s = spacesRegex.replace(in: s) { _ in " " } }
        s = s.trimmingCharacters(in: trimSet)

        if s.isEmpty { return CleanName(title: country ?? original) } // nothing but tags: keep what was there
        return CleanName(title: s, quality: quality, year: year, country: country)
    }

    /// Clean names for a playlist's groups, keyed by the provider's name. Country prefixes are dropped when the
    /// groups all come from one country, and kept as "US · Sports" when there are several, so that the US and UK
    /// sports groups don't merge into one.
    public static func cleanGroups(_ groups: [String?]) -> [String: String] {
        var cleaned: [String: CleanName] = [:]
        for case let g? in groups where cleaned[g] == nil { cleaned[g] = clean(g) }
        let several = Set(cleaned.values.compactMap(\.country)).count > 1
        return cleaned.mapValues { c in
            let name = fixCaps(c.display)
            return several && c.country != nil ? "\(c.country!) · \(name)" : name
        }
    }

    /// An episode title without the show name and number: "Show - S01E02 - Pilot" → "Pilot".
    public static func episodeTitle(_ raw: String?, number: Int) -> String {
        let title = clean(raw).title
        let parsed = PlaylistLibrary.parseEpisode(title)
        let name = parsed.episode == 0 ? title : parsed.title
        return name.isEmpty ? "Episode \(number)" : name
    }

    /// Tidies a SHOUTING name: "CBS 9 LOS ANGELES CA (KCAL)" → "CBS 9 Los Angeles CA (KCAL)", "UK| SPORTS" → "Sports".
    /// Acronyms, other two-letter words and anything in brackets stay in capitals.
    /// Names with any small letter, or any letter beyond ASCII, are left as they are.
    public static func fixCaps(_ s: String) -> String {
        let bytes = Array(s.utf8)
        func isCapital(_ b: UInt8) -> Bool { (65...90).contains(b) }
        if bytes.contains(where: { $0 > 127 || (97...122).contains($0) }) || !bytes.contains(where: isCapital) { return s }
        var out = ""
        var depth = 0
        var i = 0
        while i < bytes.count {
            let c = bytes[i]
            if !isCapital(c) {
                if c == UInt8(ascii: "(") { depth += 1 } else if c == UInt8(ascii: ")"), depth > 0 { depth -= 1 }
                out.unicodeScalars.append(Unicode.Scalar(c))
                i += 1
                continue
            }
            let start = i
            while i < bytes.count, isCapital(bytes[i]) { i += 1 }
            let word = String(decoding: bytes[start..<i], as: UTF8.self)
            if depth > 0 {
                out += word
            } else if start > 0, bytes[start - 1] == UInt8(ascii: "'") {
                out += word.lowercased() // DON'T → Don't
            } else if let spelled = spellings[word] {
                out += spelled
            } else if (word.count <= 2 && !shortWords.contains(word)) || acronyms.contains(word) {
                out += word
            } else {
                out += word.prefix(1) + word.dropFirst().lowercased()
            }
        }
        return out
    }

    /// "[4K]", "(VIP)", "[HEVC 4K]": when every word is a tag, the best quality among them ("" if none). Else nil.
    private static func tagListQuality(_ tag: String) -> String? {
        let words = tag.split(whereSeparator: { " /,|".contains($0) })
        if words.isEmpty { return nil }
        var found: String?
        for w in words {
            let word = w.uppercased()
            if let q = qualities[word] { found = best(found, q) } else if !noise.contains(word) { return nil }
        }
        return found ?? ""
    }

    /// Whether any of these ASCII characters is in the name.
    private static func hasAny(_ s: String, _ characters: StaticString) -> Bool {
        characters.withUTF8Buffer { wanted in s.utf8.contains { wanted.contains($0) } }
    }

    /// Two spaces in a row, or white space other than the plain space.
    private static func needsSpacing(_ s: String) -> Bool {
        var last: UInt8 = 0
        for b in s.utf8 {
            if b > 127 || (9...13).contains(b) || (b == 32 && last == 32) { return true }
            last = b
        }
        return false
    }

    /// Whether the last word is a quality tag; the pattern then finds where it starts.
    private static func endsInQuality(_ s: String) -> Bool {
        let word = s.trimmed.utf8.reversed().prefix { ![32, 124, 45, 58].contains($0) && $0 < 128 } // " |-:"
        return word.count <= 5 && qualities[String(decoding: word.reversed(), as: UTF8.self).uppercased()] != nil
    }

    private enum Tag { case country(String), quality(String), noise }

    /// The tag a name starts with, and how long it is (in UTF-16 units).
    private static func prefix(of s: String) -> (Int, Tag)? {
        func end(_ m: Pattern.Match) -> Int { m.range.location + m.range.length }
        if hasAny(s, "|[({"), let m = wrappedPrefixRegex.first(in: s), let tag = prefixTag(m[1].trimmed, label: true) { return (end(m), tag) }
        if hasAny(s, "("), let m = eventPrefixRegex.first(in: s), codes.contains(m[1]) { return (end(m), .country(m[1])) }
        if hasAny(s, ":|"), let m = codePrefixRegex.first(in: s) {
            // "PRIME| ": before a bar, any short tag is a label
            return prefixTag(m[1], label: m[3] == "|").map { (end(m), $0) }
        }
        if hasAny(s, "-"), let m = dashPrefixRegex.first(in: s) { return prefixTag(m[1], label: false).map { (end(m), $0) } }
        return nil
    }

    /// What a prefix tag is; nil if it isn't a tag. Where `label` (between bars, or before one), any short
    /// capitalised word is a provider's label ("|NF|", "PRIME|").
    private static func prefixTag(_ tag: String, label: Bool) -> Tag? {
        if codes.contains(tag) { return .country(tag) }
        if let q = qualities[tag.uppercased()] { return .quality(q) }
        if noise.contains(tag) { return .noise }
        if !label || tag.utf16.count > 8 { return nil }
        // Letters are judged as on Roku: a-z, A-Z, or anything beyond ASCII.
        let small = tag.utf8.contains { (97...122).contains($0) }
        if small || !tag.utf8.contains(where: { $0 > 127 || (65...90).contains($0) }) { return nil }
        // "UK-NOWTV": a country, then the provider's label
        if let dash = tag.firstIndex(of: "-"), codes.contains(String(tag[..<dash])) { return .country(String(tag[..<dash])) }
        return .noise
    }

    private static func best(_ a: String?, _ b: String) -> String {
        guard let a else { return b }
        return qualityRank[b]! > qualityRank[a]! ? b : a
    }

    /// Superscript tags become bracketed words ("ESPN ᴴᴰ" → "ESPN [HD]"), bar-like symbols become "|", and other
    /// symbols and emoji (★ ● ⚽ 🔴) become spaces. Letters of every script are kept.
    private static func decorations(_ s: String) -> String {
        if s.utf8.allSatisfy({ $0 < 128 }) { return s }
        var out = String.UnicodeScalarView()
        var inRun = false
        for c in s.unicodeScalars {
            if let letter = superscripts[c] {
                if !inRun { out.append(contentsOf: " [".unicodeScalars) }
                out.append(letter)
                inRun = true
                continue
            }
            if inRun {
                out.append(contentsOf: "] ".unicodeScalars)
                inRun = false
            }
            if bars.contains(c) { out.append("|") } else if isSymbol(c.value) { out.append(" ") } else { out.append(c) }
        }
        if inRun { out.append("]") }
        return String(out)
    }

    private static let bars = Set("│┃║¦•·●".unicodeScalars)

    private static func isSymbol(_ c: UInt32) -> Bool {
        switch c {
        case 0x2190...0x21FF, // arrows
             0x2300...0x23FF, // technical
             0x2460...0x27BF, // enclosed letters, boxes, shapes, symbols, dingbats
             0x2900...0x297F,
             0x2B00...0x2BFF, // ⭐
             0xE000...0xF8FF, // private use
             0xFE00...0xFE0F, // variation selectors
             0x200B...0x200D, 0x2060, 0xFEFF, // invisible joiners
             0x10000...: // emoji
            return true
        default:
            return false
        }
    }

    /// The capital a superscript or small-capital letter stands for: ᴴ → H, ⁴ → 4, ᶠᵖˢ → FPS.
    private static let superscripts: [Unicode.Scalar: Unicode.Scalar] = {
        var map: [Unicode.Scalar: Unicode.Scalar] = [:]
        let table = """
            Aᴬᵃ Bᴮᵇ Cᶜ Dᴰᵈᴅ Eᴱᵉ Fᶠꜰ Gᴳᵍ Hᴴʰʜ Iᴵⁱ Jᴶʲ Kᴷᵏᴋ Lᴸˡ Mᴹᵐ Nᴺⁿ Oᴼᵒ Pᴾᵖ Rᴿʳ Sˢꜱ Tᵀᵗ Uᵁᵘᴜ Vⱽ Wᵂʷ Xˣ Yʸ Zᶻ
            0⁰ 4⁴ 5⁵ 6⁶ 7⁷ 8⁸ 9⁹ +⁺
            """
        for entry in table.split(whereSeparator: \.isWhitespace) {
            let scalars = Array(entry.unicodeScalars)
            for c in scalars.dropFirst() { map[c] = scalars[0] }
        }
        return map
    }()
}
