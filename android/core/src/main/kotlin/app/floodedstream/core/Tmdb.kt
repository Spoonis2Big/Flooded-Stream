package app.floodedstream.core

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import java.net.URLEncoder
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.abs
import kotlin.math.roundToInt

/** What TMDB knows about a movie or series. Any field can be missing. */
data class TmdbInfo(
    val id: Int,
    val plot: String? = null,
    val genre: String? = null,
    val cast: String? = null,
    val director: String? = null,
    val duration: String? = null,
    val releaseDate: String? = null,
    val posterUrl: String? = null,
    val backdropUrl: String? = null,
    val rating: Double? = null,
    val year: Int? = null,
)

class TmdbKeyException(message: String) : Exception(message)

/**
 * Looks movies and series up on The Movie Database (themoviedb.org) with the user's own free API key.
 * Either kind of key works: the short "API key" or the long "API read access token".
 * Lookups are remembered for as long as the app runs. Port of FadedStreamz.Core.TmdbClient.
 */
class TmdbClient(
    key: String,
    private val language: String = "en-US",
    private val fetch: suspend (url: String, headers: Map<String, String>) -> String,
) {
    constructor(http: Http, key: String, language: String = "en-US") : this(key, language, { url, headers -> http.getText(url, headers) })

    val key: String = key.trim()
    private val cache = ConcurrentHashMap<String, CompletableDeferred<TmdbInfo?>>()

    /** Finds the best match for a title from the provider, or null when TMDB has no convincing one. */
    suspend fun find(kind: VodKind, name: String, year: Int?): TmdbInfo? {
        val query = TmdbParser.query(name)
        if (query.isEmpty()) return null
        val cacheKey = "$kind|$query|$year"
        val fresh = CompletableDeferred<TmdbInfo?>()
        val existing = cache.putIfAbsent(cacheKey, fresh)
        if (existing != null) return existing.await()
        return try {
            lookUp(kind, query, year).also { fresh.complete(it) }
        } catch (e: Throwable) {
            cache.remove(cacheKey) // a failure (no connection, a bad key) is tried again next time
            fresh.completeExceptionally(e)
            throw e
        }
    }

    private suspend fun lookUp(kind: VodKind, query: String, year: Int?): TmdbInfo? {
        val type = if (kind == VodKind.Movie) "movie" else "tv"
        val yearParam = if (kind == VodKind.Movie) "primary_release_year" else "first_air_date_year"
        val q = URLEncoder.encode(query, "UTF-8").replace("+", "%20")
        var id: Int? = null
        if (year != null) id = TmdbParser.bestMatch(get("/search/$type?query=$q&$yearParam=$year"), query, year)
        if (id == null) id = TmdbParser.bestMatch(get("/search/$type?query=$q"), query, year)
        if (id == null) return null
        return TmdbParser.details(get("/$type/$id?append_to_response=credits"), kind)
    }

    private suspend fun get(path: String): JsonElement {
        var url = "$API$path${if ('?' in path) '&' else '?'}language=${URLEncoder.encode(language, "UTF-8")}"
        val headers = if (isReadToken(key)) mapOf("Authorization" to "Bearer $key") else emptyMap()
        if (!isReadToken(key)) url += "&api_key=" + URLEncoder.encode(key, "UTF-8")
        val text = try {
            fetch(url, headers)
        } catch (e: HttpStatusException) {
            if (e.code == 401) throw TmdbKeyException("TMDB didn't accept the API key. Check it in settings.")
            throw e
        }
        return XtreamParser.parse(text)
    }

    companion object {
        private const val API = "https://api.themoviedb.org/3"

        /** The "API read access token" is a long JWT ("eyJ…"); the "API key" is 32 hex characters. */
        fun isReadToken(key: String) = key.length > 40 && key.startsWith("eyJ")
    }
}

/** Reads TMDB responses. Port of FadedStreamz.Core.TmdbParser. */
object TmdbParser {
    const val IMAGE_BASE = "https://image.tmdb.org/t/p/"
    private val countrySuffix = Regex("""\s*[(\[][A-Za-z]{2,3}[)\]]\s*$""")

    /** What to search for: the cleaned title without quality, year or country ("The Office (US) HD" → "The Office"). */
    fun query(name: String): String = countrySuffix.replace(TitleCleaner.clean(name).title, "").trim()

