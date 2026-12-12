package app.floodedstream.core

import java.time.Instant
import java.util.concurrent.ConcurrentHashMap

/**
 * Fast lookup of guide data per channel. A channel is matched by its guide id (tvg-id) when the guide has it;
 * otherwise by name, by guide id written another way ("SkyAtlantic.uk" for "Sky Atlantic"), or by a US station's
 * call sign ("(KCAL)"). A fuzzy match is only used when exactly one guide channel fits: no guide is better
 * than another channel's guide. Ids match case-insensitively.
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
    private val matcher by lazy { Matcher() }

    /** ConcurrentHashMap can't hold null. */
    private data class Match(val id: String?)

    val channelCount: Int get() = byChannel.size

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

    /** The indexes for fuzzy matching, built the first time a channel needs one. */
    private inner class Matcher {
        private val byIdKey = HashMap<String, MutableList<String>>()
        private val byNameKey = HashMap<String, MutableList<String>>()
        private val byCallSign = HashMap<String, MutableList<String>>()

        init {
            for (list in byChannel.values) { // only channels that have programmes
                val id = list[0].channelId
                add(byIdKey, Duplicates.key(withoutCountry(id)), id)
                add(byNameKey, nameKey(withoutCountry(id)), id)
                callSigns(id).forEach { add(byCallSign, it, id) }
                val channel = channels[id.lowercase()] ?: continue
                for (name in channel.names) {
                    add(byNameKey, nameKey(name), id)
                    callSigns(name).forEach { add(byCallSign, it, id) }
                }
            }
        }

        fun find(channel: Channel): String? {
            val country = countryOf(channel)
            val network = firstWord(channel.name)
            val tries = sequenceOf(
                { channel.tvgId?.let { lookup(byIdKey, Duplicates.key(withoutCountry(it))) }.orEmpty() },
                { (callSigns(channel.originalName) + callSigns(channel.tvgId)).flatMap { lookup(byCallSign, it) } },
                { lookup(byNameKey, nameKey(channel.originalName)) + lookup(byNameKey, nameKey(channel.name)) },
                { channel.tvgName?.let { lookup(byNameKey, nameKey(it)) }.orEmpty() },
            )
            for (candidates in tries) {
                pick(candidates().distinctBy { it.lowercase() }, country, network)?.let { return it }
            }
            return null
        }

        /** The one candidate, narrowed by country and then by network name ("FOX" in "FOX 40 …") if needed. */
        private fun pick(candidates: List<String>, country: String?, network: String?): String? {
            var ids = candidates
            if (ids.size <= 1) return ids.firstOrNull()
            if (country != null) {
                val local = ids.filter { countryOfId(it).equals(country, ignoreCase = true) }
                if (local.size == 1) return local[0]
                if (local.size > 1) ids = local
            }
            if (network != null) {
                val named = ids.filter { id -> namesOf(id).any { firstWord(it) == network } }
                if (named.size == 1) return named[0]
            }
            return null
        }

        private fun namesOf(id: String): List<String> {
            val plain = withoutCountry(id).replace(idPrefix, "") // "loc.FOX (WTWC-DT2) …" → "FOX (WTWC-DT2) …"
            return listOf(plain) + channels[id.lowercase()]?.names.orEmpty()
        }

        private fun lookup(map: Map<String, List<String>>, key: String): List<String> =
            if (key.isEmpty()) emptyList() else map[key].orEmpty()

        private fun add(map: HashMap<String, MutableList<String>>, key: String, id: String) {
            if (key.isEmpty()) return
            val ids = map.getOrPut(key) { ArrayList() }
            if (id !in ids) ids += id
        }
    }

    companion object {
        val Empty = EpgIndex(emptyList())

        /** "KCAL" in "CBS 9 Los Angeles CA (KCAL)", "loc.FOX (WTWC-DT2) Tallahassee, FL" or "KCAL.us". */
        private val callSign = Regex("""(?:\(|^|\.)([KW][A-Z]{2,3})(?:-[A-Z0-9]+)?(?:\)|\.[a-z]{2}$|$)""")

        /** A two-letter country at either end of a guide id: "SkyAtlantic.uk", "uk.Eurosport 1". */
        private val idCountry = Regex("""^([a-zA-Z]{2})\.|\.([a-zA-Z]{2})$""")

        /** A provider's own lower-case prefix on a guide id: "loc." in "loc.FOX (WTWC-DT2) Tallahassee, FL". */
        private val idPrefix = Regex("""^[a-z]{2,4}\.""")

        /** A name as a key: cleaned ("US: ESPN HD" → "ESPN"), then letters and digits only. */
        private fun nameKey(name: String?): String =
            if (name.isNullOrBlank()) "" else Duplicates.key(TitleCleaner.clean(name).title)

        private fun callSigns(s: String?): List<String> =
            s?.let { callSign.findAll(it).map { m -> m.groupValues[1] }.toList() }.orEmpty()

        private fun withoutCountry(id: String): String = id.replace(idCountry, "")

        private fun countryOfId(id: String): String? {
            val m = idCountry.find(id) ?: return null
            return m.groups[1]?.value ?: m.groups[2]?.value
        }

        /** From the guide id, the provider's name ("UK| …"), or the group ("UK · Sports"). */
        private fun countryOf(channel: Channel): String? {
            channel.tvgId?.let { countryOfId(it) }?.let { return it }
            TitleCleaner.clean(channel.originalName).country?.let { return it }
            val group = channel.group ?: return null
            return if (group.indexOf(" · ") == 2) group.substring(0, 2) else null
        }

        private fun firstWord(name: String): String? {
            val word = TitleCleaner.clean(name).title.split(' ').firstOrNull { it.isNotEmpty() } ?: return null
            return Duplicates.key(word).ifEmpty { null }
        }
    }
}
