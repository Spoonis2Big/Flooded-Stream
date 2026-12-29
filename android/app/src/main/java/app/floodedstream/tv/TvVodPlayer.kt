package app.floodedstream.tv

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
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
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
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
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.tv.material3.Text
import app.floodedstream.VodActions
import app.floodedstream.VodPlayback
import app.floodedstream.ui.Brand
import app.floodedstream.ui.PlayerSurface
import app.floodedstream.ui.ProgressLine
import app.floodedstream.ui.Type
import app.floodedstream.ui.rememberLivePlayer
import kotlinx.coroutines.delay

/**
 * Movies and episodes on TV. OK pauses, ◀ ▶ skip 10 s, ⏪ ⏩ 30 s, Back stops. The position is saved every 10 s and
 * on exit, and the next episode starts by itself.
 */
@Composable
fun TvVodPlayer(playback: VodPlayback, actions: VodActions, controlsInitiallyVisible: Boolean = true) {
    val record = playback.record
    val player = rememberLivePlayer(playback.streamUrls, live = false, startMs = playback.startMs)
    val focus = remember { FocusRequester() }
    var controls by remember { mutableStateOf(controlsInitiallyVisible) }
    var touches by remember { mutableIntStateOf(0) }
    val latest by rememberUpdatedState(player)

    BackHandler { actions.stopVod() }
    LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
    DisposableEffect(Unit) { onDispose { if (latest.durationMs > 0) actions.saveProgress(latest.positionMs, latest.durationMs) } }
    LaunchedEffect(record.streamUrl) {
        while (true) {
            delay(10_000)
            if (player.isPlaying && player.durationMs > 0) actions.saveProgress(player.positionMs, player.durationMs)
        }
    }
    LaunchedEffect(player.ended) {
        if (player.ended) {
            actions.saveProgress(player.durationMs, player.durationMs)
            playback.next?.invoke() ?: actions.stopVod()
        }
    }
    LaunchedEffect(controls, touches, player.isPlaying) {
        if (controls && player.isPlaying) {
            delay(4_000)
            controls = false
        }
    }
    fun show(action: () -> Unit): Boolean {
        action()
        controls = true
        touches++
        return true
    }

    Box(
        Modifier.fillMaxSize().background(Color.Black).focusRequester(focus)
            .onKeyEvent { e ->
                if (e.type != KeyEventType.KeyDown) return@onKeyEvent false
                when (e.key) {
                    Key.DirectionCenter, Key.Enter, Key.MediaPlayPause, Key.MediaPlay, Key.MediaPause -> show { if (controls || e.key != Key.DirectionCenter) player.togglePause() }
                    Key.DirectionLeft -> show { player.seekBy(-10_000) }
                    Key.DirectionRight -> show { player.seekBy(10_000) }
                    Key.MediaRewind -> show { player.seekBy(-30_000) }
                    Key.MediaFastForward -> show { player.seekBy(30_000) }
                    Key.DirectionUp, Key.DirectionDown, Key.Info -> show {}
                    Key.MediaNext -> playback.next?.let { it(); true } ?: false
                    else -> false
                }
            }
            .focusable(),
    ) {
        PlayerSurface(player, Modifier.fillMaxSize())
        if (player.isBuffering) CircularProgressIndicator(Modifier.align(Alignment.Center), color = Color.White)
        player.failure?.let {
            Column(Modifier.align(Alignment.Center).tvPanel().padding(28.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                Text("Can't play this title", style = Type.Title2, color = Color.White)
                Text("The server didn't respond ($it).", style = Type.Body, color = Brand.Secondary)
            }
        }
        AnimatedVisibility(controls, enter = fadeIn(), exit = fadeOut(), modifier = Modifier.fillMaxSize()) {
            Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0f to Color(0x99000000), 0.25f to Color.Transparent, 0.6f to Color.Transparent, 1f to Color(0xE6000000)))) {
                Column(Modifier.align(Alignment.TopStart).padding(start = TvSide, top = 32.dp)) {
                    Text(record.title, style = Type.Title1, color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    record.subtitle?.let { Text(it, style = Type.Callout, color = Brand.Secondary, maxLines = 1) }
                }
                Column(Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(horizontal = TvSide, vertical = 32.dp)) {
                    val duration = player.durationMs.takeIf { it > 0 } ?: record.durationMs
                    val position = if (player.durationMs > 0) player.positionMs else playback.startMs
                    val fraction = if (duration > 0) position.toFloat() / duration else 0f
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Box(Modifier.size(44.dp).clip(CircleShape).background(Color.White), contentAlignment = Alignment.Center) {
                            Icon(if (player.isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, null, tint = Color.Black, modifier = Modifier.size(26.dp))
                        }
                        Spacer(Modifier.width(16.dp))
                        Text(formatTime(position), style = Type.Callout, color = Color.White)
                        ProgressLine(fraction, Modifier.weight(1f).padding(horizontal = 14.dp), color = Color.White, track = Color.White.copy(alpha = 0.3f), height = 6.dp)
                        Text(if (duration > 0) "-" + formatTime(duration - position) else "--:--", style = Type.Callout, color = Color.White)
                    }
                    Spacer(Modifier.height(10.dp))
                    Text(
                        listOfNotNull("OK  pause", "◀ ▶  10 s", if (playback.next != null) "Next track key  next episode" else null, "Back  stop").joinToString("      "),
                        style = Type.Footnote, color = Brand.Tertiary,
                        modifier = Modifier.clip(RoundedCornerShape(8.dp)),
                    )
                }
            }
        }
    }
}
