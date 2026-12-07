package app.floodedstream.core

import org.xmlpull.v1.XmlPullParser
import org.xmlpull.v1.XmlPullParserFactory
import java.io.InputStream
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter

/**
 * Streams programmes out of an XMLTV guide (these can be hundreds of MB).
 * Uses XmlPullParser, which Android has built in; tests pass kxml2's parser.
 */
object XmltvParser {
    private val timeFormat = DateTimeFormatter.ofPattern("uuuuMMddHHmmss")

    /**
     * Only programmes overlapping [from]..[until] are kept, when given: phones and TV sticks have far less memory
     * than a PC, and a full week of guide data for thousands of channels doesn't fit.
     */
    fun parse(
        input: InputStream,
        from: Instant? = null,
        until: Instant? = null,
        parser: XmlPullParser = XmlPullParserFactory.newInstance().newPullParser(),
    ): List<Programme> {
        parser.setInput(input, null)
        val programmes = ArrayList<Programme>()

        var event = parser.eventType
        while (event != XmlPullParser.END_DOCUMENT) {
            if (event == XmlPullParser.START_TAG && parser.name == "programme") {
                val channel = parser.getAttributeValue(null, "channel")
                val start = parseTime(parser.getAttributeValue(null, "start"))
                val stop = parseTime(parser.getAttributeValue(null, "stop"))
                var title: String? = null
                var desc: String? = null

                val depth = parser.depth
                while (true) {
                    event = parser.next()
                    if (event == XmlPullParser.END_DOCUMENT) break
                    if (event == XmlPullParser.END_TAG && parser.depth == depth) break
                    if (event == XmlPullParser.START_TAG && parser.depth == depth + 1) {
                        when (parser.name) {
                            "title" -> if (title == null) title = readText(parser)
                            "desc" -> if (desc == null) desc = readText(parser)
                        }
                    }
                }

                if (channel != null && start != null && stop != null &&
                    (from == null || stop > from) && (until == null || start < until)
                ) {
                    programmes += Programme(channel, start, stop, title?.takeIf { it.isNotBlank() } ?: "Untitled", desc)
                }
            }
            if (event == XmlPullParser.END_DOCUMENT) break
            event = parser.next()
        }
        return programmes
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
