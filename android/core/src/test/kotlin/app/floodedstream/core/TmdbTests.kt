package app.floodedstream.core

import kotlinx.coroutines.runBlocking
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Uses the TMDB responses in samples/tmdb, which the Windows and Roku tests read too. */
class TmdbTests {
    private fun text(name: String) = File("../../samples/tmdb/$name").readText(Charsets.UTF_8)
    private fun sample(name: String) = XtreamParser.parse(text(name))

    @Test
    fun `picks the right search result`() {
        val search = sample("search-movie.json")
        assertEquals(841, TmdbParser.bestMatch(search, "Dune", 1984))
        assertEquals(438631, TmdbParser.bestMatch(search, "Dune", 2021))
        assertEquals(438631, TmdbParser.bestMatch(search, "Dune", null))
        assertNull(TmdbParser.bestMatch(search, "Dune", 2000))
        assertEquals(693134, TmdbParser.bestMatch(search, "Dune Part Two", 2024))
        assertNull(TmdbParser.bestMatch(search, "Arrival", 2016))
    }

    @Test
    fun `searches for the clean title`() {
        assertEquals("The Office", TmdbParser.query("EN - The Office (US) HD"))
        assertEquals("Dune", TmdbParser.query("Dune (1984) 4K"))
        assertEquals("Glory", TmdbParser.query("|EN| Glory [1989]"))
    }

    @Test
    fun `reads movie details`() {
        val info = TmdbParser.details(sample("movie.json"), VodKind.Movie)
        assertEquals(841, info.id)
        assertTrue(info.plot!!.startsWith("In the year 10,191"))
        assertEquals("Action, Science Fiction", info.genre)
        assertEquals("Kyle MacLachlan, Francesca Annis, Brad Dourif, José Ferrer, Linda Hunt, Freddie Jones", info.cast)
        assertEquals("David Lynch", info.director)
        assertEquals("2h 17m", info.duration)
        assertEquals("https://image.tmdb.org/t/p/w500/a3nDwAnKAl0jsSmsGaO.jpg", info.posterUrl)
        assertEquals("https://image.tmdb.org/t/p/w1280/pCHV6BntWLO2H6wQOj4LwzAWqpa.jpg", info.backdropUrl)
        assertEquals(6.2 to 1984, info.rating to info.year)
    }

    @Test
    fun `reads series details`() {
        val info = TmdbParser.details(sample("tv.json"), VodKind.Series)
        assertEquals(Triple("Comedy", "22m", 2005), Triple(info.genre, info.duration, info.year))
        assertEquals("Steve Carell, Rainn Wilson", info.cast)
        assertNull(info.director)
        assertNull(info.rating)
        assertNull(info.backdropUrl)
    }

    @Test
    fun `provider details win and blanks are filled`() {
        val info = TmdbParser.details(sample("movie.json"), VodKind.Movie)
        val filled = TmdbParser.fill(VodDetails(plot = "The provider's plot"), info)
        assertEquals("The provider's plot", filled.plot)
        assertEquals("David Lynch", filled.director)
        assertEquals(info.posterUrl, filled.posterUrl)
    }

    private class Fake(var status: Int = 200) {
        val requests = mutableListOf<Pair<String, Map<String, String>>>()
        suspend fun fetch(url: String, headers: Map<String, String>): String {
            requests += url to headers
            if (status != 200) throw HttpStatusException(status, "HTTP $status")
            val file = when {
                "/search/movie" in url -> "search-movie.json"
                "/search/tv" in url -> "search-tv.json"
                "/movie/" in url -> "movie.json"
                else -> "tv.json"
            }
            return File("../../samples/tmdb/$file").readText()
        }
    }

    @Test
    fun `looks up with an api key and remembers`() = runBlocking<Unit> {
        val fake = Fake()
        val client = TmdbClient(" 0123456789abcdef0123456789abcdef ", fetch = fake::fetch)
        assertEquals("David Lynch", client.find(VodKind.Movie, "EN - Dune (1984) [4K]", 1984)?.director)
        client.find(VodKind.Movie, "Dune 4K", 1984)
        assertEquals(2, fake.requests.size)
        assertTrue("/search/movie?query=Dune&primary_release_year=1984" in fake.requests[0].first)
        assertTrue("api_key=0123456789abcdef0123456789abcdef" in fake.requests[0].first)
        assertTrue("/movie/841?append_to_response=credits" in fake.requests[1].first)
        assertTrue(fake.requests[0].second.isEmpty())
    }

    @Test
    fun `read access tokens go in a header`() = runBlocking<Unit> {
        val fake = Fake()
        val token = "eyJhbGciOiJIUzI1NiJ9." + "x".repeat(60)
        TmdbClient(token, fetch = fake::fetch).find(VodKind.Series, "The Office (US)", null)
        assertEquals("Bearer $token", fake.requests[0].second["Authorization"])
        assertTrue("api_key" !in fake.requests[0].first)
        assertTrue("/tv/2316?" in fake.requests[1].first)
    }

    @Test
    fun `a rejected key is reported and tried again next time`() = runBlocking<Unit> {
        val fake = Fake(status = 401)
        val client = TmdbClient("wrong", fetch = fake::fetch)
        assertFailsWith<TmdbKeyException> { client.find(VodKind.Movie, "Dune", 1984) }
        fake.status = 200
        assertNotNull(client.find(VodKind.Movie, "Dune", 1984))
    }
}
