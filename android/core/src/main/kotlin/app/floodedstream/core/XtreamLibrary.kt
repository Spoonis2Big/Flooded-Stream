package app.floodedstream.core

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.time.Instant

/** Movies and series from an Xtream Codes account's player_api.php. */
class XtreamLibrary(private val http: Http, private val account: XtreamAccount) : VodLibrary {
    override suspend fun load(kind: VodKind): VodCatalog = coroutineScope {
        val (categoriesAction, itemsAction) =
            if (kind == VodKind.Movie) "get_vod_categories" to "get_vod_streams" else "get_series_categories" to "get_series"
        val categories = async { getJson(account.apiUrl(categoriesAction)) }
        val items = async { getJson(account.apiUrl(itemsAction)) }
        VodCatalog(
            XtreamParser.categories(categories.await()),
            Duplicates.mergeVod(if (kind == VodKind.Movie) XtreamParser.movies(items.await(), account) else XtreamParser.series(items.await())),
        )
    }

    override suspend fun details(item: VodItem): VodDetails {
        if (item.kind == VodKind.Movie) {
            return XtreamParser.movieDetails(getJson(account.apiUrl("get_vod_info", "&vod_id=${XtreamAccount.escape(item.id)}")))
        }
        // A merged series lists its other versions' ids: use the first one that has episodes.
        var first: VodDetails? = null
        for (id in listOf(item.id) + item.alternates) {
            val details = try {
                XtreamParser.seriesDetails(getJson(account.apiUrl("get_series_info", "&series_id=${XtreamAccount.escape(id)}")), account)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (id == item.id) throw e else continue // a backup version failed: keep what we have
            }
            if (details.seasons.isNotEmpty()) return details
            if (first == null) first = details
        }
        return first ?: VodDetails.None
    }

    private suspend fun getJson(url: String): JsonElement = XtreamParser.parse(http.getText(url))
}

/**
 * Parses Xtream API responses. Panels differ a lot (numbers sent as strings, "" instead of null,
 * arrays instead of objects), so every read is defensive. Port of FadedStreamz.Core.XtreamParser.
 */
object XtreamParser {
    private val json = Json { isLenient = true; ignoreUnknownKeys = true }

    fun parse(text: String): JsonElement = try {
        json.parseToJsonElement(text)
    } catch (_: Exception) {
        JsonNull
    }

    fun categories(root: JsonElement): List<VodCategory> {
        val categories = array(root).mapNotNull { c ->
            val id = str(c, "category_id") ?: return@mapNotNull null
            id to (str(c, "category_name") ?: "Other")
        }
        val names = TitleCleaner.cleanGroups(categories.map { it.second })
        return categories.map { (id, name) -> VodCategory(id, names.getValue(name)) }
    }

    /**
     * Live channels from get_live_streams, grouped by get_live_categories, in the shape [M3uParser] gives (names
     * tidied, the provider's name kept as rawName). Channels keep the order of their categories, as the provider lists
     * them; channels in no known category come last. Same as the Roku and iPhone apps.
     */
    fun liveChannels(streams: JsonElement, categoriesJson: JsonElement, account: XtreamAccount): List<Channel> {
        val groups = categories(categoriesJson)
        val names = groups.associate { it.id to it.name }
        val byCategory = HashMap<String, MutableList<Channel>>()
        val loose = ArrayList<Channel>()
        for (s in array(streams)) {
            val id = str(s, "stream_id") ?: continue
            val raw = str(s, "name").orEmpty()
            val name = TitleCleaner.fixCaps(TitleCleaner.clean(raw).display).ifEmpty { raw.ifEmpty { "Untitled" } }
            val categoryId = str(s, "category_id")
            val group = categoryId?.let { names[it] }
            val channel = Channel(
                name, account.liveUrl(id), group,
                logoUrl = url(str(s, "stream_icon")),
                tvgId = str(s, "epg_channel_id"),
                rawName = raw.takeIf { it.isNotEmpty() && it != name },
            )
            if (categoryId != null && group != null) byCategory.getOrPut(categoryId) { ArrayList() } += channel else loose += channel
        }
        return groups.flatMap { byCategory.remove(it.id).orEmpty() } + loose
    }

    fun movies(root: JsonElement, account: XtreamAccount): List<VodItem> = array(root).mapNotNull { m ->
        val id = str(m, "stream_id") ?: return@mapNotNull null
        val name = str(m, "name") ?: "Untitled"
        val clean = TitleCleaner.clean(name)
        VodItem(
            VodKind.Movie, id, clean.display,
            posterUrl = url(str(m, "stream_icon", "cover")),
            categoryId = str(m, "category_id"),
            rating = num(m, "rating"),
            year = VodText.year(name, str(m, "year", "releaseDate", "releasedate")) ?: clean.year,
            added = unix(m, "added"),
            streamUrl = account.movieUrl(id, str(m, "container_extension")),
        )
    }

