package app.floodedstream.core

import java.io.InputStream

/** Parses extended M3U / M3U8 IPTV playlists. Port of FadedStreamz.Core.M3uParser. */
object M3uParser {
    private val attributeRegex = Regex("""([\w-]+)\s*=\s*"([^"]*)"""")

    fun parse(text: String): List<Channel> = parse(text.lineSequence())

    /**
     * Parses a playlist as it streams in, a line at a time: provider playlists run to tens of megabytes, and holding
     * the whole file in memory (as bytes and again as text) is more than a phone or TV stick allows.
     * With [liveOnly], movie and episode entries are skipped as they are read (for an Xtream login, whose movies and
     * series come from its API instead).
     */
    fun parse(input: InputStream, liveOnly: Boolean = false): List<Channel> =
        input.bufferedReader(Charsets.UTF_8).useLines { parse(it, liveOnly) }

    private fun parse(lines: Sequence<String>, liveOnly: Boolean = false): List<Channel> {
        val channels = ArrayList<Channel>()
        // The same group name is on thousands of entries: keep one copy of each.
        val groupNames = HashMap<String, String>()
        var pendingInfo: String? = null
        var pendingGroup: String? = null
        var first = true

        for (raw in lines) {
            val line = (if (first) raw.removePrefix("\uFEFF") else raw).trim()
            first = false
            when {
                line.isEmpty() -> Unit
                line.startsWith("#EXTINF", ignoreCase = true) -> {
                    pendingInfo = line
                    pendingGroup = null
                }
                line.startsWith("#EXTGRP:", ignoreCase = true) -> pendingGroup = line.substring(8).trim()
                line.startsWith("#") -> Unit // #EXTM3U header, #EXTVLCOPT, etc.
                else -> {
                    if (!liveOnly || PlaylistLibrary.classify(line) == null) {
                        val c = buildChannel(pendingInfo, pendingGroup, line)
                        val group = c.group?.let { g -> groupNames.getOrPut(g) { g } }
                        channels += if (group === c.group) c else c.copy(group = group)
                    }
                    pendingInfo = null
                    pendingGroup = null
                }
            }
        }
        return tidy(channels)
    }

    /**
     * Clean channel and group names (see [TitleCleaner]); the original name is kept for guide matching.
     * Live TV, movies and series are tidied separately, so that "|EN|" movie groups lose their prefix even when
     * live TV mixes US and UK groups. Live channel names in capitals are tidied too ("FOX NEWS" → "FOX News").
     */
    fun tidy(channels: List<Channel>): List<Channel> {
        val groups = channels.groupBy { PlaylistLibrary.classify(it.streamUrl) }
            .mapValues { (_, list) -> TitleCleaner.cleanGroups(list.map { it.group }) }
        return channels.map { c ->
            val kind = PlaylistLibrary.classify(c.streamUrl)
            var name = TitleCleaner.clean(c.name).display
            if (kind == null) name = TitleCleaner.fixCaps(name)
            if (name.isEmpty()) name = c.name
            c.copy(name = name, rawName = if (name == c.name) null else c.name, group = c.group?.let { groups.getValue(kind)[it] })
        }
    }

    private fun buildChannel(info: String?, extGroup: String?, url: String): Channel {
        if (info == null) return Channel(url, url, extGroup)

        val comma = findTitleComma(info)
        val header = if (comma >= 0) info.substring(0, comma) else info
        var name = if (comma >= 0) info.substring(comma + 1) else ""

        val attributes = HashMap<String, String>()
        for (m in attributeRegex.findAll(header)) attributes[m.groupValues[1].lowercase()] = m.groupValues[2]

        val tvgName = attributes["tvg-name"]
        if (name.isBlank()) name = tvgName ?: url

        return Channel(
            name = name.trim(),
            streamUrl = url,
            group = attributes["group-title"].nullIfBlank() ?: extGroup.nullIfBlank(),
            logoUrl = attributes["tvg-logo"].nullIfBlank(),
            tvgId = attributes["tvg-id"].nullIfBlank(),
            tvgName = tvgName.nullIfBlank(),
        )
    }

    /** The display title is everything after the first comma that is not inside quotes. */
    private fun findTitleComma(info: String): Int {
        var inQuotes = false
        info.forEachIndexed { i, c ->
            if (c == '"') inQuotes = !inQuotes
            else if (c == ',' && !inQuotes) return i
        }
        return -1
    }
}

internal fun String?.nullIfBlank(): String? = if (this.isNullOrBlank()) null else this
