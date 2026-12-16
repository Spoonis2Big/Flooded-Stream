package app.floodedstream.core

import kotlinx.coroutines.runBlocking
import org.kxml2.io.KXmlParser
import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.time.Instant
import java.util.zip.GZIPOutputStream
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class M3uParserTests {
    @Test
    fun `parses attributes title and url`() {
        val text = """
            #EXTM3U x-tvg-url="http://example.com/epg.xml"
            #EXTINF:-1 tvg-id="news.us" tvg-name="News HD" tvg-logo="http://img/news.png" group-title="News, Weather",News HD
            http://example.com/live/1.ts
            #EXTINF:-1,Plain Channel
            #EXTGRP:Misc
            http://example.com/live/2.m3u8
        """.trimIndent()

        val channels = M3uParser.parse(text)

        assertEquals(2, channels.size)
        val first = channels[0]
        assertEquals("News HD", first.name)
        assertEquals("http://example.com/live/1.ts", first.streamUrl)
        assertEquals("News, Weather", first.group)
        assertEquals("http://img/news.png", first.logoUrl)
        assertEquals("news.us", first.epgKey)
        assertEquals("Plain Channel", channels[1].name)
        assertEquals("Misc", channels[1].group)
        assertEquals("Plain Channel", channels[1].epgKey)
    }

    @Test
    fun `handles bom crlf and bare urls`() {
        val channels = M3uParser.parse("\uFEFF#EXTM3U\r\nhttp://a/1\r\n\r\n")
        assertEquals(listOf("http://a/1"), channels.map { it.name })
    }

    @Test
    fun `parses a stream and can skip movies and episodes`() {
        val text = "\uFEFF#EXTM3U\r\n" +
            "#EXTINF:-1 group-title=\"News\",News One\r\nhttp://p/live/u/p/1.ts\r\n" +
            "#EXTINF:-1 group-title=\"Movies\",A Movie\r\nhttp://p/movie/u/p/2.mkv\r\n" +
            "#EXTINF:-1 group-title=\"Shows\",A Show S01E01\r\nhttp://p/series/u/p/3.mkv\r\n" +
            "#EXTINF:-1 group-title=\"News\",News Two\r\nhttp://p/live/u/p/4.ts\r\n"
        val all = M3uParser.parse(text.byteInputStream())
        assertEquals(M3uParser.parse(text), all)
        assertEquals(4, all.size)
        val live = M3uParser.parse(text.byteInputStream(), liveOnly = true)
        assertEquals(listOf("News One", "News Two"), live.map { it.name })
        assertEquals(listOf("News", "News"), live.map { it.group })
    }
}

