package app.floodedstream.core

import java.time.Instant
import java.util.concurrent.ConcurrentHashMap

/** ConcurrentHashMap can't hold null. */
internal data class Match(val id: String?)

/**
 * Fast lookup of guide data per channel. A channel is matched by its guide id (tvg-id) when the guide has it,
 * otherwise by [ChannelMatcher]. Ids match case-insensitively.
 */
class EpgIndex(programmes: Iterable<Programme>, channels: Iterable<GuideChannel> = emptyList()) {
    constructor(guide: XmltvGuide) : this(guide.programmes, guide.channels)

    private val byChannel: Map<String, List<Programme>> = programmes
        .groupBy { it.channelId.lowercase() }
        .mapValues { (_, list) -> list.sortedBy { it.start } }
    private val channels: Map<String, GuideChannel> = HashMap<String, GuideChannel>().apply {
        for (c in channels) putIfAbsent(c.id.lowercase(), c)
    }
    private val matches = ConcurrentHashMap<String, Match>()

    /** Built the first time a channel needs a fuzzy match. Only guide channels that have programmes count. */
    private val matcher by lazy {
        ChannelMatcher(byChannel.values.map { list ->
            val id = list[0].channelId
            this.channels[id.lowercase()]?.copy(id = id) ?: GuideChannel(id, emptyList())
        })
    }

    val channelCount: Int get() = byChannel.size

    /** Every programme, grouped by channel (for saving the guide). */
    val allProgrammes: List<Programme> get() = byChannel.values.flatten()

    /** The guide's channels (for saving the guide). */
    val guideChannels: Collection<GuideChannel> get() = channels.values

    fun forChannel(channel: Channel): List<Programme> = guideId(channel)?.let { byChannel[it.lowercase()] }.orEmpty()

    fun now(channel: Channel, time: Instant): Programme? = forChannel(channel).firstOrNull { it.isAiringAt(time) }

    fun next(channel: Channel, time: Instant): Programme? = forChannel(channel).firstOrNull { it.start > time }

    /** The guide's logo for a channel, for channels the playlist gives none. */
    fun logoFor(channel: Channel): String? = guideId(channel)?.let { channels[it.lowercase()]?.iconUrl }

    /** The guide's id for a channel, or null when it has none that fits. */
    fun guideId(channel: Channel): String? {
        if (byChannel.isEmpty()) return null
        for (exact in listOf(channel.tvgId, channel.epgKey, channel.tvgName, channel.originalName, channel.name)) {
            if (!exact.isNullOrBlank()) byChannel[exact.lowercase()]?.let { return it[0].channelId } // the guide's spelling
        }
        return matches.getOrPut(channel.streamUrl + "\n" + channel.epgKey) { Match(matcher.find(channel)) }.id
    }

    companion object {
        val Empty = EpgIndex(emptyList())
    }
}
