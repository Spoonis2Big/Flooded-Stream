package app.floodedstream.core

import org.kxml2.io.KXmlParser
import java.io.File
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Uses samples/xmltv/matching.xml, which the Windows tests read too. */
class GuideMatchingTests {
    private val guide = File("../../samples/xmltv/matching.xml").inputStream().use {
        XmltvParser.parseGuide(it, parser = KXmlParser())
    }
    private val index = EpgIndex(guide)

    private fun match(name: String, group: String, tvgId: String? = null) =
        index.guideId(Channel(name, "http://h/$name/$group/$tvgId", group, tvgId = tvgId))

    @Test
    fun `matches channels to the guide`() {
        assertEquals("SkyAtlantic.uk", match("Sky Atlantic HD", "UK · Entertainment")) // by name
        assertEquals("ESPN.uk", match("ESPN", "UK · Sports")) // the group's country decides
        assertEquals("ESPN.us", match("ESPN", "US · Sports"))
        assertNull(match("ESPN", "Sports")) // two ESPNs, no country: no guess
        assertEquals("KCAL.us", match("CBS 9 Los Angeles CA (KCAL)", "CBS Network")) // call sign
        assertEquals("loc.FOX (WTWC-DT2) Tallahassee, FL", match("FOX 40 Tallahassee FL (WTWC)", "FOX Network"))
        assertEquals("uk.Eurosport 1", match("Eurosport 1", "Sports", "Eurosport1.uk")) // guide id written another way
        assertEquals("recipetv-hd", match("Recipe TV", "Entertainment", "RECIPETV-HD")) // any case, guide's spelling
        assertNull(match("Sports", "Entertainment")) // two "Sports": no guess
        assertNull(match("No Shows", "Entertainment")) // in the guide, but nothing on
        assertNull(match("Something Else", "Entertainment"))
    }

    @Test
    fun `reads episode details and channel logos`() {
        val show = guide.programmes.single { it.channelId == "SkyAtlantic.uk" }
        assertEquals("The Heirs of the Dragon", show.subTitle)
        assertEquals("Drama", show.category)
        assertEquals("S2 E5", show.episode)
        assertTrue(show.isNew)
        assertEquals("New · S2 E5 · The Heirs of the Dragon · Drama", show.extra)
        assertEquals("Ep. 12", guide.programmes.single { it.channelId == "recipetv-hd" }.episode)
        assertNull(guide.programmes.single { it.channelId == "ESPN.us" }.extra)

        assertEquals(11, guide.channels.size)
        assertEquals("https://example.com/recipe.png", index.logoFor(Channel("Recipe TV", "u", tvgId = "recipetv-hd")))
        assertEquals("https://example.com/espn.png", index.logoFor(Channel("ESPN", "u", "US · Sports")))
        assertEquals("Show KCAL.us", index.now(Channel("CBS 9 (KCAL)", "u2"), Instant.parse("2026-12-12T20:30:00Z"))?.title)
    }

    @Test
    fun `reads xmltv episode numbers`() {
        assertEquals("S2 E5", XmltvParser.episodeLabel("1.4.0/1"))
        assertEquals("S1 E1", XmltvParser.episodeLabel("0.0."))
        assertEquals("E10", XmltvParser.episodeLabel(".9."))
        assertEquals("S3", XmltvParser.episodeLabel("2.."))
        assertNull(XmltvParser.episodeLabel(""))
    }
}
