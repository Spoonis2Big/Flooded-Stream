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
) {
    val ratingText: String? get() = rating?.takeIf { it > 0 }?.let { "★ " + String.format(Locale.ROOT, "%.1f", it) }
    val subtitle: String?
        get() = listOfNotNull(year?.toString(), ratingText).takeIf { it.isNotEmpty() }?.joinToString("  ·  ")
}

data class VodCatalog(val categories: List<VodCategory>, val items: List<VodItem>) {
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
) {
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
