package app.floodedstream.data

import app.floodedstream.core.VodKind

/**
 * How far a movie or episode was watched, for Continue Watching and "Resume from 12:34".
 * Stored one record per line in the settings file, so it carries what the row needs to draw itself.
 */
data class WatchProgress(
    val streamUrl: String,
    val kind: VodKind,
    /** Movie id, or the series id for an episode. */
    val itemId: String,
    val title: String,
    val subtitle: String?,
    val posterUrl: String?,
    val positionMs: Long,
    val durationMs: Long,
    val updatedAt: Long,
    val episodeId: String? = null,
) {
    val fraction: Float get() = if (durationMs > 0) (positionMs.toFloat() / durationMs).coerceIn(0f, 1f) else 0f
    val finished: Boolean get() = durationMs > 0 && positionMs >= durationMs * 0.95
    /** Worth offering to resume: past the first minute and not finished. */
    val resumable: Boolean get() = positionMs > 60_000 && !finished

    fun encode(): String = listOf(
        streamUrl, kind.name, itemId, title, subtitle.orEmpty(), posterUrl.orEmpty(),
        positionMs.toString(), durationMs.toString(), updatedAt.toString(), episodeId.orEmpty(),
    ).joinToString("\t") { it.replace('\t', ' ').replace('\n', ' ') }

    companion object {
        fun decode(line: String): WatchProgress? {
            val f = line.split('\t')
            if (f.size < 10) return null
            return WatchProgress(
                streamUrl = f[0],
                kind = VodKind.entries.firstOrNull { it.name == f[1] } ?: return null,
                itemId = f[2],
                title = f[3],
                subtitle = f[4].ifEmpty { null },
                posterUrl = f[5].ifEmpty { null },
                positionMs = f[6].toLongOrNull() ?: return null,
                durationMs = f[7].toLongOrNull() ?: 0,
                updatedAt = f[8].toLongOrNull() ?: 0,
                episodeId = f[9].ifEmpty { null },
            )
        }
    }
}
