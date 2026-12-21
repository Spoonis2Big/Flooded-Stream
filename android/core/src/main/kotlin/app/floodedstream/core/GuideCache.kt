package app.floodedstream.core

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.io.File
import java.time.Duration
import java.time.Instant
import java.util.zip.GZIPInputStream
import java.util.zip.GZIPOutputStream

/**
 * The TV guide last loaded, kept between launches so the guide shows at once instead of waiting for the whole XMLTV
 * file again. A guide saved less than [FreshFor] ago is used as it is; an older one shows while the fresh one
 * downloads. Only the latest guide source's copy is kept, and only programmes that haven't ended yet.
 */
class GuideCache(private val directory: File) {
    /** A saved guide and when it was downloaded. */
    class Saved(val guide: EpgIndex, val savedAt: Instant) {
        fun isFresh(now: Instant = Instant.now()): Boolean = Duration.between(savedAt, now) in Duration.ZERO..FreshFor
    }

    @Serializable
    private class Stored(val source: String, val savedAt: Long, val channels: List<StoredChannel>, val programmes: List<StoredProgramme>)

    @Serializable
    private class StoredChannel(val id: String, val names: List<String>, val icon: String? = null)

    @Serializable
    private class StoredProgramme(
        val channel: String,
        val start: Long,
        val stop: Long,
        val title: String,
        val description: String? = null,
        val subTitle: String? = null,
        val category: String? = null,
        val episode: String? = null,
        val isNew: Boolean = false,
    )

    private val json = Json { ignoreUnknownKeys = true; explicitNulls = false }

    /** The guide saved for [source] (its URL or file), without programmes that ended before [keepFrom]; or null. */
    fun load(source: String, keepFrom: Instant = Instant.now().minus(KeepPast)): Saved? = try {
        val file = file(source)
        if (!file.exists()) null
        else {
            val stored = GZIPInputStream(file.inputStream()).bufferedReader().use { json.decodeFromString<Stored>(it.readText()) }
            if (stored.source != ChannelCache.digest(source)) null
            else {
                val programmes = stored.programmes.asSequence()
                    .filter { Instant.ofEpochSecond(it.stop) > keepFrom }
                    .map {
                        Programme(it.channel, Instant.ofEpochSecond(it.start), Instant.ofEpochSecond(it.stop), it.title,
                            it.description, it.subTitle, it.category, it.episode, it.isNew)
                    }
                    .toList()
                if (programmes.isEmpty()) null
                else Saved(EpgIndex(programmes, stored.channels.map { GuideChannel(it.id, it.names, it.icon) }),
                    Instant.ofEpochSecond(stored.savedAt))
            }
        }
    } catch (_: Exception) {
        null
    }

    /** Replaces what was saved, for any source. */
    fun save(guide: EpgIndex, source: String, savedAt: Instant = Instant.now()) {
        if (guide.channelCount == 0) return
        try {
            directory.mkdirs()
            directory.listFiles { f -> f.name.endsWith(".json.gz") }?.forEach { it.delete() }
            val stored = Stored(
                ChannelCache.digest(source),
                savedAt.epochSecond,
                guide.guideChannels.map { StoredChannel(it.id, it.names, it.iconUrl) },
                guide.allProgrammes.map {
                    StoredProgramme(it.channelId, it.start.epochSecond, it.stop.epochSecond, it.title, it.description,
                        it.subTitle, it.category, it.episode, it.isNew)
                },
            )
            val target = file(source)
            val temp = File(directory, target.name + ".tmp")
            GZIPOutputStream(temp.outputStream()).bufferedWriter().use { it.write(json.encodeToString(Stored.serializer(), stored)) }
            if (!temp.renameTo(target)) temp.delete()
        } catch (_: Exception) {
            // No cache this time: the next launch just downloads the guide as before.
        }
    }

    private fun file(source: String) = File(directory, "guide-${ChannelCache.digest(source)}.json.gz")

    companion object {
        /** A guide saved this recently isn't downloaded again at start-up. */
        val FreshFor: Duration = Duration.ofHours(4)
        /** Programmes that ended longer ago than this are dropped (the guide grid starts 2 hours back). */
        val KeepPast: Duration = Duration.ofHours(2)
    }
}