    /**
     * Picks a search result: the first whose title (or original title) is the same as the query, preferring the
     * right year. With no title match, a result of the right year in the top three will do. Otherwise none.
     */
    fun bestMatch(search: JsonElement, query: String, year: Int?): Int? {
        val results = (search as? JsonObject)?.get("results") as? JsonArray ?: return null
        val key = Duplicates.key(query)
        var best: Int? = null
        var bestScore = 0
        var index = 0
        for (r in results) {
            val id = int(r, "id") ?: continue
            val sameTitle = listOf("title", "name", "original_title", "original_name").any { p -> str(r, p)?.let { Duplicates.key(it) == key } == true }
            val resultYear = yearOf(str(r, "release_date") ?: str(r, "first_air_date"))
            val yearScore = if (year == null || resultYear == null) 0 else when (abs(year - resultYear)) {
                0 -> 2
                1 -> 1
                else -> -10
            }
            val score = if (sameTitle) 3 + yearScore else if (yearScore == 2 && index < 3) 1 else 0
            if (score > bestScore) {
                best = id
                bestScore = score
                if (score >= 5) break
            }
            index++
        }
        return best
    }

    fun details(d: JsonElement, kind: VodKind): TmdbInfo {
        val genres = names(d, "genres")
        val credits = (d as? JsonObject)?.get("credits")
        val cast = credits?.let { names(it, "cast", 6) }.orEmpty()
        val directors = if (kind == VodKind.Movie) {
            ((credits as? JsonObject)?.get("crew") as? JsonArray).orEmpty()
                .filter { str(it, "job") == "Director" }.mapNotNull { str(it, "name") }.distinct()
        } else {
            emptyList()
        }
        val minutes = if (kind == VodKind.Movie) int(d, "runtime")
        else (((d as? JsonObject)?.get("episode_run_time") as? JsonArray)?.firstOrNull() as? JsonPrimitive)?.intOrNull
        val date = str(d, if (kind == VodKind.Movie) "release_date" else "first_air_date")
        val votes = int(d, "vote_count") ?: 0
        val average = ((d as? JsonObject)?.get("vote_average") as? JsonPrimitive)?.doubleOrNull
        val rating = if (votes > 0 && average != null && average > 0) (average * 10).roundToInt() / 10.0 else null
        return TmdbInfo(
            int(d, "id") ?: 0,
            plot = str(d, "overview"),
            genre = genres.takeIf { it.isNotEmpty() }?.joinToString(", "),
            cast = cast.takeIf { it.isNotEmpty() }?.joinToString(", "),
            director = directors.takeIf { it.isNotEmpty() }?.joinToString(", "),
            duration = minutes?.takeIf { it > 0 }?.let(::minutes),
            releaseDate = date,
            posterUrl = image(str(d, "poster_path"), "w500"),
            backdropUrl = image(str(d, "backdrop_path"), "w1280"),
            rating = rating,
            year = yearOf(date),
        )
    }

    /** The provider's details, with the blanks filled in from TMDB. The provider's own values win. */
    fun fill(details: VodDetails, info: TmdbInfo?): VodDetails = if (info == null) details else details.copy(
        plot = details.plot ?: info.plot,
        genre = details.genre ?: info.genre,
        cast = details.cast ?: info.cast,
        director = details.director ?: info.director,
        duration = details.duration ?: info.duration,
        releaseDate = details.releaseDate ?: info.releaseDate,
        backdropUrl = details.backdropUrl ?: info.backdropUrl,
        posterUrl = details.posterUrl ?: info.posterUrl,
        rating = details.rating ?: info.rating,
        year = details.year ?: info.year,
    )

    /** "1h 52m", "45m". */
    fun minutes(m: Int): String = if (m >= 60) "${m / 60}h ${(m % 60).toString().padStart(2, '0')}m" else "${m}m"

    private fun image(path: String?, size: String) = path?.takeIf { it.isNotEmpty() }?.let { IMAGE_BASE + size + it }

    private fun yearOf(date: String?): Int? = date?.takeIf { it.length >= 4 }?.substring(0, 4)?.toIntOrNull()?.takeIf { it > 1800 }

    private fun names(e: JsonElement, property: String, max: Int = Int.MAX_VALUE): List<String> =
        ((e as? JsonObject)?.get(property) as? JsonArray).orEmpty().mapNotNull { str(it, "name") }.take(max)

    private fun str(e: JsonElement, name: String): String? =
        ((e as? JsonObject)?.get(name) as? JsonPrimitive)?.takeIf { it.isString }?.content?.trim()?.takeIf { it.isNotEmpty() }

    private fun int(e: JsonElement, name: String): Int? =
        ((e as? JsonObject)?.get(name) as? JsonPrimitive)?.takeIf { !it.isString }?.intOrNull
}

/** TMDB's details for an item, or null; failures other than cancellation become [onProblem] calls. */
suspend fun TmdbClient?.findOrNull(item: VodItem, onProblem: (String) -> Unit): TmdbInfo? {
    if (this == null) return null
    return try {
        find(item.kind, item.name, item.year)
    } catch (e: CancellationException) {
        throw e
    } catch (e: TmdbKeyException) {
        onProblem(e.message.orEmpty())
        null
    } catch (e: Exception) {
        onProblem("Couldn't reach TMDB: ${e.message ?: e.javaClass.simpleName}")
        null
    }
}
