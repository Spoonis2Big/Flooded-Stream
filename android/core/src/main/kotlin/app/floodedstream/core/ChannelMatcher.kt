package app.floodedstream.core

/**
 * Finds which of a list of channels (from a TV guide or a channel directory) a playlist channel is: by its id
 * written another way ("SkyAtlantic.uk" for "Sky Atlantic"), by a US station's call sign ("(KCAL)"), or by name.
 * A match is only made when exactly one channel fits, after narrowing by country and network.
 *
 * [strict] is for big, worldwide lists: a match also needs the playlist channel's country to agree with the id's
 * (a channel with no known country gets no match).
 */
class ChannelMatcher(channels: Iterable<GuideChannel>, private val strict: Boolean = false) {
    private val byId = HashMap<String, GuideChannel>()
    private val byIdKey = HashMap<String, MutableList<String>>()
    private val byNameKey = HashMap<String, MutableList<String>>()
    private val byCallSign = HashMap<String, MutableList<String>>()

    init {
        for (channel in channels) {
            if (byId.putIfAbsent(channel.id.lowercase(), channel) != null) continue
            val id = channel.id
            add(byIdKey, Duplicates.key(withoutCountry(id)), id)
            add(byNameKey, nameKey(withoutCountry(id)), id)
            callSigns(id).forEach { add(byCallSign, it, id) }
            for (name in channel.names) {
                add(byNameKey, nameKey(name), id)
                callSigns(name).forEach { add(byCallSign, it, id) }
            }
        }
    }

    /** The id of the one channel that fits, or null. */
    fun find(channel: Channel): String? {
        val country = countryOf(channel)
        if (strict && country == null) return null
        val network = firstWord(channel.name)
        val tries = sequenceOf(
            { channel.tvgId?.let { lookup(byIdKey, Duplicates.key(withoutCountry(it))) }.orEmpty() },
            { (callSigns(channel.originalName) + callSigns(channel.tvgId)).flatMap { lookup(byCallSign, it) } },
            { lookup(byNameKey, nameKey(channel.originalName)) + lookup(byNameKey, nameKey(channel.name)) },
            { channel.tvgName?.let { lookup(byNameKey, nameKey(it)) }.orEmpty() },
        )
        for (candidates in tries) {
            pick(candidates().distinctBy { it.lowercase() }, country, network)?.let { return it }
        }
        return null
    }

    /** The one candidate, narrowed by country and then by network name ("FOX" in "FOX 40 …") if needed. */
    private fun pick(candidates: List<String>, country: String?, network: String?): String? {
        var ids = candidates
        if (strict) ids = ids.filter { countryOfId(it).equals(country, ignoreCase = true) }
        if (ids.size <= 1) return ids.firstOrNull()
        if (country != null) {
            val local = ids.filter { countryOfId(it).equals(country, ignoreCase = true) }
            if (local.size == 1) return local[0]
            if (local.size > 1) ids = local
        }
        if (network != null) {
            val named = ids.filter { id -> namesOf(id).any { firstWord(it) == network } }
            if (named.size == 1) return named[0]
        }
        return null
    }

    private fun namesOf(id: String): List<String> {
        val plain = withoutCountry(id).replace(idPrefix, "") // "loc.FOX (WTWC-DT2) …" → "FOX (WTWC-DT2) …"
        return listOf(plain) + byId[id.lowercase()]?.names.orEmpty()
    }

    private fun lookup(map: Map<String, List<String>>, key: String): List<String> =
        if (key.isEmpty()) emptyList() else map[key].orEmpty()

    private fun add(map: HashMap<String, MutableList<String>>, key: String, id: String) {
        if (key.isEmpty()) return
        val ids = map.getOrPut(key) { ArrayList() }
        if (id !in ids) ids += id
    }

    private companion object {
        /** "KCAL" in "CBS 9 Los Angeles CA (KCAL)", "loc.FOX (WTWC-DT2) Tallahassee, FL" or "KCAL.us". */
        val callSign = Regex("""(?:\(|^|\.)([KW][A-Z]{2,3})(?:-[A-Z0-9]+)?(?:\)|\.[a-z]{2}$|$)""")

        /** A two-letter country at either end of an id: "SkyAtlantic.uk", "uk.Eurosport 1". */
        val idCountry = Regex("""^([a-zA-Z]{2})\.|\.([a-zA-Z]{2})$""")

        /** A provider's own lower-case prefix on a guide id: "loc." in "loc.FOX (WTWC-DT2) Tallahassee, FL". */
        val idPrefix = Regex("""^[a-z]{2,4}\.""")

        /** A name as a key: cleaned ("US: ESPN HD" → "ESPN"), then letters and digits only. */
        fun nameKey(name: String?): String =
            if (name.isNullOrBlank()) "" else Duplicates.key(TitleCleaner.clean(name).title)

        fun callSigns(s: String?): List<String> =
            s?.let { callSign.findAll(it).map { m -> m.groupValues[1] }.toList() }.orEmpty()

        fun withoutCountry(id: String): String = id.replace(idCountry, "")

        fun countryOfId(id: String): String? {
            val m = idCountry.find(id) ?: return null
            return m.groups[1]?.value ?: m.groups[2]?.value
        }

        /** From the guide id, the provider's name ("UK| …"), or the group ("UK · Sports"), as ids write it. */
        fun countryOf(channel: Channel): String? {
            channel.tvgId?.let { countryOfId(it) }?.let { return it }
            TitleCleaner.clean(channel.originalName).country?.let { return twoLetter(it) }
            val group = channel.group ?: return null
            return if (group.indexOf(" · ") == 2) twoLetter(group.substring(0, 2)) else null
        }

        /** Guide ids use "uk" and two-letter codes; playlists also write "GB", "USA", "CAN" … */
        fun twoLetter(code: String): String? = when (val c = code.uppercase()) {
            "GB" -> "UK"
            "USA" -> "US"
            "CAN" -> "CA"
            "AUS" -> "AU"
            "IND" -> "IN"
            else -> c.takeIf { it.length == 2 }
        }

        fun firstWord(name: String): String? {
            val word = TitleCleaner.clean(name).title.split(' ').firstOrNull { it.isNotEmpty() } ?: return null
            return Duplicates.key(word).ifEmpty { null }
        }
    }
}
