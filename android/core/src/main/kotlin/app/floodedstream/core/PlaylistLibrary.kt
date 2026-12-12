package app.floodedstream.core

import java.net.URI

/**
 * Movies and series found inside an M3U playlist. Xtream-style playlists put on-demand entries at
 * …/movie/… and …/series/… URLs; episodes are grouped into shows by "S01E02"-style names.
 */
class PlaylistLibrary(private val movies: List<Channel>, private val episodes: List<Channel>) : VodLibrary {
    val isEmpty: Boolean get() = movies.isEmpty() && episodes.isEmpty()

    private val episodesByShow: Map<String, List<Episode>> by lazy {
        episodes.mapIndexed { index, c ->
            val p = parseEpisode(TitleCleaner.clean(c.originalName).title)
            // No "S01E02": a one-episode show, named as it is.
            val (number, title) = if (p.episode == 0) index + 1 to p.show else p.episode to p.title
            showKey(c) to Episode(
                c.streamUrl, p.season, number,
                title.ifBlank { "Episode $number" }, c.streamUrl, imageUrl = c.logoUrl,
            )
        }.groupBy({ it.first }, { it.second }).mapValues { Duplicates.mergeEpisodes(it.value) }
    }

    override suspend fun load(kind: VodKind): VodCatalog =
        if (kind == VodKind.Movie) movieCatalog() else seriesCatalog()

    override suspend fun details(item: VodItem): VodDetails {
        if (item.kind == VodKind.Movie) return VodDetails.None
        val seasons = episodesByShow[item.id].orEmpty()
            .groupBy { it.season }.toSortedMap()
            .map { (n, eps) -> Season(n, "Season $n", eps.sortedBy { it.number }) }
        return VodDetails(seasons = seasons)
    }

    private fun movieCatalog() = VodCatalog(
        categoriesOf(movies),
        Duplicates.mergeVod(
            movies.map {
                val year = TitleCleaner.clean(it.originalName).year ?: VodText.year(it.originalName)
                VodItem(VodKind.Movie, it.streamUrl, it.name, it.logoUrl, it.group, year = year, streamUrl = it.streamUrl)
            },
        ),
    )

    private fun seriesCatalog() = VodCatalog(
        categoriesOf(episodes),
        episodes.groupBy { showKey(it) }.map { (key, group) ->
            val first = group.first()
            val clean = TitleCleaner.clean(first.originalName)
            VodItem(
                VodKind.Series, key, parseEpisode(clean.title).show, first.logoUrl, first.group,
                year = clean.year ?: VodText.year(first.originalName),
                moreCategoryIds = group.mapNotNull { it.group }.distinct().filter { it != first.group },
            )
        },
    )

    data class ParsedEpisode(val show: String, val season: Int, val episode: Int, val title: String)

    companion object {
        private val episodePattern =
            Regex("""^(.+?)[\s._\-:]*S(\d{1,2})[\s._\-]*E(\d{1,3})\b[\s._\-:]*(.*)$""", RegexOption.IGNORE_CASE) // show, season, episode, title

        /** Splits a playlist into live channels and on-demand entries. Live channels listed twice are merged. */
        fun split(channels: List<Channel>): Pair<List<Channel>, PlaylistLibrary> {
            val live = ArrayList<Channel>()
            val movies = ArrayList<Channel>()
            val episodes = ArrayList<Channel>()
            for (c in channels) when (classify(c.streamUrl)) {
                VodKind.Movie -> movies += c
                VodKind.Series -> episodes += c
                null -> live += c
            }
            return Duplicates.mergeChannels(live) to PlaylistLibrary(movies, episodes)
        }

        fun classify(url: String): VodKind? {
            val path = try {
                URI(url).takeIf { it.isAbsolute }?.path
            } catch (_: Exception) {
                null
            } ?: return null
            return when {
                path.contains("/movie/", ignoreCase = true) -> VodKind.Movie
                path.contains("/series/", ignoreCase = true) -> VodKind.Series
                else -> null
            }
        }

        /** "Show Name S02 E05 Title" → ("Show Name", 2, 5, "Title"). Unmatched names are one-episode shows. */
        fun parseEpisode(name: String): ParsedEpisode {
            val m = episodePattern.find(name.trim()) ?: return ParsedEpisode(name.trim(), 1, 0, "")
            return ParsedEpisode(
                m.groupValues[1].trim(' ', '-', '.', '_', ':'),
                m.groupValues[2].toInt(),
                m.groupValues[3].toInt(),
                m.groupValues[4].trim(),
            )
        }

        /** Episodes are grouped by the cleaned show name, so "EN - Show (2019) S01E01" and "Show S01E02" match. */
        private fun showKey(episode: Channel) = parseEpisode(TitleCleaner.clean(episode.originalName).title).show.lowercase()

        private fun categoriesOf(entries: List<Channel>) =
            entries.mapNotNull { it.group }.distinct().map { VodCategory(it, it) }
    }
}
