package app.floodedstream.core

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.BufferedInputStream
import java.io.File
import java.io.InputStream
import java.time.Instant
import java.util.zip.GZIPInputStream

/**
 * Loads playlists and guides from a URL or a local source. Handles gzipped guides.
 * [openLocal] opens anything that isn't http(s): on Android, a content:// URI from the file picker.
 */
class SourceLoader(
    private val http: Http,
    private val openLocal: (String) -> InputStream = { File(it).inputStream() },
) {
    /** With [liveOnly], movies and episodes in the playlist are skipped (see [M3uParser.parse]). */
    suspend fun loadPlaylist(source: String, liveOnly: Boolean = false): List<Channel> = withContext(Dispatchers.IO) {
        open(source).use { M3uParser.parse(it, liveOnly) }
    }

    suspend fun loadGuide(source: String, from: Instant? = null, until: Instant? = null): EpgIndex = withContext(Dispatchers.IO) {
        open(source).use { EpgIndex(XmltvParser.parseGuide(it, from, until)) }
    }

    private suspend fun open(source: String): InputStream {
        val s = source.trim()
        val raw = if (s.startsWith("http://", true) || s.startsWith("https://", true)) http.open(s) else openLocal(s)
        return maybeDecompress(BufferedInputStream(raw))
    }

    companion object {
        /** Sniffs the gzip magic number, so .gz guides work whatever their URL looks like. */
        fun maybeDecompress(input: BufferedInputStream): InputStream {
            input.mark(2)
            val b1 = input.read()
            val b2 = input.read()
            input.reset()
            return if (b1 == 0x1F && b2 == 0x8B) GZIPInputStream(input, 64 * 1024) else input
        }
    }
}
