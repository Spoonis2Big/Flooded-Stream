package app.floodedstream.core

import java.time.Instant
import java.util.Locale

enum class VodKind { Movie, Series }

data class VodCategory(val id: String, val name: String)

/** A movie or a series in the on-demand library. */
data class VodItem(
    val kind: VodKind,
    val id: String,
    val name: String,
    val posterUrl: String? = null,
    val categoryId: String? = null,
    val rating: Double? = null,
    val year: Int? = null,
    val added: Instant? = null,
    /** Movies only; series are played per episode. */
    val streamUrl: String? = null,
    /** Other versions: stream URLs of a movie, ids of a series. */
    val alternates: List<String> = emptyList(),
    /** Other categories a merged movie or series was listed in. */
    val moreCategoryIds: List<String> = emptyList(),
) {
    fun inCategory(id: String): Boolean = categoryId == id || id in moreCategoryIds

    /** A movie's preferred stream first, then its other versions. */
    val streamUrls: List<String> get() = streamUrl?.let { listOf(it) + alternates }.orEmpty()

    val ratingText: String? get() = rating?.takeIf { it > 0 }?.let { "★ " + String.format(Locale.ROOT, "%.1f", it) }
    val subtitle: String?
        get() = listOfNotNull(year?.toString(), ratingText).takeIf { it.isNotEmpty() }?.joinToString("  ·  ")
}

data class VodCatalog(val categories: List<VodCategory>, val items: List<VodItem>) {
    /**
     * The catalog as the apps show it: look-alike categories merged (see [CategoryRules.families]), categories A–Z,
     * those in [hidden] (category ids) left out with the items listed only there, and items newest first.
     */
    fun tidied(hidden: Set<String> = emptySet()): VodCatalog {
        val names = CategoryRules.families(categories.map { it.name })
        val canonical = HashMap<String, String>()
        val firstOfFamily = HashMap<String, String>()
        val merged = ArrayList<VodCategory>()
        for (c in categories) {
            val name = names[c.name] ?: c.name
            val first = firstOfFamily[name]
            if (first != null) {
                canonical[c.id] = first
            } else {
                firstOfFamily[name] = c.id
                canonical[c.id] = c.id
                merged += VodCategory(c.id, name)
            }
        }
        val list = items.mapNotNull { item ->
            val all = (listOfNotNull(item.categoryId) + item.moreCategoryIds).map { canonical[it] ?: it }.distinct()
            val ids = all.filter { it !in hidden }
            if (all.isNotEmpty() && ids.isEmpty()) return@mapNotNull null
            item.copy(categoryId = ids.firstOrNull(), moreCategoryIds = ids.drop(1))
        }
        return VodCatalog(CategoryRules.sortedAZ(merged.filter { it.id !in hidden }) { it.name }, CategoryRules.newestFirst(list))
    }

    /** Categories that [tidied] would leave out, merged and A–Z, for the settings screen. */
    fun hiddenCategories(hidden: Set<String>): List<VodCategory> =
        copy(items = emptyList()).tidied().categories.filter { it.id in hidden }

    companion object {
        val Empty = VodCatalog(emptyList(), emptyList())
    }
}

data class Episode(
    val id: String,
    val season: Int,
    val number: Int,
    val title: String,
    val streamUrl: String,
    val plot: String? = null,
    val duration: String? = null,
    val imageUrl: String? = null,
    val alternates: List<String> = emptyList(),
) {
    val streamUrls: List<String> get() = listOf(streamUrl) + alternates
    val label: String get() = String.format(Locale.ROOT, "S%02dE%02d", season, number)
}

data class Season(val number: Int, val name: String, val episodes: List<Episode>)

/** Extra information loaded when a movie or series is opened. */
data class VodDetails(
    val plot: String? = null,
    val genre: String? = null,
    val cast: String? = null,
    val director: String? = null,
    val duration: String? = null,
    val releaseDate: String? = null,
    val backdropUrl: String? = null,
    val seasons: List<Season> = emptyList(),
    /** From TMDB, when the provider has none. */
    val posterUrl: String? = null,
    val rating: Double? = null,
    val year: Int? = null,
) {
    companion object {
        val None = VodDetails()
    }
}

/** Where movies and series come from: an Xtream Codes account, or the M3U playlist itself. */
interface VodLibrary {
    suspend fun load(kind: VodKind): VodCatalog
    suspend fun details(item: VodItem): VodDetails
}

object VodText {
    private val yearInName = Regex("""[(\[]((19|20)\d\d)[)\]]""") // no named groups: Android only has them from API 26

    /** Year from a release date ("2019-05-01") or, failing that, from the title ("Movie (2019)"). */
    fun year(name: String?, releaseDate: String? = null): Int? {
        releaseDate?.takeIf { it.length >= 4 }?.substring(0, 4)?.toIntOrNull()?.let { if (it in 1901..2099) return it }
        return name?.let { yearInName.find(it) }?.groupValues?.get(1)?.toInt()
    }
}
