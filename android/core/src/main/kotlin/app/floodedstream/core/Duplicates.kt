package app.floodedstream.core

/**
 * Merges entries a playlist lists more than once: "ESPN FHD", "ESPN HD" and "ESPN 4K" become one channel that
 * plays the preferred version and keeps the others as backups. Movies and series listed in several categories,
 * or in several qualities, become one item too. Same rules as the Windows and Roku apps.
 */
object Duplicates {
    /** Which version plays first: full HD, HD, unmarked, then 4K, 8K and SD. HEVC and raw feeds go last. */
    private val preference = listOf("FHD", "HD", "", "4K", "8K", "SD")
    private val qualityWords = setOf("8K", "4K", "UHD", "FHD", "HD", "SD", "HEVC", "H265", "H.265", "H264", "RAW")
    private val slowWords = setOf("HEVC", "H265", "H.265", "RAW")

    /** Empty event slots share names like "No Event Streaming"; they are different channels. */
    private val placeholder = Regex("""\b(no event|no stream|offline|coming soon)""", RegexOption.IGNORE_CASE)

    /**
     * Merges live channels with the same name in the same group. Groups that differ only by a quality word
     * ("UK · Entertainment HEVC") are folded into the plain group when the playlist has one.
     * Channels whose guide ids differ are different channels and are never merged.
     */
    fun mergeChannels(channels: List<Channel>): List<Channel> {
        val groups = channels.mapNotNullTo(HashSet()) { it.group }
        val families = HashMap<String, String>()
        fun family(group: String?): String? = group?.let { g ->
            families.getOrPut(g) {
                val plain = withoutQuality(g)
                if (plain.isNotEmpty() && plain != g && plain in groups) plain else g
            }
        }

        val open = HashMap<Pair<String?, String>, MutableList<Channel>>()
        val clusters = ArrayList<MutableList<Channel>>()
        for (c in channels) {
            val key = key(c.name)
            if (key.isEmpty() || placeholder.containsMatchIn(c.name)) {
                clusters += mutableListOf(c)
                continue
            }
            val at = family(c.group) to key
            val list = open[at]
            if (list != null && list.all { sameGuide(it, c) }) {
                list += c
                continue
            }
            val fresh = mutableListOf(c)
            open[at] = fresh
            clusters += fresh
        }

        return clusters.map { list ->
            val group = family(list[0].group)
            if (list.size == 1) return@map if (list[0].group == group) list[0] else list[0].copy(group = group)
            val sorted = list.sortedBy { rank(it.name) }
            val best = sorted[0]
            best.copy(
                group = group,
                logoUrl = best.logoUrl ?: list.firstNotNullOfOrNull { it.logoUrl },
                tvgId = best.tvgId ?: list.firstNotNullOfOrNull { it.tvgId },
                tvgName = best.tvgName ?: list.firstNotNullOfOrNull { it.tvgName },
                alternates = best.alternates + sorted.drop(1).flatMap { it.streamUrls },
            )
        }
    }

    /**
     * Merges movies (or series) with the same name and year, wherever they are listed. An entry without a year
     * joins the one with the same name, when only one year is listed for it.
     * For movies the other versions' stream URLs become [VodItem.alternates]; for series, their ids.
     */
    fun mergeVod(items: List<VodItem>): List<VodItem> {
        val byKey = LinkedHashMap<Pair<String, Int?>, MutableList<VodItem>>()
        val clusters = ArrayList<MutableList<VodItem>>()
        for (item in items) {
            val key = key(item.name)
            if (key.isEmpty()) {
                clusters += mutableListOf(item)
                continue
            }
            byKey.getOrPut(key to item.year) { mutableListOf<VodItem>().also { clusters += it } } += item
        }

        // A name with no year joins the only dated entry of that name.
        val dated = byKey.keys.filter { it.second != null }.groupBy { it.first }
            .filterValues { it.size == 1 }.mapValues { byKey.getValue(it.value.single()) }
        for ((key, list) in byKey.filterKeys { it.second == null }) {
            val target = dated[key.first] ?: continue
            target += list
            clusters.removeAll { it === list }
        }
        return clusters.map(::merge)
    }

    private fun merge(list: List<VodItem>): VodItem {
        if (list.size == 1) return list[0]
        val sorted = list.sortedBy { rank(it.name) }
        val best = sorted[0]
        val others = if (best.kind == VodKind.Movie) {
            sorted.flatMap { it.streamUrls }.filter { it != best.streamUrl }
        } else {
            sorted.drop(1).map { it.id } + sorted.flatMap { it.alternates }
        }
        val categories = sorted.flatMap { listOfNotNull(it.categoryId) + it.moreCategoryIds }.distinct().filter { it != best.categoryId }
        val category = best.categoryId ?: categories.firstOrNull()
        return best.copy(
            posterUrl = best.posterUrl ?: list.firstNotNullOfOrNull { it.posterUrl },
            categoryId = category,
            rating = best.rating ?: list.firstNotNullOfOrNull { it.rating },
            year = best.year ?: list.firstNotNullOfOrNull { it.year },
            added = list.mapNotNull { it.added }.maxOrNull(),
            alternates = others.distinct(),
            moreCategoryIds = categories.filter { it != category },
        )
    }

    /** Keeps one episode per season and number; the others become its backup streams. */
    fun mergeEpisodes(episodes: List<Episode>): List<Episode> {
        val result = ArrayList<Episode>()
        val seen = HashMap<Pair<Int, Int>, Int>()
        for (e in episodes) {
            val at = if (e.number > 0) seen[e.season to e.number] else null
            if (at != null) {
                result[at] = result[at].let { it.copy(alternates = it.alternates + e.streamUrls) }
                continue
            }
            if (e.number > 0) seen[e.season to e.number] = result.size
            result += e
        }
        return result
    }

    /**
     * What makes two names the same: letters and digits, ignoring case, spacing, punctuation and quality words.
     * "+" is kept, so "Channel 4 +1" stays apart from "Channel 4".
     */
    fun key(name: String): String {
        val sb = StringBuilder(name.length)
        for (word in name.split(' ')) {
            if (word.isEmpty() || word.trim('[', ']', '(', ')').uppercase() in qualityWords) continue
            for (c in word) if (c.isLetterOrDigit() || c == '+') sb.append(c.lowercaseChar())
        }
        return sb.toString()
    }

    private fun withoutQuality(group: String) =
        group.split(' ').filter { it.isNotEmpty() && it.uppercase() !in qualityWords }.joinToString(" ")

    private fun sameGuide(a: Channel, b: Channel) =
        a.tvgId == null || b.tvgId == null || a.tvgId.equals(b.tvgId, ignoreCase = true)

    /** Lower plays first. Judged on the name's quality words. */
    private fun rank(name: String): Int {
        var quality = ""
        var slow = false
        for (word in name.split(' ')) {
            val w = word.trim('[', ']', '(', ')').uppercase()
            when {
                w in slowWords -> slow = true
                w == "UHD" -> quality = "4K"
                w.isNotEmpty() && w in preference -> quality = w
            }
        }
        return preference.indexOf(quality) * 2 + if (slow) 1 else 0
    }
}
