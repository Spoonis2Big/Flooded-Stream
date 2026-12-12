package app.floodedstream.core

/** Parses extended M3U / M3U8 IPTV playlists. Port of FadedStreamz.Core.M3uParser. */
object M3uParser {
    private val attributeRegex = Regex("""([\w-]+)\s*=\s*"([^"]*)"""")

    fun parse(text: String): List<Channel> {
        val channels = ArrayList<Channel>()
        var pendingInfo: String? = null
        var pendingGroup: String? = null

        for (raw in text.removePrefix("﻿").lineSequence()) {
            val line = raw.trim()
            when {
                line.isEmpty() -> Unit
                line.startsWith("#EXTINF", ignoreCase = true) -> {
                    pendingInfo = line
                    pendingGroup = null
                }
                line.startsWith("#EXTGRP:", ignoreCase = true) -> pendingGroup = line.substring(8).trim()
                line.startsWith("#") -> Unit // #EXTM3U header, #EXTVLCOPT, etc.
                else -> {
                    channels += buildChannel(pendingInfo, pendingGroup, line)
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
