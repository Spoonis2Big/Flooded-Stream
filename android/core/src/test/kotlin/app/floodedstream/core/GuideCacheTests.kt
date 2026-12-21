package app.floodedstream.core

import java.io.File
import java.nio.file.Files
import java.time.Duration
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class GuideCacheTests {
    private val dir: File = Files.createTempDirectory("guide").toFile()
    private val now: Instant = Instant.parse("2026-12-21T20:00:00Z")
    private val source = "http://example.com/xmltv.php?username=me&password=secret"

    private val guide = EpgIndex(
        listOf(
            Programme("bbc1.uk", now.minus(Duration.ofHours(5)), now.minus(Duration.ofHours(4)), "Long gone"),
            Programme("bbc1.uk", now.minusSeconds(1800), now.plusSeconds(1800), "News", "Headlines", "Late", "News", "S1 E2", isNew = true),
            Programme("bbc1.uk", now.plusSeconds(1800), now.plusSeconds(3600), "Weather"),
        ),
        listOf(GuideChannel("bbc1.uk", listOf("BBC One"), "http://logo/bbc1.png")),
    )
    private val channel = Channel("BBC One", "http://s/1", tvgId = "bbc1.uk")

    @Test
    fun `a saved guide comes back without programmes that have ended`() {
        GuideCache(dir).save(guide, source, savedAt = now)
        val saved = GuideCache(dir).load(source, keepFrom = now.minus(GuideCache.KeepPast))!!
        assertEquals(listOf("News", "Weather"), saved.guide.forChannel(channel).map { it.title })
        assertEquals(guide.forChannel(channel)[1], saved.guide.now(channel, now))
        assertEquals("http://logo/bbc1.png", saved.guide.logoFor(channel))
        assertEquals(now, saved.savedAt)
    }

    @Test
    fun `only a recent guide counts as fresh`() {
        GuideCache(dir).save(guide, source, savedAt = now)
        val saved = GuideCache(dir).load(source, keepFrom = now)!!
        assertTrue(saved.isFresh(now.plus(Duration.ofHours(3))))
        assertFalse(saved.isFresh(now.plus(Duration.ofHours(5))))
    }

    @Test
    fun `another source sees nothing, and the file name hides the password`() {
        GuideCache(dir).save(guide, source, savedAt = now)
        assertNull(GuideCache(dir).load("http://other/guide.xml", keepFrom = now))
        assertFalse(dir.listFiles()!!.any { "secret" in it.name })
        GuideCache(dir).save(guide, "http://other/guide.xml", savedAt = now)
        assertNull(GuideCache(dir).load(source, keepFrom = now)) // only the latest source is kept
    }

    @Test
    fun `nothing saved when every programme is over`() {
        GuideCache(dir).save(guide, source, savedAt = now)
        assertNull(GuideCache(dir).load(source, keepFrom = now.plus(Duration.ofDays(1))))
    }
}
