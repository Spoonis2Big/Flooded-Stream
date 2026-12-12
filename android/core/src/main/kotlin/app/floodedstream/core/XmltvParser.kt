package app.floodedstream.core

import org.xmlpull.v1.XmlPullParser
import org.xmlpull.v1.XmlPullParserFactory
import java.io.InputStream
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter

/** Everything read from an XMLTV guide. */
data class XmltvGuide(val channels: List<GuideChannel>, val programmes: List<Programme>)

/**
 * Streams channels and programmes out of an XMLTV guide (these can be hundreds of MB).
 * Uses XmlPullParser, which Android has built in; tests pass kxml2's parser.
 */
object XmltvParser {
    private val timeFormat = DateTimeFormatter.ofPattern("uuuuMMddHHmmss")

    fun parse(
        input: InputStream,
        from: Instant? = null,
        until: Instant? = null,
        parser: XmlPullParser = XmlPullParserFactory.newInstance().newPullParser(),
    ): List<Programme> = parseGuide(input, from, until, parser).programmes

    /**
     * Only programmes overlapping [from]..[until] are kept, when given: phones and TV sticks have far less memory
     * than a PC, and a full week of guide data for thousands of channels doesn't fit.
     */
    fun parseGuide(
        input: InputStream,
        from: Instant? = null,
        until: Instant? = null,
        parser: XmlPullParser = XmlPullParserFactory.newInstance().newPullParser(),
    ): XmltvGuide {
        parser.setInput(input, null)
        val channels = ArrayList<GuideChannel>()
        val programmes = ArrayList<Programme>()

        var event = parser.eventType
        while (event != XmlPullParser.END_DOCUMENT) {
            if (event == XmlPullParser.START_TAG && parser.name == "channel") {
                channels += readChannel(parser)
            } else if (event == XmlPullParser.START_TAG && parser.name == "programme") {
                readProgramme(parser)?.let {
                    if ((from == null || it.stop > from) && (until == null || it.start < until)) programmes += it
                }
            }
            event = if (parser.eventType == XmlPullParser.END_DOCUMENT) XmlPullParser.END_DOCUMENT else parser.next()
        }
        return XmltvGuide(channels, programmes)
    }

    /** Calls [onChild] for each direct child element; leaves the parser on the element's end tag. */
    private inline fun children(parser: XmlPullParser, onChild: (String) -> Unit) {
        val depth = parser.depth
        while (true) {
            val event = parser.next()
            if (event == XmlPullParser.END_DOCUMENT) return
            if (event == XmlPullParser.END_TAG && parser.depth == depth) return
            if (event == XmlPullParser.START_TAG && parser.depth == depth + 1) onChild(parser.name)
        }
    }

    private fun readChannel(parser: XmlPullParser): GuideChannel {
        val id = parser.getAttributeValue(null, "id").orEmpty()
        val names = ArrayList<String>()
        var icon: String? = null
        children(parser) { name ->
            when (name) {
                "display-name" -> readText(parser).takeIf { it.isNotEmpty() }?.let { names += it }
                "icon" -> if (icon == null) icon = url(parser.getAttributeValue(null, "src"))
            }
        }
        return GuideChannel(id, names, icon)
    }

    private fun readProgramme(parser: XmlPullParser): Programme? {
        val channel = parser.getAttributeValue(null, "channel")
        val start = parseTime(parser.getAttributeValue(null, "start"))
        val stop = parseTime(parser.getAttributeValue(null, "stop"))
        var title: String? = null
        var desc: String? = null
        var subTitle: String? = null
        var category: String? = null
        var xmltvNs: String? = null
        var onscreen: String? = null
        var isNew = false

        children(parser) { name ->
            when (name) {
                "title" -> if (title == null) title = readText(parser)
                "desc" -> if (desc == null) desc = readText(parser)
                "sub-title" -> if (subTitle == null) subTitle = readText(parser)
                "category" -> if (category == null) category = readText(parser)
                "episode-num" -> {
                    val system = parser.getAttributeValue(null, "system")
                    val value = readText(parser)
                    if (system == "xmltv_ns" && xmltvNs == null) xmltvNs = value
                    else if (system == "onscreen" && onscreen == null) onscreen = value
                }
                "new", "premiere" -> isNew = true
            }
        }

        if (channel == null || start == null || stop == null) return null
        return Programme(
            channel, start, stop, title?.takeIf { it.isNotBlank() } ?: "Untitled", desc?.ifBlank { null },
            subTitle?.ifBlank { null }, category?.ifBlank { null }, episodeLabel(xmltvNs) ?: onscreen?.ifBlank { null }, isNew,
        )
    }

    private fun url(s: String?): String? = s?.takeIf { it.startsWith("http://") || it.startsWith("https://") }

    /**
     * xmltv_ns numbers count from zero, as "season.episode.part", each optionally "n/total":
     * "1.4.0/1" is "S2 E5". Either half may be missing.
     */
    fun episodeLabel(xmltvNs: String?): String? {
        if (xmltvNs.isNullOrBlank()) return null
        val parts = xmltvNs.split('.')
        fun number(i: Int): Int? = parts.getOrNull(i)?.substringBefore('/')?.trim()
            ?.takeIf { it.isNotEmpty() && it.all(Char::isDigit) }?.toIntOrNull()?.plus(1)
        val season = number(0)
        val episode = number(1)
        return when {
            season != null && episode != null -> "S$season E$episode"
            episode != null -> "E$episode"
            season != null -> "S$season"
            else -> null
        }
    }

    /** Text of the current element; tolerates (and skips) nested markup. Leaves the parser on its end tag. */
    private fun readText(parser: XmlPullParser): String {
        val depth = parser.depth
        val sb = StringBuilder()
        while (true) {
            val e = parser.next()
            if (e == XmlPullParser.END_DOCUMENT) break
            if (e == XmlPullParser.END_TAG && parser.depth == depth) break
            if (e == XmlPullParser.TEXT) sb.append(parser.text)
        }
        return sb.toString().trim()
    }

    /** XMLTV times look like "20261128203000 +0100" (offset optional, UTC if missing). */
    fun parseTime(value: String?): Instant? {
        if (value == null || value.length < 14) return null
        val local = try {
            LocalDateTime.parse(value.substring(0, 14), timeFormat)
        } catch (_: Exception) {
            return null
        }

        var offset = ZoneOffset.UTC
        val rest = value.substring(14).trim()
        if (rest.length == 5 && (rest[0] == '+' || rest[0] == '-')) {
            val h = rest.substring(1, 3).toIntOrNull()
            val m = rest.substring(3, 5).toIntOrNull()
            if (h != null && m != null) {
                val seconds = (h * 3600 + m * 60) * if (rest[0] == '-') -1 else 1
                offset = ZoneOffset.ofTotalSeconds(seconds)
            }
        }
        return local.toInstant(offset)
    }
}
