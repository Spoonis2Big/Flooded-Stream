package app.floodedstream.core

import java.time.Instant

/** A single live channel from an M3U playlist. */
data class Channel(
    val name: String,
    val streamUrl: String,
    val group: String? = null,
    val logoUrl: String? = null,
    val tvgId: String? = null,
    val tvgName: String? = null,
) {
    /** Key used to match this channel against XMLTV guide data. */
    val epgKey: String get() = tvgId?.takeIf { it.isNotBlank() } ?: tvgName ?: name
}

/** One programme (show) from XMLTV guide data. */
data class Programme(
    val channelId: String,
    val start: Instant,
    val stop: Instant,
    val title: String,
    val description: String? = null,
) {
    fun isAiringAt(time: Instant): Boolean = start <= time && time < stop

    /** How far through the programme [time] is, 0..1. */
    fun progressAt(time: Instant): Float {
        val total = stop.toEpochMilli() - start.toEpochMilli()
        if (total <= 0) return 0f
        return ((time.toEpochMilli() - start.toEpochMilli()).toFloat() / total).coerceIn(0f, 1f)
    }
}
