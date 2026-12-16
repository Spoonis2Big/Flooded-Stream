package app.floodedstream.core

import kotlinx.serialization.Serializable
import java.time.Instant

/**
 * A single live channel from an M3U playlist. [name] is the name shown, tidied by [TitleCleaner];
 * [rawName] is the name as the provider sent it, when it differs.
 */
@Serializable
data class Channel(
    val name: String,
    val streamUrl: String,
    val group: String? = null,
    val logoUrl: String? = null,
    val tvgId: String? = null,
    val tvgName: String? = null,
    val rawName: String? = null,
    /** Other versions of the same channel (another quality, a backup feed), tried in order when [streamUrl] fails. */
    val alternates: List<String> = emptyList(),
) {
    val originalName: String get() = rawName ?: name

    /** The preferred stream first, then the other versions. */
    val streamUrls: List<String> get() = if (alternates.isEmpty()) listOf(streamUrl) else listOf(streamUrl) + alternates

    /** Favorites are saved under a stream URL: any version of the channel counts. */
    fun isIn(favorites: Set<String>): Boolean = streamUrl in favorites || alternates.any { it in favorites }

    /** Key used to match this channel against XMLTV guide data. */
    val epgKey: String get() = tvgId?.takeIf { it.isNotBlank() } ?: tvgName ?: originalName
}

/** A channel as an XMLTV guide lists it: its id, its display names and its logo. */
data class GuideChannel(val id: String, val names: List<String>, val iconUrl: String? = null)

/** One programme (show) from XMLTV guide data. */
data class Programme(
    val channelId: String,
    val start: Instant,
    val stop: Instant,
    val title: String,
    val description: String? = null,
    /** The episode's own title ("The One with the Thumb"). */
    val subTitle: String? = null,
    val category: String? = null,
    /** "S2 E5", or the guide's own label. */
    val episode: String? = null,
    /** A first showing (XMLTV <new/> or <premiere>). */
    val isNew: Boolean = false,
) {
    /** "New · S2 E5 · The One with the Thumb · Comedy", or null when the guide has none of these. */
    val extra: String?
        get() = listOfNotNull(if (isNew) "New" else null, episode, subTitle, category)
            .filter { it.isNotBlank() }.joinToString(" · ").ifEmpty { null }

    fun isAiringAt(time: Instant): Boolean = start <= time && time < stop

    /** How far through the programme [time] is, 0..1. */
    fun progressAt(time: Instant): Float {
        val total = stop.toEpochMilli() - start.toEpochMilli()
        if (total <= 0) return 0f
        return ((time.toEpochMilli() - start.toEpochMilli()).toFloat() / total).coerceIn(0f, 1f)
    }
}
