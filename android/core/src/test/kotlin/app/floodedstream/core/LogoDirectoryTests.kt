package app.floodedstream.core

import kotlinx.coroutines.runBlocking
import java.io.File
import java.io.IOException
import java.io.StringReader
import java.io.StringWriter
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

/** Uses the small iptv-org lists in samples/iptv-org, which the Windows tests read too. */
class LogoDirectoryTests {
    private val folder = File("../../samples/iptv-org")
    private val directory = File(folder, "channels.json").inputStream().use { c ->
        File(folder, "logos.json").inputStream().use { l -> LogoDirectory.fromIptvOrg(c, l) }
    }

    private fun logo(name: String, group: String, tvgId: String? = null, from: LogoDirectory = directory) =
        from.logoFor(Channel(name, "http://h/$name/$group/$tvgId", group, tvgId = tvgId))

    @Test
    fun `finds logos`() {
        assertEquals("https://example.com/sky-atlantic.png", logo("Sky Atlantic HEVC HD", "UK · Entertainment")) // main logo, PNG, ~512 wide
        assertEquals("https://example.com/sky-atlantic-de.png", logo("Sky Atlantic", "DE · Entertainment"))
        assertEquals(null, logo("Sky Atlantic", "Entertainment")) // no country: no guess
        assertEquals("https://example.com/gsc.png", logo("Game Show Central", "US · Entertainment"))
        assertEquals(null, logo("Game Show Central", "UK · Entertainment")) // only a US one exists
        assertEquals("https://example.com/kcal.jpg", logo("CBS 9 Los Angeles CA (KCAL)", "US · CBS Network")) // in use beats unused
        assertEquals(null, logo("Eurosport 1 FHD", "UK · Sports", "uk.Eurosport 1")) // only a French one exists
        assertEquals("https://example.com/eurosport1.png", logo("Whatever", "Sports", "eurosport1.fr")) // exact id, any case
        assertEquals(null, logo("SVG Only", "US · Entertainment")) // no format every app shows
        assertEquals(null, logo("Adult One", "US · Entertainment")) // adult channels left out
        assertEquals(null, logo("No Logo", "US · Entertainment"))
    }

    @Test
    fun `cache file round trips`() {
        val writer = StringWriter()
        directory.write(writer)
        val copy = LogoDirectory.read(StringReader(writer.toString()))
        assertEquals(5, copy.count)
        assertEquals("https://example.com/kcal.jpg", logo("KCAL 9", "US · Local", from = copy))
    }

    @Test
    fun `uses a fresh cache without downloading`() = runBlocking<Unit> {
        val file = File.createTempFile("logos", ".tsv")
        try {
            file.writeText("GameShowCentral.us\thttps://example.com/gsc.png\tGame Show Central\n")
            val offline: suspend (String) -> java.io.InputStream = { throw IOException("offline") }
            assertEquals(1, LogoDirectory.load(file, download = offline).count)
            // Stale, and the download fails: still used.
            assertEquals(1, LogoDirectory.load(file, Instant.now().plusSeconds(8 * 86_400), offline).count)
            file.delete() // nothing to fall back on
            assertFailsWith<IOException> { LogoDirectory.load(file, download = offline) }

            // A download is saved for next time.
            val served = mapOf(LogoDirectory.LOGOS_URL to "logos.json", LogoDirectory.CHANNELS_URL to "channels.json")
            assertEquals(5, LogoDirectory.load(file) { File(folder, served.getValue(it)).inputStream() }.count)
            assertEquals(5, LogoDirectory.load(file, download = offline).count)
        } finally {
            file.delete()
        }
    }
}