    fun series(root: JsonElement): List<VodItem> = array(root).mapNotNull { s ->
        val id = str(s, "series_id") ?: return@mapNotNull null
        val name = str(s, "name") ?: "Untitled"
        val clean = TitleCleaner.clean(name)
        VodItem(
            VodKind.Series, id, clean.display,
            posterUrl = url(str(s, "cover", "stream_icon")),
            categoryId = str(s, "category_id"),
            rating = num(s, "rating"),
            year = VodText.year(name, str(s, "releaseDate", "release_date", "year")) ?: clean.year,
            added = unix(s, "last_modified", "added"),
        )
    }

    fun movieDetails(root: JsonElement): VodDetails {
        val i = obj(root, "info") as? JsonObject ?: return VodDetails.None // some panels send "info": []
        return VodDetails(
            plot = str(i, "plot", "description"),
            genre = str(i, "genre"),
            cast = str(i, "cast", "actors"),
            director = str(i, "director"),
            duration = str(i, "duration"),
            releaseDate = str(i, "releasedate", "release_date", "releaseDate"),
            backdropUrl = url(firstOf(i, "backdrop_path") ?: str(i, "movie_image", "cover_big")),
        )
    }

    fun seriesDetails(root: JsonElement, account: XtreamAccount): VodDetails {
        val info = obj(root, "info") as? JsonObject
        val seasonNames = array(obj(root, "seasons"))
            .mapNotNull { s -> num(s, "season_number")?.toInt()?.let { it to str(s, "name") } }
            .groupBy({ it.first }, { it.second })
            .mapValues { it.value.first() }

        // "episodes" is usually { "1": [...], "2": [...] } but some panels send [[...], [...]].
        val episodeLists: List<JsonElement> = when (val eps = obj(root, "episodes")) {
            is JsonObject -> eps.values.toList()
            is JsonArray -> eps
            else -> emptyList()
        }

        val episodes = episodeLists.flatMap { array(it) }.mapNotNull { e ->
            val id = str(e, "id") ?: return@mapNotNull null
            val epInfo = obj(e, "info")
            val number = num(e, "episode_num")?.toInt() ?: 0
            Episode(
                id,
                season = num(e, "season")?.toInt() ?: 1,
                number = number,
                title = TitleCleaner.episodeTitle(str(e, "title"), number),
                streamUrl = account.episodeUrl(id, str(e, "container_extension")),
                plot = epInfo?.let { str(it, "plot") },
                duration = epInfo?.let { str(it, "duration") },
                imageUrl = epInfo?.let { url(str(it, "movie_image")) },
            )
        }

        val seasons = episodes.groupBy { it.season }.toSortedMap().map { (n, eps) ->
            Season(n, seasonNames[n]?.takeIf { it.isNotBlank() } ?: "Season $n", eps.sortedBy { it.number })
        }

        return VodDetails(
            plot = info?.let { str(it, "plot") },
            genre = info?.let { str(it, "genre") },
            cast = info?.let { str(it, "cast") },
            director = info?.let { str(it, "director") },
            releaseDate = info?.let { str(it, "releaseDate", "release_date") },
            backdropUrl = info?.let { url(firstOf(it, "backdrop_path") ?: str(it, "cover")) },
            seasons = seasons,
        )
    }

    // ---------- tolerant JSON helpers ----------

    private fun array(e: JsonElement?): List<JsonElement> = (e as? JsonArray) ?: emptyList()

    private fun obj(e: JsonElement, name: String): JsonElement? =
        (e as? JsonObject)?.get(name)?.takeIf { it is JsonObject || it is JsonArray }

    private fun str(e: JsonElement, vararg names: String): String? {
        val o = e as? JsonObject ?: return null
        for (name in names) {
            val v = o[name] as? JsonPrimitive ?: continue
            if (v is JsonNull) continue
            val s = v.content.trim()
            if (s.isNotEmpty()) return s
        }
        return null
    }

    private fun num(e: JsonElement, name: String): Double? = str(e, name)?.toDoubleOrNull()

    private fun unix(e: JsonElement, vararg names: String): Instant? =
        str(e, *names)?.toLongOrNull()?.takeIf { it > 0 }?.let { Instant.ofEpochSecond(it) }

    /** backdrop_path is an array of URLs on most panels, a plain string on some. */
    private fun firstOf(e: JsonElement, name: String): String? = when (val v = (e as? JsonObject)?.get(name)) {
        is JsonArray -> v.firstNotNullOfOrNull { (it as? JsonPrimitive)?.takeIf { p -> p.isString }?.content?.takeIf { s -> s.isNotBlank() } }
        is JsonPrimitive -> v.takeIf { it.isString }?.content
        else -> null
    }

    private fun url(s: String?): String? =
        s?.takeIf { it.startsWith("http://", ignoreCase = true) || it.startsWith("https://", ignoreCase = true) }
}
