package app.floodedstream

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.junit4.createComposeRule
import app.floodedstream.core.Channel
import app.floodedstream.core.ChannelCatalog
import app.floodedstream.core.ChannelCategory
import app.floodedstream.core.EpgIndex
import app.floodedstream.core.Episode
import app.floodedstream.core.Programme
import app.floodedstream.core.Season
import app.floodedstream.core.VodCatalog
import app.floodedstream.core.VodCategory
import app.floodedstream.core.VodDetails
import app.floodedstream.core.VodItem
import app.floodedstream.core.VodKind
import app.floodedstream.data.SourceSettings
import app.floodedstream.data.WatchProgress
import app.floodedstream.phone.PhoneShell
import app.floodedstream.phone.Route
import app.floodedstream.phone.Tab
import app.floodedstream.phone.VodPlayerScreen
import app.floodedstream.tv.TvCategoryMenu
import app.floodedstream.tv.TvSearch
import app.floodedstream.tv.TvSection
import app.floodedstream.tv.TvShell
import app.floodedstream.ui.Brand
import app.floodedstream.ui.CategoryMenu
import app.floodedstream.ui.FloodedTheme
import com.github.takahirom.roborazzi.captureRoboImage
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.time.Duration
import java.time.Instant
import java.util.TimeZone

