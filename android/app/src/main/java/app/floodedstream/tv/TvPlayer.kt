package app.floodedstream.tv

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.tv.material3.Text
import app.floodedstream.LiveActions
import app.floodedstream.LiveState
import app.floodedstream.ui.Brand
import app.floodedstream.ui.ChannelLogo
import app.floodedstream.ui.LiveBadge
import app.floodedstream.ui.PlayerSurface
import app.floodedstream.ui.ProgressLine
import app.floodedstream.ui.Type
import app.floodedstream.ui.clock
import app.floodedstream.ui.rememberLivePlayer
import kotlinx.coroutines.delay
import java.time.Instant

/**
 * Full-screen player. ▲ ▼ / channel keys change channel, OK shows the info banner, ▶ or Menu opens multiview,
 * Back returns to the list.
 */
@Composable
fun TvPlayer(state: LiveState, now: Instant, actions: LiveActions) {
    val playing = state.playing ?: return
    val channel = playing.channel
    val player = rememberLivePlayer(channel.streamUrls, live = true)
    val focus = remember { FocusRequester() }
    var showBanner by remember { mutableStateOf(true) }

    BackHandler { actions.stopPlaying() }
    LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
    LaunchedEffect(playing.index, showBanner) {
        if (showBanner) {
            delay(5_000)
            showBanner = false
        }
    }

    Box(
        Modifier.fillMaxSize().background(Color.Black)
            .focusRequester(focus)
            .onKeyEvent { e ->
                if (e.type != KeyEventType.KeyDown) return@onKeyEvent false
                when (e.key) {
                    Key.DirectionUp, Key.ChannelUp -> { actions.step(-1); showBanner = true; true }
                    Key.DirectionDown, Key.ChannelDown -> { actions.step(1); showBanner = true; true }
                    Key.DirectionCenter, Key.Enter, Key.Info -> { showBanner = !showBanner; true }
                    Key.MediaPlayPause, Key.MediaPlay, Key.MediaPause -> { player.togglePause(); true }
                    Key.DirectionRight, Key.Menu -> { actions.startMultiview(); true }
                    else -> false
                }
            }
            .focusable(),
    ) {
        PlayerSurface(player, Modifier.fillMaxSize())
        if (player.isBuffering) CircularProgressIndicator(Modifier.align(Alignment.Center), color = Color.White)
        player.failure?.let {
            Column(
                Modifier.align(Alignment.Center).clip(RoundedCornerShape(20.dp)).background(Color(0xCC1C1C1E)).padding(28.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Text("Can't play this channel", style = Type.Title2, color = Color.White)
                Text("The stream didn't respond ($it). Press ▲ or ▼ to try another.", style = Type.Body, color = Brand.Secondary)
            }
        }

        AnimatedVisibility(
            showBanner,
            enter = fadeIn() + slideInVertically { it / 3 },
            exit = fadeOut() + slideOutVertically { it / 3 },
            modifier = Modifier.align(Alignment.BottomCenter),
        ) {
            val programme = state.epg.now(channel, now)
            val next = state.epg.next(channel, now)
            Box(Modifier.fillMaxWidth().background(Brush.verticalGradient(listOf(Color.Transparent, Color(0xCC000000))))) {
                Row(
                    Modifier.padding(start = 48.dp, end = 48.dp, top = 60.dp, bottom = 32.dp).fillMaxWidth()
                        .clip(RoundedCornerShape(24.dp)).background(Color(0xD91C1C1E)).padding(24.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    ChannelLogo(channel, 96.dp, corner = 20.dp)
                    Spacer(Modifier.width(24.dp))
                    Column(Modifier.weight(1f)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            LiveBadge()
                            Spacer(Modifier.width(10.dp))
                            Text("${playing.index + 1}  ${channel.name}", style = Type.Callout.copy(fontWeight = FontWeight.SemiBold), color = Brand.Secondary, maxLines = 1)
                        }
                        Spacer(Modifier.height(4.dp))
                        Text(programme?.title ?: channel.name, style = Type.Title1, color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        programme?.extra?.let { Text(it, style = Type.Callout, color = Brand.Secondary, maxLines = 1, overflow = TextOverflow.Ellipsis) }
                        if (programme != null) {
                            Spacer(Modifier.height(10.dp))
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(programme.start.clock(), style = Type.Footnote, color = Brand.Secondary)
                                ProgressLine(programme.progressAt(now), Modifier.weight(1f).padding(horizontal = 12.dp), color = Color.White, track = Color.White.copy(alpha = 0.2f), height = 5.dp)
                                Text(programme.stop.clock(), style = Type.Footnote, color = Brand.Secondary)
                            }
                        }
                        if (next != null) {
                            Spacer(Modifier.height(8.dp))
                            Text("Up next  ${next.start.clock()}  ${next.title}", style = Type.Callout, color = Brand.Tertiary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                        Spacer(Modifier.height(8.dp))
                        Text("▶  Multiview: up to four channels at once", style = Type.Footnote, color = Brand.Tertiary)
                    }
                }
            }
        }
    }
}
