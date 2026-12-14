package app.floodedstream.core

import kotlinx.coroutines.runBlocking
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class TitleCleanerTests {
    /** samples/title-cleaner-cases.tsv, which the Windows and Roku tests check too. Tests run in android/core. */
    private val cases = File("../../samples/title-cleaner-cases.tsv").readLines(Charsets.UTF_8)
        .filter { it.isNotEmpty() && !it.startsWith("#") }
        .map { it.split('\t') }

    @Test
    fun `cleans provider names`() {
        assertTrue(cases.size > 30)
        val failures = cases.mapNotNull { f ->
            val c = TitleCleaner.clean(f[0])
            val expected = listOf(f[1], f[2], f[3], f[4])
            val actual = listOf(c.title, c.quality.orEmpty(), c.year?.toString().orEmpty(), c.country.orEmpty())
            if (expected == actual) null else "${f[0]}: expected $expected, got $actual"
        }
        assertEquals(emptyList(), failures)
    }

    @Test
    fun `display keeps the quality`() {
        assertEquals("ESPN HD", TitleCleaner.clean("|US| ESPN ᴴᴰ").display)
        assertEquals("ESPN", TitleCleaner.clean("US: ESPN").display)
        assertEquals("Sky Cinema 4K", TitleCleaner.clean("Sky Cinema [HD] 4K").display)
    }

    @Test
    fun `groups from one country lose the prefix`() {
        val groups = TitleCleaner.cleanGroups(listOf("|US| SPORTS ᴴᴰ", "US: NEWS", "US| NFL GAME PASS", "Kids & Family", null))
        assertEquals("Sports HD", groups["|US| SPORTS ᴴᴰ"])
        assertEquals("News", groups["US: NEWS"])
        assertEquals("NFL Game Pass", groups["US| NFL GAME PASS"])
        assertEquals("Kids & Family", groups["Kids & Family"])
    }

    @Test
    fun `groups from several countries keep it`() {
        val groups = TitleCleaner.cleanGroups(listOf("|US| SPORTS", "|UK| SPORTS", "ESPN+ EVENTS", "|AR|"))
        assertEquals("US · Sports", groups["|US| SPORTS"])
        assertEquals("UK · Sports", groups["|UK| SPORTS"])
        assertEquals("ESPN+ Events", groups["ESPN+ EVENTS"])
        assertEquals("AR", groups["|AR|"])
    }

    @Test
    fun `fixes shouting`() {
        val cases = mapOf(
            "CBS 9 LOS ANGELES CA (KCAL)" to "CBS 9 Los Angeles CA (KCAL)",
            "LIVE EVENT 20 - NO EVENT" to "Live Event 20 - No Event",
            "KF SOPOTI VS. KS BURRELI" to "KF Sopoti vs. KS Burreli",
            "BEIN SPORT 8 4K" to "beIN Sport 8 4K",
            "NETFLIX SCI-FI" to "Netflix Sci-Fi",
            "DON'T STOP" to "Don't Stop",
            "ABC30 FRESNO" to "ABC30 Fresno",
            "HBO Max" to "HBO Max",
            "القناة" to "القناة",
        )
        for ((name, expected) in cases) assertEquals(expected, TitleCleaner.fixCaps(name), name)
    }

    @Test
    fun `live tv movies and series groups are tidied separately`() {
        val channels = M3uParser.parse(
            """
            #EXTM3U
            #EXTINF:-1 group-title="US| SPORTS",US| NBC SPORTS CHICAGO
            http://h/u/p/1
            #EXTINF:-1 group-title="UK| SPORTS",UK| SKY SPORTS F1 FHD
            http://h/u/p/2
            #EXTINF:-1 group-title="|EN| ACTION/THRILLER",EN - The November Man (2014)
            http://h/movie/u/p/3.mkv
            """.trimIndent(),
        )
        assertEquals("NBC Sports Chicago" to "US · Sports", channels[0].name to channels[0].group)
        assertEquals("Sky Sports F1 FHD" to "UK · Sports", channels[1].name to channels[1].group)
        assertEquals("The November Man" to "Action/Thriller", channels[2].name to channels[2].group)
    }

    @Test
    fun `episode titles lose the show name`() {
        assertEquals("Pilot", TitleCleaner.episodeTitle("Great Show - S01E02 - Pilot", 2))
        assertEquals("Episode 3", TitleCleaner.episodeTitle("EN - Great Show S01E03", 3))
        assertEquals("The One Where It Ends", TitleCleaner.episodeTitle("The One Where It Ends", 4))
        assertEquals("Episode 5", TitleCleaner.episodeTitle(null, 5))
    }

    @Test
    fun `playlist names are cleaned and the original kept for the guide`() {
        val channels = M3uParser.parse(
            """
            #EXTM3U
            #EXTINF:-1 group-title="|US| NEWS ★",|US| CNN ᴴᴰ
            http://h/live/u/p/1.ts
            #EXTINF:-1 tvg-id="bbc1.uk" group-title="|US| NEWS ★",BBC One
            http://h/live/u/p/2.ts
            """.trimIndent(),
        )
        assertEquals("CNN HD" to "News", channels[0].name to channels[0].group)
        assertEquals("|US| CNN ᴴᴰ", channels[0].epgKey)
        assertEquals(listOf("BBC One", null, "bbc1.uk"), listOf(channels[1].name, channels[1].rawName, channels[1].epgKey))
    }

    @Test
    fun `playlist episodes group into one show whatever the tags`() = runBlocking {
        val (_, library) = PlaylistLibrary.split(
            M3uParser.parse(
                """
                #EXTM3U
                #EXTINF:-1 group-title="Series",EN - Great Show (2019) S01E01 Pilot
                http://h/series/u/p/1.mkv
                #EXTINF:-1 group-title="Series",|EN| Great Show S01E02 [HD]
                http://h/series/u/p/2.mkv
                #EXTINF:-1 group-title="Movies",EN - Some Film (2021) [4K]
                http://h/movie/u/p/3.mkv
                """.trimIndent(),
            ),
        )
        val show = library.load(VodKind.Series).items.single()
        assertEquals("Great Show" to 2019, show.name to show.year)
        val episodes = library.details(show).seasons!![0].episodes
        assertEquals(listOf("Pilot", "Episode 2"), episodes.map { it.title })

        val film = library.load(VodKind.Movie).items.single()
        assertEquals("Some Film 4K" to 2021, film.name to film.year)
    }
}
