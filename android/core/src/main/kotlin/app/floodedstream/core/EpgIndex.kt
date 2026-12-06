package app.floodedstream.core

import java.time.Instant

/** Fast lookup of guide data per channel. Channel ids match case-insensitively. */
class EpgIndex(programmes: Iterable<Programme>) {
    private val byChannel: Map<String, List<Programme>> = programmes
        .groupBy { it.channelId.lowercase() }
        .mapValues { (_, list) -> list.sortedBy { it.start } }

    val channelCount: Int get() = byChannel.size

    fun forChannel(channel: Channel): List<Programme> = byChannel[channel.epgKey.lowercase()].orEmpty()

    fun now(channel: Channel, time: Instant): Programme? = forChannel(channel).firstOrNull { it.isAiringAt(time) }

    fun next(channel: Channel, time: Instant): Programme? = forChannel(channel).firstOrNull { it.start > time }

    companion object {
        val Empty = EpgIndex(emptyList())
    }
}
