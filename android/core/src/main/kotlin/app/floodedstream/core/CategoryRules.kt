package app.floodedstream.core

/**
 * How categories are scaled back and ordered, the same in every Flooded Stream app (tested against
 * samples/category-cases.tsv):
 *
 * - **Look-alikes merge.** Groups that differ only by tags like HD, 4K, HEVC, Backup or VIP ("Sports", "Sports HD",
 *   "Sports (Backup)") become one, named after the plain one when the playlist has it. A group with no look-alike
 *   keeps its name.
 * - **Sections.** Live TV groups are folded by keyword into broad sections (Sports, News, Kids…). With several
 *   countries the country stays in front ("US · Sports"). A group that matches no keyword stands on its own.
 * - **A–Z.** Categories sort by name, ignoring case and a leading "The", with numbers in number order.
 */
object CategoryRules {
    /** Tags that don't make a category different. Compared upper-cased, without surrounding brackets. */
    private val noiseWords = setOf(
        "8K", "4K", "UHD", "FHD", "HD", "SD", "HEVC", "H265", "H.265", "H264", "H.264", "RAW",
        "BACKUP", "BACKUPS", "VIP", "PREMIUM", "ALT", "MULTI", "HQ", "LQ", "50FPS", "60FPS", "FPS",
    )

    /** The name without its tags: "Sports HD (Backup)" → "Sports". Empty when it is all tags. */
    fun plain(name: String): String {
        val words = name.split(Regex("""\s+""")).filter { it.isNotEmpty() && it.trim('[', ']', '(', ')', '{', '}').uppercase() !in noiseWords }
            .toMutableList()
        while (words.isNotEmpty() && words.last() in setOf("-", "|", "/", "·", ":")) words.removeAt(words.size - 1)
        return words.joinToString(" ")
    }

    private fun familyKey(name: String): String = plain(name).ifEmpty { name }.lowercase()

    /** The name each group is shown under once look-alikes are merged. Groups without a look-alike map to themselves. */
    fun families(groups: Iterable<String>): Map<String, String> {
        val members = LinkedHashMap<String, MutableList<String>>()
        for (g in groups) {
            val list = members.getOrPut(familyKey(g)) { ArrayList() }
            if (g !in list) list += g
        }
        val result = HashMap<String, String>()
        for (list in members.values) {
            if (list.size == 1) {
                result[list[0]] = list[0]
                continue
            }
            // The plain one if the playlist has it, else the first one without its tags.
            val name = list.firstOrNull { plain(it) == it } ?: plain(list[0]).ifEmpty { list[0] }
            for (g in list) result[g] = name
        }
        return result
    }

    /** Section names and the words that put a group in them, checked in this order. */
    private val sections: List<Pair<String, Set<String>>> = listOf(
        "Kids" to setOf("kids", "kid", "children", "childrens", "cartoon", "cartoons", "junior", "family", "infantil"),
        "Sports" to setOf(
            "sport", "sports", "nfl", "nba", "mlb", "nhl", "mls", "wnba", "ncaa", "ncaaf", "ncaab", "football", "soccer",
            "basketball", "baseball", "hockey", "golf", "tennis", "cricket", "rugby", "boxing", "ufc", "wwe", "aew",
            "mma", "racing", "motorsport", "motorsports", "f1", "nascar", "ppv", "epl", "laliga", "bundesliga",
            "espn", "bein", "dazn", "olympics", "deportes", "deporte",
        ),
        "News" to setOf("news", "weather", "business", "politics", "noticias"),
        "Movies" to setOf("movie", "movies", "cinema", "film", "films", "hbo", "cinemax", "showtime", "starz", "epix", "mgm", "peliculas", "cine"),
        "Music" to setOf("music", "radio", "mtv", "musica"),
        "Documentaries" to setOf("documentary", "documentaries", "docs", "nature", "history", "science", "discovery", "education", "educational"),
        "Local" to setOf("local", "locals", "regional", "abc", "cbs", "nbc", "fox", "pbs", "cw"),
        "Religion" to setOf("religion", "religious", "faith", "christian", "islamic", "gospel"),
        "Entertainment" to setOf("entertainment", "general", "variety", "drama", "comedy", "lifestyle", "reality", "shows", "24/7"),
    )

    /** The broad sections, without a country, in the order they are offered. */
    val sectionNames: List<String> = sections.map { it.first }

    /** The country in front of a group or section ("UK" for "UK · Sports"), or null. */
    fun country(name: String): String? = name.indexOf(" · ").let { if (it > 0) name.substring(0, it) else null }

    /**
     * The section a live TV group belongs in ("Sports", or "US · Sports" when the group has a country in front), or
     * null when no keyword matches.
     */
    fun section(group: String): String? {
        val dot = group.indexOf(" · ")
        val country = if (dot >= 0) group.substring(0, dot) else null
        val body = (if (dot >= 0) group.substring(dot + 3) else group).lowercase()
        val words = body.split(Regex("""[^\p{L}\p{N}]+""")).filter { it.isNotEmpty() }.toMutableSet()
        if ("24/7" in body) words += "24/7"
        val found = sections.firstOrNull { (_, keys) -> keys.any { it in words } }?.first ?: return null
        return if (country != null) "$country · $found" else found
    }

    /** Sort key for A–Z: case ignored, a leading "The " ignored, numbers compared as numbers. */
    fun sortKey(name: String): String {
        var s = name.trim().lowercase()
        if (s.startsWith("the ")) s = s.substring(4)
        return Regex("[0-9]+").replace(s) { it.value.padStart(8, '0') }
    }

    /** A–Z by [name]; ties keep their order (sortedBy is stable). */
    fun <T> sortedAZ(items: List<T>, name: (T) -> String): List<T> = items.map { sortKey(name(it)) to it }.sortedBy { it.first }.map { it.second }

    /** Movies and series newest first; those without a date keep their order after the dated ones. */
    fun newestFirst(items: List<VodItem>): List<VodItem> =
        items.sortedWith(compareBy<VodItem> { it.added == null }.thenByDescending { it.added })
}