/**
 * Renders the main screens with sample data to app/build/outputs/roborazzi as PNGs, so the design can be
 * checked without a device: ./gradlew :app:testDebugUnitTest --tests app.floodedstream.ScreenshotTests
 * There is no network in tests, so logos show initials and posters show their gradient-and-title stand-in.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35])
class ScreenshotTests {
    private val now = Instant.parse("2026-12-06T20:40:00Z")

    init {
        TimeZone.setDefault(TimeZone.getTimeZone("UTC"))
    }

    private val channels = listOf(
        Channel("BBC One HD", "u1", "UK"), Channel("Channel 4", "u2", "UK"), Channel("Sky News", "u3", "News"),
        Channel("CNN International", "u4", "News"), Channel("Eurosport 1", "u5", "Sports"), Channel("Sky Sports F1", "u6", "Sports"),
        Channel("Discovery", "u7", "Documentary"), Channel("National Geographic", "u8", "Documentary"),
        Channel("Cartoon Network", "u9", "Kids"), Channel("Nickelodeon", "u10", "Kids"), Channel("MTV Hits", "u11", "Music"),
        Channel("Al Jazeera English", "u12", "News"),
    )

    private val shows = listOf(
        "Evening News", "Grand Designs", "The Briefing", "Connect the World", "Cycling: Track World Cup",
        "Formula 1: Season Review", "Gold Rush", "Wicked Tuna", "The Amazing World of Gumball", "SpongeBob SquarePants",
        "Non-stop Hits", "Inside Story",
    )
    private val later = listOf("Late Edition", "Film: The Long Road", "Newsnight", "Business Today", "Snooker Highlights", "Pit Stop")

    private val epg = EpgIndex(channels.flatMapIndexed { i, c ->
        val start = now.minus(Duration.ofMinutes(10L + i * 4))
        (0 until 8).map { k ->
            val s = start.plus(Duration.ofMinutes(60L * k))
            val e = start.plus(Duration.ofMinutes(60L * (k + 1)))
            Programme(c.epgKey, s, e, if (k == 0) shows[i] else later[(i + k) % later.size],
                "An evening of stories from around the world, with analysis and the latest headlines from our correspondents.")
        }
    })

    private val settings = SourceSettings(server = "http://example", username = "demo", password = "demo")

    private val state = LiveState(
        catalog = ChannelCatalog(channels),
        epg = epg,
        favorites = setOf("u1", "u3", "u5", "u7", "u9"),
        recentChannelUrls = listOf("u5", "u3", "u8"),
    )

    // ----- movies and series -----

    private fun movie(id: Int, name: String, cat: String, year: Int, rating: Double) =
        VodItem(VodKind.Movie, "m$id", name, categoryId = cat, rating = rating, year = year, added = now.minus(Duration.ofDays(id.toLong())), streamUrl = "movie$id")

    private val movies = listOf(
        movie(1, "Northern Lights", "a", 2026, 7.4), movie(2, "The Quiet Harbour", "d", 2025, 8.1), movie(3, "Velocity", "a", 2026, 6.6),
        movie(4, "Paper Moons", "c", 2024, 7.0), movie(5, "Last Train West", "d", 2025, 7.8), movie(6, "Glass Garden", "c", 2026, 6.9),
        movie(7, "Iron Coast", "a", 2023, 6.2), movie(8, "Small Hours", "d", 2026, 7.2), movie(9, "Summer at Lake Elm", "c", 2022, 6.4),
        movie(10, "The Cartographer", "d", 2024, 8.4), movie(11, "Signal Lost", "a", 2025, 6.8), movie(12, "Kite Season", "c", 2026, 7.1),
    )
    private val series = listOf(
        VodItem(VodKind.Series, "s1", "Harbour Lights", categoryId = "x", rating = 8.6, year = 2025, added = now.minus(Duration.ofHours(5))),
        VodItem(VodKind.Series, "s2", "The Firm Ground", categoryId = "x", rating = 7.9, year = 2024, added = now.minus(Duration.ofDays(2))),
        VodItem(VodKind.Series, "s3", "Low Tide", categoryId = "y", rating = 7.2, year = 2026, added = now.minus(Duration.ofDays(3))),
        VodItem(VodKind.Series, "s4", "Backroads", categoryId = "y", rating = 8.0, year = 2023, added = now.minus(Duration.ofDays(4))),
        VodItem(VodKind.Series, "s5", "Night Desk", categoryId = "x", rating = 6.9, year = 2026, added = now.minus(Duration.ofDays(6))),
    )
    private val episodes = (1..8).map { n ->
        Episode("e$n", 1, n, listOf("Pilot", "Undertow", "The Map Room", "Crossing", "Salt", "Fog Bank", "Leeward", "Home Port")[n - 1], "ep$n",
            plot = "A storm forces the crew to choose between the cargo and the town that depends on it.", duration = "52 min")
    }
    private val progress = listOf(
        WatchProgress("movie2", VodKind.Movie, "m2", "The Quiet Harbour", "2025", null, 2_400_000, 6_300_000, 3),
        WatchProgress("ep3", VodKind.Series, "s1", "Harbour Lights", "S01E03 · The Map Room", null, 1_200_000, 3_120_000, 2, "e3"),
    )
    private val vod = VodState(
        available = true,
        movies = VodSection(provided = VodCatalog(listOf(VodCategory("a", "Action"), VodCategory("d", "Drama"), VodCategory("c", "Comedy")), movies)),
        series = VodSection(provided = VodCatalog(listOf(VodCategory("x", "Drama Series"), VodCategory("y", "Documentary Series")), series)),
        progress = progress,
        favorites = setOf("Movie:m10", "Movie:m5"),
    )
    private val movieDetails = DetailsState(
        movies[9], loading = false,
        details = VodDetails(
            plot = "A mapmaker hired to chart a disputed coastline finds the maps were never meant to be accurate, and that someone wants them to stay that way.",
            genre = "Drama, Mystery", cast = "Ava Morrow, Daniel Kest, Priya Lane, Tom Halloway, June Okafor", director = "Mara Velde",
            duration = "2h 11m", releaseDate = "2024-03-08",
        ),
    )
    private val seriesDetails = DetailsState(
        series[0], loading = false,
        details = VodDetails(
            plot = "In a fishing town on the edge of the map, a harbour master keeps the lights on and the secrets in.",
            genre = "Drama", cast = "Lena Hart, Owen Price, Sam Ito", seasons = listOf(Season(1, "Season 1", episodes), Season(2, "Season 2", episodes.take(3))),
        ),
    )

    private fun shot(name: String, content: @Composable () -> Unit) =
        captureRoboImage("build/outputs/roborazzi/$name.png") { FloodedTheme(content) }

    @Composable
    private fun Phone(live: LiveState = state, v: VodState = vod, tab: Tab = Tab.Home, route: Route? = null) =
        PhoneShell(live, v, settings, now, LiveActions.None, VodActions.None, tab, route)

    @Test @Config(qualifiers = "w393dp-h852dp-xxhdpi")
    fun phoneHome() = shot("phone_home") { Phone() }

    @Test @Config(qualifiers = "w393dp-h852dp-xxhdpi")
    fun phoneHomeLiveOnly() = shot("phone_home_live_only") { Phone(v = VodState()) }

    @Test @Config(qualifiers = "w393dp-h852dp-xxhdpi")
    fun phoneLive() = shot("phone_live") { Phone(tab = Tab.Live) }

    @Test @Config(qualifiers = "w393dp-h852dp-xxhdpi")
    fun phoneGuide() = shot("phone_guide") { Phone(route = Route.Guide(ChannelCategory.ALL)) }

    @Test @Config(qualifiers = "w393dp-h852dp-xxhdpi")
    fun phoneMovies() = shot("phone_movies") { Phone(tab = Tab.Movies) }

    @Test @Config(qualifiers = "w393dp-h852dp-xxhdpi")
    fun phoneSeries() = shot("phone_series") { Phone(tab = Tab.Series) }

    @Test @Config(qualifiers = "w393dp-h852dp-xxhdpi")
    fun phoneGrid() = shot("phone_grid") { Phone(tab = Tab.Movies, route = Route.VodGrid(VodKind.Movie, "d", "Drama")) }

    @Test @Config(qualifiers = "w393dp-h852dp-xxhdpi")
    fun phoneMovieDetails() = shot("phone_movie_details") { Phone(v = vod.copy(details = movieDetails), tab = Tab.Movies) }

    @Test @Config(qualifiers = "w393dp-h852dp-xxhdpi")
    fun phoneSeriesDetails() = shot("phone_series_details") { Phone(v = vod.copy(details = seriesDetails), tab = Tab.Series) }

    @Test @Config(qualifiers = "w393dp-h852dp-xxhdpi")
    fun phoneSearch() = shot("phone_search") { Phone(route = Route.Search("ha")) }

    @Test @Config(qualifiers = "w393dp-h852dp-xxhdpi")
    fun phoneSettings() = shot("phone_settings") { Phone(route = Route.Settings) }

    @Test @Config(qualifiers = "w852dp-h393dp-xxhdpi")
    fun phonePlayer() = shot("phone_player") { Phone(live = state.copy(playing = Playing(channels, 4))) }

    @Test @Config(qualifiers = "w852dp-h393dp-xxhdpi")
    fun phoneVodPlayer() = shot("phone_vod_player") {
        VodPlayerScreen(VodPlayback(progress[1], progress[1].positionMs, next = {}), VodActions.None)
    }

    @Test @Config(qualifiers = "w1194dp-h834dp-xhdpi")
    fun tablet() = shot("tablet_home") { Phone() }

    @Test @Config(qualifiers = "w1194dp-h834dp-xhdpi")
    fun tabletMovies() = shot("tablet_movies") { Phone(tab = Tab.Movies) }

    @Test @Config(qualifiers = "w1194dp-h834dp-xhdpi")
    fun tabletDetails() = shot("tablet_details") { Phone(v = vod.copy(details = movieDetails), tab = Tab.Movies) }

    @Composable
    private fun Tv(live: LiveState = state, v: VodState = vod, section: TvSection = TvSection.Home, focus: Boolean = true) =
        TvShell(live, v, settings, now, LiveActions.None, VodActions.None, section, focusContent = focus)

    @Test @Config(qualifiers = "w960dp-h540dp-television-xhdpi")
    fun tvHome() = shot("tv_home") { Tv() }

    @Test @Config(qualifiers = "w960dp-h540dp-television-xhdpi")
    fun tvHomeTabs() = shot("tv_home_tabs") { Tv(focus = false) }

    @Test @Config(qualifiers = "w960dp-h540dp-television-xhdpi")
    fun tv() = shot("tv_live") { Tv(section = TvSection.Live) }

    @Test @Config(qualifiers = "w960dp-h540dp-television-xhdpi")
    fun tvGuide() = shot("tv_guide") { Tv(section = TvSection.Guide) }

    @Test @Config(qualifiers = "w960dp-h540dp-television-xhdpi")
    fun tvMovies() = shot("tv_movies") { Tv(section = TvSection.Movies) }

    @Test @Config(qualifiers = "w960dp-h540dp-television-xhdpi")
    fun tvDetails() = shot("tv_details") { Tv(v = vod.copy(details = seriesDetails)) }

    @Test @Config(qualifiers = "w960dp-h540dp-television-xhdpi")
    fun tvPlayer() = shot("tv_player") { Tv(live = state.copy(playing = Playing(channels, 2))) }

    @Test @Config(qualifiers = "w960dp-h540dp-television-xhdpi")
    fun tvVodPlayer() = shot("tv_vod_player") { Tv(v = vod.copy(playback = VodPlayback(progress[0], progress[0].positionMs))) }

    @Test @Config(qualifiers = "w960dp-h540dp-television-xhdpi")
    fun tvSearch() = shot("tv_search") {
        Box(Modifier.background(Brand.Bg)) { TvSearch("ha", {}, state, vod, now, LiveActions.None, VodActions.None) }
    }

    @Test @Config(qualifiers = "w960dp-h540dp-television-xhdpi")
    fun tvSearchTab() = shot("tv_search_tab") { Tv(section = TvSection.Search, focus = false) }

    /** Several groups in "UK · Sports", so there is something to move out of it. */
    private val sections = ChannelCatalog(listOf("Sky Sports", "NFL", "Boxing").map { Channel(it, "s:$it", "UK · $it") })

    @get:Rule val compose = createComposeRule()

    /** Like [shot], for something that opens in a dialog. */
    private fun dialogShot(name: String, content: @Composable () -> Unit) {
        compose.setContent { FloodedTheme(content) }
        compose.onNode(isDialog()).captureRoboImage("build/outputs/roborazzi/$name.png")
    }

    @Test @Config(qualifiers = "w393dp-h852dp-xxhdpi")
    fun phoneCategoryMenu() = dialogShot("phone_category_menu") { CategoryMenu(sections, "UK · Sky Sports", LiveActions.None) {} }

    @Test @Config(qualifiers = "w960dp-h540dp-television-xhdpi")
    fun tvCategoryMenu() = dialogShot("tv_category_menu") { TvCategoryMenu(sections, "UK · Sky Sports", LiveActions.None) {} }

    private val multiview = Multiview(listOf(channels[0], channels[4], channels[2], null), audio = 1)

    @Test @Config(qualifiers = "w852dp-h393dp-xxhdpi")
    fun phoneMultiview() = shot("phone_multiview") { Phone(live = state.copy(multiview = multiview)) }

    @Test @Config(qualifiers = "w852dp-h393dp-xxhdpi")
    fun phoneMultiviewPicker() = shot("phone_multiview_picker") { Phone(live = state.copy(multiview = multiview.copy(picking = 3))) }

    @Test @Config(qualifiers = "w960dp-h540dp-television-xhdpi")
    fun tvMultiview() = shot("tv_multiview") { Tv(live = state.copy(multiview = multiview)) }

    @Test @Config(qualifiers = "w960dp-h540dp-television-xhdpi")
    fun tvMultiviewPicker() = shot("tv_multiview_picker") { Tv(live = state.copy(multiview = multiview.copy(picking = 0))) }
}
