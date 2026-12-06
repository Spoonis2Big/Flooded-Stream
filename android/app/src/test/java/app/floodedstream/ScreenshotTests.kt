package app.floodedstream

import androidx.compose.runtime.Composable
import app.floodedstream.core.Channel
import app.floodedstream.core.ChannelCatalog
import app.floodedstream.core.EpgIndex
import app.floodedstream.core.Programme
import app.floodedstream.data.SourceSettings
import app.floodedstream.phone.PhoneShell
import app.floodedstream.phone.Tab
import app.floodedstream.tv.TvShell
import app.floodedstream.ui.FloodedTheme
import com.github.takahirom.roborazzi.captureRoboImage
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

    private val epg = EpgIndex(channels.flatMapIndexed { i, c ->
        val start = now.minus(Duration.ofMinutes(10L + i * 4))
        listOf(
            Programme(c.epgKey, start, start.plus(Duration.ofMinutes(60)), shows[i],
                "An evening of stories from around the world, with analysis and the latest headlines from our correspondents."),
            Programme(c.epgKey, start.plus(Duration.ofMinutes(60)), start.plus(Duration.ofMinutes(120)), "Late Edition"),
        )
    })

    private val settings = SourceSettings(server = "http://example", username = "demo", password = "demo")

    private val state = LiveState(
        catalog = ChannelCatalog(channels),
        epg = epg,
        favorites = setOf("u1", "u3", "u5", "u7", "u9"),
        lastChannelUrl = "u5",
    )

    private fun shot(name: String, content: @Composable () -> Unit) =
        captureRoboImage("build/outputs/roborazzi/$name.png") { FloodedTheme(content) }

    @Test @Config(qualifiers = "w393dp-h852dp-xxhdpi")
    fun phoneHome() = shot("phone_home") { PhoneShell(state, settings, now, LiveActions.None, Tab.Home) }

    @Test @Config(qualifiers = "w393dp-h852dp-xxhdpi")
    fun phoneLive() = shot("phone_live") { PhoneShell(state.copy(category = "News"), settings, now, LiveActions.None, Tab.Live) }

    @Test @Config(qualifiers = "w393dp-h852dp-xxhdpi")
    fun phoneSearch() = shot("phone_search") { PhoneShell(state.copy(query = "sky"), settings, now, LiveActions.None, Tab.Search) }

    @Test @Config(qualifiers = "w393dp-h852dp-xxhdpi")
    fun phoneSettings() = shot("phone_settings") { PhoneShell(state, settings, now, LiveActions.None, Tab.Settings) }

    @Test @Config(qualifiers = "w852dp-h393dp-xxhdpi")
    fun phonePlayer() = shot("phone_player") { PhoneShell(state.copy(playing = Playing(channels, 4)), settings, now, LiveActions.None) }

    @Test @Config(qualifiers = "w1194dp-h834dp-xhdpi")
    fun tablet() = shot("tablet_home") { PhoneShell(state, settings, now, LiveActions.None) }

    @Test @Config(qualifiers = "w960dp-h540dp-television-xhdpi")
    fun tv() = shot("tv_live") { TvShell(state, settings, now, LiveActions.None, focusedForPreview = channels[2]) }

    @Test @Config(qualifiers = "w960dp-h540dp-television-xhdpi")
    fun tvPlayer() = shot("tv_player") { TvShell(state.copy(playing = Playing(channels, 2)), settings, now, LiveActions.None) }
}
