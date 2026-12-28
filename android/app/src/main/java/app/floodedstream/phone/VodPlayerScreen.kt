package app.floodedstream.phone

import android.content.pm.ActivityInfo
import androidx.activity.compose.BackHandler
import androidx.activity.compose.LocalActivity
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Forward10
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Replay10
import androidx.compose.material.icons.rounded.SkipNext
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.floodedstream.VodActions
import app.floodedstream.VodPlayback
import app.floodedstream.ui.PlayerSurface
import app.floodedstream.ui.Type
import app.floodedstream.ui.rememberLivePlayer
import kotlinx.coroutines.delay

/**
 * Movie / episode player: seek bar, 10-second skips, resume position saved every few seconds and on exit,
 * and the next episode starting by itself.
 */
@Composable
fun VodPlayerScreen(playback: VodPlayback, actions: VodActions, controlsInitiallyVisible: Boolean = true) {
    val record = playback.record
    val player = rememberLivePlayer(playback.streamUrls, live = false, startMs = playback.startMs)
    var controls by remember { mutableStateOf(controlsInitiallyVisible) }
    var interactions by remember { mutableIntStateOf(0) }
    var scrubbing by remember { mutableStateOf<Float?>(null) }
    var savedFraction by remember { mutableFloatStateOf(0f) }
    val activity = LocalActivity.current
    val latest by rememberUpdatedState(player)

    DisposableEffect(Unit) {
        val previous = activity?.requestedOrientation
        activity?.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
        onDispose {
            activity?.requestedOrientation = previous ?: ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
            if (latest.durationMs > 0) actions.saveProgress(latest.positionMs, latest.durationMs)
        }
    }
    BackHandler { actions.stopVod() }

    // Save where we are every 10 seconds of playback.
    LaunchedEffect(record.streamUrl) {
        while (true) {
            delay(10_000)
            if (player.isPlaying && player.durationMs > 0) actions.saveProgress(player.positionMs, player.durationMs)
        }
    }
    LaunchedEffect(player.ended) {
        if (player.ended) {
            actions.saveProgress(player.durationMs, player.durationMs)
            val next = playback.next
            if (next != null) next() else actions.stopVod()
        }
    }
    LaunchedEffect(controls, interactions, player.isPlaying, scrubbing) {
        if (controls && player.isPlaying && scrubbing == null) {
            delay(4_000)
            controls = false
        }
    }
    savedFraction = if (player.durationMs > 0) player.positionMs.toFloat() / player.durationMs else record.fraction

    fun touch(action: () -> Unit) {
        interactions++
        action()
    }

    Box(
        Modifier.fillMaxSize().background(Color.Black)
            .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) { controls = !controls },
    ) {
        PlayerSurface(player, Modifier.fillMaxSize())
        if (player.isBuffering && !controls) CircularProgressIndicator(Modifier.align(Alignment.Center), color = Color.White)
        player.failure?.let {
            Column(
                Modifier.align(Alignment.Center).clip(RoundedCornerShape(16.dp)).background(Color(0xCC1C1C1E)).padding(20.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Text("Can't play this title", style = Type.Headline, color = Color.White)
                Text("The server didn't respond ($it).", style = Type.Subhead, color = Color.White.copy(alpha = 0.7f))
            }
        }

        AnimatedVisibility(controls, enter = fadeIn(), exit = fadeOut(), modifier = Modifier.fillMaxSize()) {
            Box(Modifier.fillMaxSize()) {
                Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0f to Color(0xB3000000), 0.3f to Color.Transparent, 0.6f to Color.Transparent, 1f to Color(0xD9000000))))
                Column(Modifier.fillMaxSize().safeDrawingPadding().padding(horizontal = 20.dp, vertical = 12.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        RoundButton(Icons.Rounded.KeyboardArrowDown, "Close", 40.dp) { actions.stopVod() }
                        Spacer(Modifier.width(14.dp))
                        Column(Modifier.weight(1f)) {
                            Text(record.title, style = Type.Headline, color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            record.subtitle?.let { Text(it, style = Type.Footnote, color = Color.White.copy(alpha = 0.7f), maxLines = 1, overflow = TextOverflow.Ellipsis) }
                        }
                        playback.next?.let { next ->
                            Row(
                                Modifier.clip(CircleShape).background(Color.White.copy(alpha = 0.16f)).clickable { next() }.padding(horizontal = 14.dp, vertical = 8.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text("Next episode", style = Type.Subhead, color = Color.White)
                                Icon(Icons.Rounded.SkipNext, null, tint = Color.White, modifier = Modifier.padding(start = 4.dp).size(20.dp))
                            }
                        }
                    }
                    Spacer(Modifier.weight(1f))
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(40.dp, Alignment.CenterHorizontally), verticalAlignment = Alignment.CenterVertically) {
                        RoundButton(Icons.Rounded.Replay10, "Back 10 seconds", 52.dp) { touch { player.seekBy(-10_000) } }
                        RoundButton(if (player.isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, "Play or pause", 72.dp) { touch { player.togglePause() } }
                        RoundButton(Icons.Rounded.Forward10, "Forward 10 seconds", 52.dp) { touch { player.seekBy(10_000) } }
                    }
                    Spacer(Modifier.weight(1f))
                    val duration = player.durationMs.takeIf { it > 0 } ?: record.durationMs
                    val fraction = scrubbing ?: savedFraction
                    Slider(
                        value = fraction.coerceIn(0f, 1f),
                        onValueChange = { scrubbing = it; interactions++ },
                        onValueChangeFinished = { scrubbing?.let { player.seekTo((it * duration).toLong()) }; scrubbing = null },
                        enabled = duration > 0,
                        colors = SliderDefaults.colors(thumbColor = Color.White, activeTrackColor = Color.White, inactiveTrackColor = Color.White.copy(alpha = 0.3f)),
                        modifier = Modifier.fillMaxWidth().height(28.dp),
                    )
                    Row {
                        Text(formatTime((fraction * duration).toLong()), style = Type.Caption, color = Color.White.copy(alpha = 0.85f))
                        Spacer(Modifier.weight(1f))
                        Text(if (duration > 0) "-" + formatTime(duration - (fraction * duration).toLong()) else "--:--", style = Type.Caption, color = Color.White.copy(alpha = 0.85f))
                    }
                }
            }
        }
    }
}

@Composable
private fun RoundButton(icon: ImageVector, description: String, size: Dp, onClick: () -> Unit) {
    Box(Modifier.size(size).clip(CircleShape).background(Color.White.copy(alpha = 0.16f)).clickable(onClick = onClick), contentAlignment = Alignment.Center) {
        Icon(icon, description, tint = Color.White, modifier = Modifier.size(size * 0.55f))
    }
}