class XmltvParserTests {
    private val xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE tv SYSTEM "xmltv.dtd">
        <tv>
          <channel id="news.us"><display-name>News</display-name></channel>
          <programme start="20261128200000 +0100" stop="20261128210000 +0100" channel="news.us">
            <title lang="en">Evening News</title>
            <desc lang="en">Headlines.</desc>
          </programme>
          <programme start="20261128210000 +0100" stop="20261128220000 +0100" channel="news.us">
            <title>Late Show</title>
          </programme>
          <programme start="20261129210000 +0100" stop="20261129220000 +0100" channel="news.us" />
        </tv>
    """.trimIndent()

    private fun parse(bytes: ByteArray, from: Instant? = null, until: Instant? = null) =
        XmltvParser.parse(bytes.inputStream(), from, until, KXmlParser())

    @Test
    fun `parses programmes with offsets`() {
        val programmes = parse(xml.toByteArray())

        assertEquals(listOf("Evening News", "Late Show", "Untitled"), programmes.map { it.title })
        assertEquals("Headlines.", programmes[0].description)
        assertEquals(Instant.parse("2026-11-28T19:00:00Z"), programmes[0].start)

        val index = EpgIndex(programmes)
        val channel = Channel("News", "http://x", tvgId = "NEWS.US")
        val at = Instant.parse("2026-11-28T19:30:00Z")
        assertEquals("Evening News", index.now(channel, at)?.title)
        assertEquals("Late Show", index.next(channel, at)?.title)
        assertEquals(0.5f, index.now(channel, at)!!.progressAt(at))
    }

    @Test
    fun `keeps only the requested window`() {
        val programmes = parse(xml.toByteArray(), Instant.parse("2026-11-28T19:30:00Z"), Instant.parse("2026-11-28T20:30:00Z"))
        assertEquals(listOf("Evening News", "Late Show"), programmes.map { it.title })
    }

    @Test
    fun `reads gzipped guides`() {
        val gz = ByteArrayOutputStream().also { out -> GZIPOutputStream(out).use { it.write(xml.toByteArray()) } }.toByteArray()
        val stream = SourceLoader.maybeDecompress(BufferedInputStream(gz.inputStream()))
        assertEquals(3, XmltvParser.parse(stream, parser = KXmlParser()).size)
    }

    @Test
    fun `parseTime reads offset`() {
        assertEquals(Instant.parse("2026-11-28T20:30:00Z"), XmltvParser.parseTime("20261128203000"))
        assertEquals(Instant.parse("2026-11-29T01:30:00Z"), XmltvParser.parseTime("20261128203000 -0500"))
        assertNull(XmltvParser.parseTime("2026"))
    }
}

class XtreamAccountTests {
    @Test
    fun `builds urls with escaped credentials`() {
        val acct = XtreamAccount("http://host:8080/", "me", "p&ss")
        assertEquals("http://host:8080/get.php?username=me&password=p%26ss&type=m3u_plus&output=ts", acct.playlistUrl)
        assertEquals("http://host:8080/xmltv.php?username=me&password=p%26ss", acct.guideUrl)
    }

    @Test
    fun `recognises playlist urls and round trips`() {
        val a = XtreamAccount.tryParse("http://host.tv:8080/get.php?username=me&password=p%26ss&type=m3u_plus&output=ts")
        assertEquals(XtreamAccount("http://host.tv:8080", "me", "p&ss"), a)
        assertEquals("http://host.tv:8080/movie/me/p%26ss/42.mkv", a!!.movieUrl("42", "mkv"))
        assertEquals("http://host.tv:8080/player_api.php?username=me&password=p%26ss&action=get_series", a.apiUrl("get_series"))
    }

    @Test
    fun `rejects other sources`() {
        for (url in listOf("http://host/playlist.m3u", "http://host/get.php?username=me", """C:\lists\get.php""", "")) {
            assertNull(XtreamAccount.tryParse(url), url)
        }
    }

    @Test
    fun `redacts passwords from urls`() {
        assertEquals("http://h/get.php?username=me&password=***&type=m3u", Http.redact("http://h/get.php?username=me&password=secret&type=m3u"))
        assertEquals("http://h/live/me/***/1.ts", Http.redact("http://h/live/me/secret/1.ts"))
    }
}

class XtreamParserTests {
    private val account = XtreamAccount("http://h", "u", "p")
    private fun json(s: String) = XtreamParser.parse(s)

    @Test
    fun `parses live channels in category order`() {
        val channels = XtreamParser.liveChannels(
            json("""[{"name":"|US| ESPN HD","stream_id":7,"stream_icon":"http://img/espn.png","epg_channel_id":"espn.us","category_id":"2"},
                {"name":"No id"},
                {"name":"Loose","stream_id":"9","stream_icon":"","category_id":"99"},
                {"name":"BBC One","stream_id":"8","category_id":"1"}]"""),
            json("""[{"category_id":"1","category_name":"UK"},{"category_id":"2","category_name":"US Sports"}]"""),
            account,
        )
        assertEquals(listOf("BBC One", "ESPN HD", "Loose"), channels.map { it.name })
        assertEquals(listOf("UK", "US Sports", null), channels.map { it.group })
        val espn = channels[1]
        assertEquals("http://h/live/u/p/7.ts", espn.streamUrl)
        assertEquals("|US| ESPN HD", espn.rawName)
        assertEquals("espn.us", espn.tvgId)
        assertEquals("http://img/espn.png", espn.logoUrl)
        assertNull(channels[0].rawName)
        assertNull(channels[2].logoUrl)
    }

    @Test
    fun `parses categories and movies with mixed types`() {
        val cats = XtreamParser.categories(json("""[{"category_id":"7","category_name":"Action","parent_id":0},{"category_id":8}]"""))
        assertEquals(listOf(VodCategory("7", "Action"), VodCategory("8", "Other")), cats)

        val movies = XtreamParser.movies(json("""
            [{"num":1,"name":"Big Movie (2019)","stream_id":101,"stream_icon":"http://img/1.jpg","rating":"7.4",
              "added":"1700000000","category_id":"7","container_extension":"mkv"},
             {"name":"No id"},
             {"name":"Plain","stream_id":"102","stream_icon":"","rating":"","category_id":null}]
        """), account)

        assertEquals(2, movies.size)
        val m = movies[0]
        assertEquals(listOf<Any?>("101", "Big Movie", "http://img/1.jpg", "7", 7.4, 2019), listOf(m.id, m.name, m.posterUrl, m.categoryId, m.rating, m.year))
        assertEquals("http://h/movie/u/p/101.mkv", m.streamUrl)
        assertEquals(Instant.ofEpochSecond(1700000000), m.added)
        assertEquals("2019  ·  ★ 7.4", m.subtitle)
        assertNull(movies[1].posterUrl)
        assertNull(movies[1].rating)
        assertNull(movies[1].categoryId)
        assertEquals("http://h/movie/u/p/102.mp4", movies[1].streamUrl)
    }

    @Test
    fun `parses movie details`() {
        val d = XtreamParser.movieDetails(json("""
            {"info":{"plot":"A plot.","genre":"Drama","cast":"A, B","director":"C","duration":"01:45:00",
                     "releasedate":"2019-05-01","backdrop_path":["http://img/bd.jpg"]},
             "movie_data":{"stream_id":101}}
        """))
        assertEquals(listOf("A plot.", "Drama", "A, B", "C", "01:45:00", "http://img/bd.jpg"), listOf(d.plot, d.genre, d.cast, d.director, d.duration, d.backdropUrl))
        assertEquals(VodDetails.None, XtreamParser.movieDetails(json("""{"info":[]}""")))
    }

    @Test
    fun `parses series with object or array episodes`() {
        val asObject = """
            {"seasons":[{"season_number":1,"name":"Pilot season"}],
             "info":{"name":"Show","plot":"Show plot","backdrop_path":"http://img/b.jpg"},
             "episodes":{"2":[{"id":"22","episode_num":"1","title":"Two-one","container_extension":"mp4","season":2,"info":{"duration":"00:42:00"}}],
                         "1":[{"id":"12","episode_num":2,"title":"One-two","season":1,"container_extension":"mkv","info":[]},
                              {"id":"11","episode_num":1,"title":"One-one","season":1,"container_extension":"mkv"}]}}
        """
        val d = XtreamParser.seriesDetails(json(asObject), account)

        assertEquals("Show plot", d.plot)
        assertEquals("http://img/b.jpg", d.backdropUrl)
        assertEquals(listOf(1, 2), d.seasons.map { it.number })
        assertEquals("Pilot season", d.seasons[0].name)
        assertEquals("Season 2", d.seasons[1].name)
        assertEquals(listOf("One-one", "One-two"), d.seasons[0].episodes.map { it.title })
        assertEquals("http://h/series/u/p/11.mkv", d.seasons[0].episodes[0].streamUrl)
        assertEquals("S02E01", d.seasons[1].episodes[0].label)
        assertEquals("00:42:00", d.seasons[1].episodes[0].duration)

        val asArray = """{"episodes":[[{"id":"1","episode_num":1,"season":1,"title":"E1"}]]}"""
        assertEquals(1, XtreamParser.seriesDetails(json(asArray), account).seasons.size)
    }

    @Test
    fun `survives garbage`() {
        assertEquals(emptyList(), XtreamParser.movies(json("not json"), account))
        assertEquals(emptyList(), XtreamParser.categories(json("""{"user_info":{"auth":0}}""")))
    }
}

class PlaylistLibraryTests {
    @Test
    fun `splits live movies and series and groups episodes`() = runBlocking {
        val channels = listOf(
            Channel("News", "http://h/live/u/p/1.ts", "News"),
            Channel("Plain stream", "http://h/u/p/2"),
            Channel("Some Film (2021)", "http://h/movie/u/p/3.mkv", "Movies EN", "http://img/3.jpg"),
            Channel("Great Show S01 E02 The Second", "http://h/series/u/p/5.mkv", "Series EN"),
            Channel("Great Show S01E01", "http://h/series/u/p/4.mkv", "Series EN", "http://img/show.jpg"),
            Channel("Great Show - S02E01", "http://h/series/u/p/6.mkv", "Series EN"),
            Channel("Other Show", "http://h/series/u/p/7.mkv", "Series EN"),
        )

        val (live, library) = PlaylistLibrary.split(channels)
        assertEquals(listOf("News", "Plain stream"), live.map { it.name })

        val movies = library.load(VodKind.Movie)
        val film = movies.items.single()
        assertEquals(Triple(2021, "Movies EN", "http://h/movie/u/p/3.mkv"), Triple(film.year, film.categoryId, film.streamUrl))
        assertEquals(listOf(VodCategory("Movies EN", "Movies EN")), movies.categories)

        val series = library.load(VodKind.Series)
        assertEquals(listOf("Great Show", "Other Show"), series.items.map { it.name })

        val details = library.details(series.items[0])
        assertEquals(listOf(1, 2), details.seasons.map { it.number })
        assertEquals(listOf("S01E01", "S01E02"), details.seasons[0].episodes.map { it.label })
        assertEquals("The Second", details.seasons[0].episodes[1].title)
    }

    @Test
    fun `parseEpisode handles common patterns`() {
        assertEquals(Triple("Show.Name", 3, 10), PlaylistLibrary.parseEpisode("Show.Name.S03E10.Finale").let { Triple(it.show, it.season, it.episode) })
        assertEquals(Triple("Show", 1, 5), PlaylistLibrary.parseEpisode("Show: s1 e5").let { Triple(it.show, it.season, it.episode) })
        assertEquals(Triple("Just A Name", 1, 0), PlaylistLibrary.parseEpisode("Just A Name").let { Triple(it.show, it.season, it.episode) })
    }
}

class ChannelCatalogTests {
    @Test
    fun `categories keep provider order and count favorites`() {
        val catalog = ChannelCatalog(listOf(
            Channel("B1", "u1", "Sports"), Channel("A1", "u2", "News"), Channel("B2", "u3", "Sports"), Channel("X", "u4"),
        ))
        val cats = catalog.categories(favorites = setOf("u3"))
        assertEquals(listOf("All channels" to 4, "Favorites" to 1, "Sports" to 2, "News" to 1, "Other" to 1), cats.map { it.name to it.count })
        assertEquals(listOf("B2"), catalog.channelsIn(ChannelCategory.FAVORITES, setOf("u3")).map { it.name })
        assertEquals(listOf("A1"), catalog.search("a1", EpgIndex.Empty, Instant.EPOCH).map { it.name })
    }
}

class ChannelCacheTests {
    @Test
    fun `keeps the latest list per source`() {
        val dir = kotlin.io.path.createTempDirectory().toFile()
        try {
            val cache = ChannelCache(dir)
            val channels = listOf(Channel("ESPN HD", "http://h/live/u/p/7.ts", "Sports", tvgId = "espn.us", rawName = "|US| ESPN ᴴᴰ",
                alternates = listOf("http://h/live/u/p/8.ts")))
            val source = "http://h/get.php?username=u&password=p"
            assertNull(cache.load(source))
            cache.save(channels, source)
            assertEquals(channels, cache.load(source))
            assertNull(cache.load("http://h/get.php?username=u&password=other"))

            // Saving another source's list replaces it, and no file name shows the password.
            cache.save(channels, "http://other/list.m3u")
            assertNull(cache.load(source))
            val files = dir.list()!!.toList()
            assertEquals(1, files.size)
            kotlin.test.assertFalse(files[0].contains("password"))
        } finally {
            dir.deleteRecursively()
        }
    }
}
