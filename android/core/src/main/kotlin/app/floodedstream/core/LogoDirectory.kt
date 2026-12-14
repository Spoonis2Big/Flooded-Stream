package app.floodedstream.core

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.decodeToSequence
import java.io.File
import java.io.InputStream
import java.io.Reader
import java.io.Writer
import java.time.Duration
import java.time.Instant
import java.util.concurrent.ConcurrentHashMap
import kotlin.coroutines.cancellation.CancellationException

/**
 * Channel logos from the iptv-org database (https://github.com/iptv-org/database), for channels that neither the
 * playlist nor the TV guide gives one. The two lists are about 14 MB, so they are downloaded at most once a week
 * and kept as a much smaller file: one line per channel with a usable logo.
 */
class LogoDirectory(channels: Iterable<GuideChannel>) {
    private val channels: Map<String, GuideChannel> = LinkedHashMap<String, GuideChannel>().apply {
        for (c in channels) if (c.iconUrl != null) putIfAbsent(c.id.lowercase(), c)
    }
    private val matches = ConcurrentHashMap<String, Match>()
    private val matcher by lazy { ChannelMatcher(this.channels.values, strict = true) }

    val count: Int get() = channels.size

    /** The logo for a channel: by its guide id, else by call sign or name in the channel's own country. */
    fun logoFor(channel: Channel): String? {
        if (channels.isEmpty()) return null
        channel.tvgId?.let { id -> channels[id.lowercase()]?.let { return it.iconUrl } }
        val match = matches.getOrPut(channel.streamUrl + "\n" + channel.epgKey) { Match(matcher.find(channel)) }.id
        return match?.let { channels[it.lowercase()]?.iconUrl }
    }

    /** The cache file: id, logo, names, tab-separated. */
    fun write(writer: Writer) {
        for (c in channels.values) {
            writer.write((listOf(c.id, c.iconUrl!!) + c.names).joinToString("\t") { it.replace('\t', ' ') })
            writer.write("\n")
        }
    }

    @Serializable
    private class IptvChannel(
        val id: String? = null,
        val name: String? = null,
        @SerialName("alt_names") val altNames: List<String>? = null,
        @SerialName("is_nsfw") val isNsfw: Boolean = false,
    )

    @Serializable
    private class IptvLogo(
        val channel: String? = null,
        val feed: String? = null,
        @SerialName("in_use") val inUse: Boolean? = null,
        val width: Double? = null,
        val format: String? = null,
        val url: String? = null,
    )

    companion object {
        const val CHANNELS_URL = "https://iptv-org.github.io/api/channels.json"
        const val LOGOS_URL = "https://iptv-org.github.io/api/logos.json"
        val MAX_AGE: Duration = Duration.ofDays(7)

        val Empty = LogoDirectory(emptyList())

        private val json = Json { ignoreUnknownKeys = true; isLenient = true }

        /** Reads iptv-org's channels.json and logos.json, a item at a time (phones have little memory). Adult channels are left out. */
        @OptIn(ExperimentalSerializationApi::class)
        fun fromIptvOrg(channelsJson: InputStream, logosJson: InputStream): LogoDirectory {
            val logos = json.decodeToSequence<IptvLogo>(logosJson)
                .filter { it.channel != null && isImage(it) }
                .groupBy { it.channel!!.lowercase() }
                .mapValues { (_, list) -> bestLogo(list).url!! }
            val channels = json.decodeToSequence<IptvChannel>(channelsJson)
                .filter { it.id != null && !it.isNsfw && it.id.lowercase() in logos }
                .map { c -> GuideChannel(c.id!!, (listOf(c.name) + c.altNames.orEmpty()).filterNotNull().filter { it.isNotEmpty() }, logos[c.id.lowercase()]) }
                .toList()
            return LogoDirectory(channels)
        }

        /** Formats every app can show (not SVG); only web addresses. */
        private fun isImage(l: IptvLogo): Boolean =
            l.format?.uppercase() in setOf("PNG", "JPEG", "JPG") &&
                (l.url?.startsWith("https://", true) == true || l.url?.startsWith("http://", true) == true)

        /** The channel's main logo (not one feed's), one still in use, PNG, about 512 px wide. */
        private fun bestLogo(logos: List<IptvLogo>): IptvLogo = logos.minWith(
            compareBy<IptvLogo> { if (it.feed == null) 0 else 1 }
                .thenBy { if (it.inUse == false) 1 else 0 }
                .thenBy { if (it.format.equals("PNG", true)) 0 else 1 }
                .thenBy { kotlin.math.abs((it.width ?: 0.0) - 512) },
        )

        fun read(reader: Reader): LogoDirectory = LogoDirectory(
            reader.buffered().lineSequence().mapNotNull { line ->
                val parts = line.split('\t')
                if (parts.size >= 2) GuideChannel(parts[0], parts.drop(2), parts[1]) else null
            }.toList(),
        )

        /**
         * The cached directory when it is under a week old; otherwise a fresh download, saved to [cacheFile]. When
         * the download fails, an old cache is better than none; with no cache at all the error is thrown.
         * [download] opens a URL (tests pass their own).
         */
        suspend fun load(cacheFile: File, now: Instant = Instant.now(), download: suspend (String) -> InputStream): LogoDirectory =
            withContext(Dispatchers.IO) {
                val age = Duration.between(Instant.ofEpochMilli(cacheFile.lastModified()), now)
                if (cacheFile.exists() && age < MAX_AGE) return@withContext readFile(cacheFile)
                try {
                    // Logos first: the channel list is then read keeping only channels that have one.
                    val directory = download(LOGOS_URL).use { logos ->
                        val logoBytes = logos.readBytes() // ~6 MB; the channel list then streams
                        download(CHANNELS_URL).use { channels -> fromIptvOrg(channels, logoBytes.inputStream()) }
                    }
                    cacheFile.parentFile?.mkdirs()
                    val temp = File(cacheFile.path + ".tmp")
                    temp.bufferedWriter(Charsets.UTF_8).use { directory.write(it) }
                    if (!temp.renameTo(cacheFile)) {
                        cacheFile.delete()
                        temp.renameTo(cacheFile)
                    }
                    directory
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    if (cacheFile.exists()) readFile(cacheFile) else throw e
                }
            }

        private fun readFile(file: File): LogoDirectory = file.bufferedReader(Charsets.UTF_8).use { read(it) }
    }
}
