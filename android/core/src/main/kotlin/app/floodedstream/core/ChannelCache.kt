package app.floodedstream.core

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.io.File
import java.security.MessageDigest

/**
 * The live channels last loaded (already tidied and merged), kept between launches so the app can show them at once
 * while the fresh list downloads. Only the latest source's list is kept; another login or playlist never sees it.
 */
class ChannelCache(private val directory: File) {
    @Serializable
    private class Saved(val source: String, val channels: List<Channel>)

    private val json = Json { ignoreUnknownKeys = true }

    /** The channels saved for [source] (the playlist URL or the account's), or null. */
    fun load(source: String): List<Channel>? = try {
        val file = file(source)
        if (!file.exists()) null
        else json.decodeFromString<Saved>(file.readText()).takeIf { it.source == digest(source) }?.channels?.takeIf { it.isNotEmpty() }
    } catch (_: Exception) {
        null
    }

    /** Replaces what was saved, for any source. */
    fun save(channels: List<Channel>, source: String) {
        try {
            directory.mkdirs()
            directory.listFiles { f -> f.name.endsWith(".json") }?.forEach { it.delete() }
            val target = file(source)
            val temp = File(directory, target.name + ".tmp")
            temp.writeText(json.encodeToString(Saved.serializer(), Saved(digest(source), channels)))
            if (!temp.renameTo(target)) temp.delete()
        } catch (_: Exception) {
            // No cache this time: the next launch just loads as before.
        }
    }

    private fun file(source: String) = File(directory, "channels-${digest(source)}.json")

    companion object {
        /** A file name for the source that doesn't show its password (the URL usually holds it). */
        internal fun digest(s: String): String =
            MessageDigest.getInstance("SHA-256").digest(s.toByteArray()).take(12).joinToString("") { "%02x".format(it) }
    }
}
