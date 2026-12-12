package app.floodedstream.core

/** A provider's name split into a clean title and the tags that were around it. */
data class CleanName(val title: String, val quality: String? = null, val year: Int? = null, val country: String? = null) {
    /** What the app shows: the title, plus the quality so that "ESPN HD" and "ESPN 4K" stay apart. */
    val display: String get() = if (quality == null) title else "$title $quality"
}

/**
 * Tidies the names IPTV providers send: "|US| ESPN ᴴᴰ ★" becomes "ESPN HD", "EN - The Matrix (1999) [4K]"
 * becomes "The Matrix 4K" (year 1999), "|UK| SPORTS" becomes the group "Sports".
 * It only removes things it recognises: country and language prefixes, quality tags, years in brackets,
 * provider tags like VIP, decorative symbols and superscript letters. Letter case of titles is never changed.
 * Port of FadedStreamz.Core.TitleCleaner (also ported to roku/components/lib/TitleCleaner.brs): keep the three in step.
 */
object TitleCleaner {
    /** Country, language and region codes providers put in front of names ("US:", "|FR|", "[AR]"). */
    private val codes = setOf(
        "US", "USA", "UK", "GB", "CA", "CAN", "AU", "AUS", "NZ", "IE", "IN", "IND", "PK", "BD", "LK", "NP", "AF",
        "AR", "ARA", "ARAB", "EN", "ENG", "FR", "FRA", "DE", "GER", "ES", "ESP", "SP", "IT", "ITA", "PT", "POR", "BR",
        "BRA", "NL", "NED", "BE", "CH", "AT", "PL", "POL", "RO", "HU", "CZ", "SK", "GR", "TR", "TUR", "RU", "RUS",
        "UA", "SE", "SW", "SWE", "NO", "NOR", "DK", "DEN", "FI", "FIN", "IL", "IR", "IQ", "SA", "AE", "UAE", "EG",
        "MA", "DZ", "TN", "LB", "SY", "JO", "KW", "QA", "NG", "ZA", "KE", "GH", "MX", "MEX", "LAT", "LATAM", "LATINO",
        "CO", "CL", "PE", "VE", "AL", "ALB", "BG", "HR", "RS", "SRB", "BA", "MK", "SI", "EX-YU", "EXYU", "YU", "PH",
        "ID", "MY", "TH", "VN", "CN", "JP", "KR", "KOR", "HK", "TW", "CARIB", "AFR", "ASIA", "EU", "INT", "KU", "KUR",
        "PER", "SO", "SOM", "ET", "SN", "CM", "CI",
    )

    /** Provider tags that say nothing about the content. Only removed in brackets or as a prefix, in capitals. */
    private val noise = setOf(
        "VIP", "PREMIUM", "BACKUP", "ALT", "MULTI", "MULTISUB", "MULTI-SUB", "SUB", "SUBS", "DUB", "DUBBED", "NEW",
        "RAW", "VOD", "LIVE", "HEVC", "H265", "H.265", "H264", "H.264", "X265", "X264", "HDR", "HDR10", "HQ", "LQ",
        "50FPS", "60FPS", "FPS", "NF", "AMZ", "DSNP", "ATVP", "HMAX", // the last ones: streaming-service labels
    )

    /** Quality tags, upper-cased, and the label shown for each. */
    private val qualities = mapOf(
        "8K" to "8K", "4320P" to "8K",
        "4K" to "4K", "UHD" to "4K", "2160P" to "4K",
        "FHD" to "FHD", "1080P" to "FHD", "1080I" to "FHD",
        "HD" to "HD", "720P" to "HD",
        "SD" to "SD", "480P" to "SD", "576P" to "SD",
    )

    private val qualityRank = listOf("SD", "HD", "FHD", "4K", "8K")

    /** Words of 4+ capitals that stay in capitals when a SHOUTING group name is tidied. */
    private val keepUpper = setOf(
        "ESPN", "CNBC", "MSNBC", "HGTV", "NBCSN", "BEIN", "DAZN", "UEFA", "FIFA", "NCAA", "NASCAR", "WNBA", "CBBC",
        "TVNZ", "AFCON", "CONCACAF", "LALIGA", "MOTOGP",
    )

