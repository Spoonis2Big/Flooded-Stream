package app.floodedstream.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class DuplicatesTests {
    private fun ch(name: String, url: String, group: String? = "Sports", tvgId: String? = null) = Channel(name, url, group, tvgId = tvgId)

    @Test
    fun `qualities of one channel become one entry that prefers full hd`() {
        val merged = Duplicates.mergeChannels(
            listOf(ch("ESPN 4K", "u1"), ch("ESPN HD", "u2"), ch("Fox Sports", "u3"), ch("ESPN FHD", "u4", tvgId = "espn.us"), ch("ESPN", "u5")),
        )
        assertEquals(listOf("ESPN FHD", "Fox Sports"), merged.map { it.name })
        assertEquals(listOf("u4", "u2", "u5", "u1"), merged[0].streamUrls)
        assertEquals("espn.us", merged[0].tvgId)
    }

    @Test
    fun `hevc and sd versions are backups`() {
        val merged = Duplicates.mergeChannels(listOf(ch("Sky Atlantic SD", "sd"), ch("Sky Atlantic HEVC HD", "hevc"), ch("Sky Atlantic HD", "hd")))
        assertEquals(listOf("hd", "hevc", "sd"), merged.single().streamUrls)
    }

    @Test
    fun `different channels stay apart`() {
        val merged = Duplicates.mergeChannels(
            listOf(
                ch("Channel 4", "a"), ch("Channel 4 +1", "b"),
                ch("ESPN", "c", group = "US · Sports"), ch("ESPN", "d", group = "UK · Sports"),
                ch("FOX", "e", tvgId = "kdfw"), ch("FOX", "f", tvgId = "kttv"),
                ch("No Event Streaming", "g"), ch("No Event Streaming", "h"),
            ),
        )
        assertEquals(8, merged.size)
    }

    @Test
    fun `quality groups fold into the plain group`() {
        val merged = Duplicates.mergeChannels(
            listOf(
                ch("Sky Atlantic HD", "a", group = "UK · Entertainment"),
                ch("Sky Atlantic HEVC", "b", group = "UK · Entertainment HEVC"),
                ch("Gold HEVC", "c", group = "UK · Entertainment HEVC"),
                ch("Relax", "d", group = "4K Relax"),
            ),
        )
        assertEquals(listOf("UK · Entertainment", "UK · Entertainment", "4K Relax"), merged.map { it.group })
        assertEquals(listOf("a", "b"), merged[0].streamUrls)
    }

    @Test
    fun `movies merge across categories and years must agree`() {
        val merged = Duplicates.mergeVod(
            listOf(
                VodItem(VodKind.Movie, "1", "Glory 4K", categoryId = "uhd", year = 1989, streamUrl = "g4k"),
                VodItem(VodKind.Movie, "2", "Glory", posterUrl = "p", categoryId = "war", year = 1989, streamUrl = "g"),
                VodItem(VodKind.Movie, "3", "Glory", categoryId = "drama", streamUrl = "g2"),
                VodItem(VodKind.Movie, "4", "Dune", year = 1984, streamUrl = "d84"),
                VodItem(VodKind.Movie, "5", "Dune", year = 2021, streamUrl = "d21"),
                VodItem(VodKind.Movie, "6", "Dune", streamUrl = "d"),
            ),
        )
        assertEquals(4, merged.size)
        val glory = merged[0]
        assertEquals(Triple("Glory", "p", "war"), Triple(glory.name, glory.posterUrl, glory.categoryId))
        assertEquals(listOf("g", "g2", "g4k"), glory.streamUrls)
        assertTrue(glory.inCategory("uhd") && glory.inCategory("drama"))
    }

    @Test
    fun `series keep other ids to try`() {
        val merged = Duplicates.mergeVod(
            listOf(VodItem(VodKind.Series, "10", "The Office", year = 2005), VodItem(VodKind.Series, "11", "The Office HD", year = 2005)),
        ).single()
        assertEquals("11" to listOf("10"), merged.id to merged.alternates)
    }

    @Test
    fun `playlists merge channels movies and episodes`() = kotlinx.coroutines.runBlocking {
        val (live, library) = PlaylistLibrary.split(
            M3uParser.parse(
                """
                #EXTM3U
                #EXTINF:-1 group-title="UK| SPORTS",UK| SKY SPORTS F1 FHD
                http://h/u/p/1
                #EXTINF:-1 group-title="UK| SPORTS",UK| SKY SPORTS F1 HD
                http://h/u/p/2
                #EXTINF:-1 group-title="|EN| WAR",EN - Glory (1989)
                http://h/movie/u/p/3.mkv
                #EXTINF:-1 group-title="|EN| 4K MOVIES",EN - Glory (1989) 4K
                http://h/movie/u/p/4.mkv
                #EXTINF:-1 group-title="|EN| COMEDY",EN - The Office S01 E01
                http://h/series/u/p/5.mkv
                #EXTINF:-1 group-title="|EN| COMEDY",EN - The Office S01 E01 4K
                http://h/series/u/p/6.mkv
                """.trimIndent(),
            ),
        )
        assertEquals(listOf("http://h/u/p/1", "http://h/u/p/2"), live.single().streamUrls)
        assertEquals(listOf("http://h/movie/u/p/3.mkv", "http://h/movie/u/p/4.mkv"), library.load(VodKind.Movie).items.single().streamUrls)
        val show = library.load(VodKind.Series).items.single()
        val episode = library.details(show).seasons.single().episodes.single()
        assertEquals(listOf("http://h/series/u/p/5.mkv", "http://h/series/u/p/6.mkv"), episode.streamUrls)
    }
}