    private val bracketRegex = Regex("""[\[({]\s*([^\[\](){}]{1,20}?)\s*[\])}]""")
    private val wrappedPrefixRegex = Regex("""^\s*[|\[({]\s*([^|\[\](){}]{1,12}?)\s*[|\])}]\s*""")
    private val codePrefixRegex = Regex("""^\s*([A-Z0-9][A-Z0-9+.]{1,5}(-[A-Z]{2,4})?)\s*[:|]\s*""")
    private val dashPrefixRegex = Regex("""^\s*([A-Z0-9][A-Z0-9+.]{1,5}(-[A-Z]{2,4})?)\s+-\s+""")
    private val lastWordRegex = Regex("""[\s|\-:]+([A-Za-z0-9.+]+)\s*$""")
    private val yearRegex = Regex("""^(19|20)\d\d$""")
    private val emptyBracketsRegex = Regex("""[\[({]\s*[\])}]""")
    private val repeatedBarsRegex = Regex("""(\s*\|\s*){2,}""")
    private val spacesRegex = Regex("""\s+""")
    private val capitalsRegex = Regex("""[A-Z]+""")
    private val trimChars = " |-:_,/".toCharArray()

    fun clean(raw: String?): CleanName {
        val original = raw?.trim().orEmpty()
        if (original.isEmpty()) return CleanName("")

        var quality: String? = null
        var year: Int? = null
        var country: String? = null

        var s = decorations(original)

        // Bracketed years, quality and provider tags, anywhere.
        s = bracketRegex.replace(s) { m ->
            val tag = m.groupValues[1].trim()
            when {
                yearRegex.matches(tag) -> {
                    if (year == null) year = tag.toInt()
                    " "
                }
                else -> tagListQuality(tag)?.let { q ->
                    if (q.isNotEmpty()) quality = best(quality, q)
                    " "
                } ?: m.value
            }
        }

        // Prefixes, possibly several: "|EN| VIP | The Matrix".
        for (i in 0 until 4) {
            var m = wrappedPrefixRegex.find(s)
            var tag = m?.let { prefixTag(it.groupValues[1].trim(), wrapped = true) }
            if (m == null || tag == null) {
                m = codePrefixRegex.find(s) ?: dashPrefixRegex.find(s)
                tag = m?.let { prefixTag(it.groupValues[1], wrapped = false) }
            }
            if (m == null || tag == null) break
            when (tag.first) {
                'C' -> if (country == null) country = tag.second
                'Q' -> quality = best(quality, tag.second)
            }
            s = s.substring(m.range.last + 1)
        }

        // Quality words at the end: "ESPN FHD", "Movie 1080p".
        for (i in 0 until 3) {
            val m = lastWordRegex.find(s) ?: break
            val q = qualities[m.groupValues[1].uppercase()] ?: break
            quality = best(quality, q)
            s = s.substring(0, m.range.first)
        }

        s = emptyBracketsRegex.replace(s, " ")
        s = repeatedBarsRegex.replace(s, " | ")
        s = spacesRegex.replace(s, " ").trim(*trimChars)

        if (s.isEmpty()) return CleanName(country ?: original) // nothing but tags: keep what was there
        return CleanName(s, quality, year, country)
    }

    /**
     * Clean names for a playlist's groups, keyed by the provider's name. Country prefixes are dropped when the
     * groups all come from one country, and kept as "US · Sports" when there are several, so that the US and UK
     * sports groups don't merge into one.
     */
    fun cleanGroups(groups: Iterable<String?>): Map<String, String> {
        val cleaned = groups.filterNotNull().distinct().associateWith { clean(it) }
        val several = cleaned.values.mapNotNull { it.country }.distinct().size > 1
        return cleaned.mapValues { (_, c) ->
            val name = untangle(c.display)
            if (several && c.country != null) "${c.country} · $name" else name
        }
    }

    /** An episode title without the show name and number: "Show - S01E02 - Pilot" → "Pilot". */
    fun episodeTitle(raw: String?, number: Int): String {
        val title = clean(raw).title
        val parsed = PlaylistLibrary.parseEpisode(title)
        if (parsed.episode == 0) return title.ifEmpty { "Episode $number" }
        return parsed.title.ifEmpty { "Episode $number" }
    }

    /** "SPORTS" → "Sports", "NFL GAME PASS" → "NFL Game Pass". Only for names with no small letters. */
    private fun untangle(s: String): String {
        if (s.any { it.code > 127 || it.isLowerCase() } || s.none { it.isUpperCase() }) return s
        return capitalsRegex.replace(s) { m ->
            val w = m.value
            if (w.length < 4 || w in keepUpper) w else w[0] + w.substring(1).lowercase()
        }
    }

    /** "[4K]", "(VIP)", "[HEVC 4K]": when every word is a tag, the best quality among them ("" if none). Else null. */
    private fun tagListQuality(tag: String): String? {
        val words = tag.split(' ', '/', ',', '|').filter { it.isNotEmpty() }
        if (words.isEmpty()) return null
        var found: String? = null
        for (w in words) {
            val q = qualities[w.uppercase()]
            if (q != null) found = best(found, q) else if (w.uppercase() !in noise) return null
        }
        return found.orEmpty()
    }

    /** What a prefix tag is: ('C', code), ('Q', quality) or ('N', noise); null if it isn't a tag. */
    private fun prefixTag(tag: String, wrapped: Boolean): Pair<Char, String>? {
        if (tag in codes) return 'C' to tag
        qualities[tag.uppercase()]?.let { return 'Q' to it }
        if (tag in noise) return 'N' to tag
        // Between bars any short capitalised tag is a provider's label: "|NF|", "[ARABIC]".
        // (Letters are judged as on Roku: a-z, A-Z, or anything beyond ASCII.)
        if (wrapped && tag.length <= 6 && tag.any { it.code > 127 || it in 'A'..'Z' || it in 'a'..'z' } && tag.none { it in 'a'..'z' }) {
            return 'N' to tag
        }
        return null
    }

    private fun best(a: String?, b: String): String =
        if (a == null || qualityRank.indexOf(b) > qualityRank.indexOf(a)) b else a

    /**
     * Superscript tags become bracketed words ("ESPN ᴴᴰ" → "ESPN [HD]"), bar-like symbols become "|", and other
     * symbols and emoji (★ ● ⚽ 🔴) become spaces. Letters of every script are kept.
     */
    private fun decorations(s: String): String {
        if (s.all { it.code < 128 }) return s
        val sb = StringBuilder(s.length + 4)
        var inRun = false
        for (c in s) {
            val letter = superscript(c)
            if (letter != null) {
                if (!inRun) sb.append(" [")
                sb.append(letter)
                inRun = true
                continue
            }
            if (inRun) {
                sb.append("] ")
                inRun = false
            }
            when {
                c in "│┃║¦•·●" -> sb.append('|')
                isSymbol(c.code) -> sb.append(' ')
                else -> sb.append(c)
            }
        }
        if (inRun) sb.append(']')
        return sb.toString()
    }

    private fun isSymbol(c: Int): Boolean =
        c in 0x2190..0x21FF || // arrows
            c in 0x2300..0x23FF || // technical
            c in 0x2460..0x27BF || // enclosed letters, boxes, shapes, symbols, dingbats
            c in 0x2900..0x297F ||
            c in 0x2B00..0x2BFF || // ⭐
            c in 0xD800..0xDFFF || // emoji (as surrogate pairs)
            c in 0xE000..0xF8FF || // private use
            c in 0xFE00..0xFE0F || // variation selectors
            c in 0x200B..0x200D || c == 0x2060 || c == 0xFEFF // invisible joiners

    private val superscripts: Map<Char, Char> = buildMap {
        fun put(letters: String, to: Char) = letters.forEach { put(it, to) }
        put("ᴬᵃ", 'A'); put("ᴮᵇ", 'B'); put("ᶜ", 'C'); put("ᴰᵈᴅ", 'D'); put("ᴱᵉ", 'E'); put("ᶠꜰ", 'F')
        put("ᴳᵍ", 'G'); put("ᴴʰʜ", 'H'); put("ᴵⁱ", 'I'); put("ᴶʲ", 'J'); put("ᴷᵏᴋ", 'K'); put("ᴸˡ", 'L')
        put("ᴹᵐ", 'M'); put("ᴺⁿ", 'N'); put("ᴼᵒ", 'O'); put("ᴾᵖ", 'P'); put("ᴿʳ", 'R'); put("ˢꜱ", 'S')
        put("ᵀᵗ", 'T'); put("ᵁᵘᴜ", 'U'); put("ⱽ", 'V'); put("ᵂʷ", 'W'); put("ˣ", 'X'); put("ʸ", 'Y'); put("ᶻ", 'Z')
        put("⁰", '0'); put("⁴", '4'); put("⁵", '5'); put("⁶", '6'); put("⁷", '7'); put("⁸", '8'); put("⁹", '9'); put("⁺", '+')
    }

    /** The capital a superscript or small-capital letter stands for: ᴴ → H, ⁴ → 4, ᶠᵖˢ → FPS. */
    private fun superscript(c: Char): Char? = superscripts[c]
}
