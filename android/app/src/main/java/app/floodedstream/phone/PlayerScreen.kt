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
import androidx.compose.material.icons.rounded.GridView
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.SkipNext
import androidx.compose.material.icons.rounded.SkipPrevious
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material.icons.rounded.StarBorder
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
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
import app.floodedstream.LiveActions
import app.floodedstream.LiveState
import app.floodedstream.ui.ChannelLogo
import app.floodedstream.ui.LiveBadge
import app.floodedstream.ui.PlayerSurface
import app.floodedstream.ui.ProgressLine
import app.floodedstream.ui.Type
import app.floodedstream.ui.clock
import app.floodedstream.ui.rememberLivePlayer
import kotlinx.coroutines.delay
import java.time.Instant

/** Full-screen landscape player with controls that fade in on tap and out after a few seconds. */
@Composable
fun PlayerScreen(state: LiveState, now: Instant, actions: LiveActions, controlsInitiallyVisible: Boolean = true) {
    val playing = state.playing ?: return
    val channel = playing.channel
    val player = rememberLivePlayer(channel.streamUrls, live = true)
    var controls by remember { mutableStateOf(controlsInitiallyVisible) }
    var interactions by remember { mutableIntStateOf(0) }
    val activity = LocalActivity.current

    DisposableEffect(Unit) {
        val previous = activity?.requestedOrientation
        activity?.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
        onDispose { activity?.requestedOrientation = previous ?: ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED }
    }
    BackHandler { actions.stopPlaying() }
    LaunchedEffect(controls, interactions, player.isPlaying) {
        if (controls && player.isPlaying) {
            delay(4_000)
            controls = false
        }
    }
    LaunchedEffect(playing.index) { controls = true }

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
                Text("Can't play this channel", style = Type.Headline, color = Color.White)
                Text("The stream didn't respond ($it).", style = Type.Subhead, color = Color.White.copy(alpha = 0.7f))
            }
        }

        AnimatedVisibility(controls, enter = fadeIn(), exit = fadeOut(), modifier = Modifier.fillMaxSize()) {
            val programme = state.epg.now(channel, now)
            val next = state.epg.next(channel, now)
            val favorite = channel.isIn(state.favorites)
            Box(Modifier.fillMaxSize()) {
                Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0f to Color(0xB3000000), 0.3f to Color.Transparent, 0.6f to Color.Transparent, 1f to Color(0xD9000000))))
                Column(Modifier.fillMaxSize().safeDrawingPadding().padding(horizontal = 20.dp, vertical = 12.dp)) {
                    // Top: close, channel, favorite
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        GlassButton(Icons.Rounded.KeyboardArrowDown, "Close", 40.dp) { actions.stopPlaying() }
                        Spacer(Modifier.width(14.dp))
                        ChannelLogo(channel, 40.dp)
                        Spacer(Modifier.width(12.dp))
                        Column(Modifier.weight(1f)) {
                            Text(channel.name, style = Type.Headline, color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text("${playing.index + 1} of ${playing.channels.size}", style = Type.Footnote, color = Color.White.copy(alpha = 0.7f))
                        }
                        GlassButton(Icons.Rounded.GridView, "Multiview: up to four channels at once", 40.dp) { actions.startMultiview() }
                        Spacer(Modifier.width(10.dp))
                        GlassButton(if (favorite) Icons.Rounded.Star else Icons.Rounded.StarBorder, "Favorite", 40.dp,
                            tint = if (favorite) app.floodedstream.ui.Brand.Star else Color.White) { touch { actions.toggleFavorite(channel) } }
                    }
                    Spacer(Modifier.weight(1f))
                    // Middle: previous / play-pause / next
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(36.dp, Alignment.CenterHorizontally), verticalAlignment = Alignment.CenterVertically) {
                        GlassButton(Icons.Rounded.SkipPrevious, "Previous channel", 52.dp) { touch { actions.step(-1) } }
                        GlassButton(if (player.isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, "Play or pause", 72.dp) { touch { player.togglePause() } }
                        GlassButton(Icons.Rounded.SkipNext, "Next channel", 52.dp) { touch { actions.step(1) } }
                    }
                    Spacer(Modifier.weight(1f))
                    // Bottom: programme and progress
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        LiveBadge()
                        Spacer(Modifier.width(10.dp))
                        Text(programme?.title ?: channel.name, style = Type.Title3, color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                        if (next != null) Text("Next  ${next.start.clock()}  ${next.title}", style = Type.Footnote, color = Color.White.copy(alpha = 0.7f), maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(0.6f, fill = false))
                    }
                    programme?.extra?.let { Text(it, style = Type.Footnote, color = Color.White.copy(alpha = 0.8f), maxLines = 1, overflow = TextOverflow.Ellipsis) }
                    if (programme != null) {
                        Spacer(Modifier.height(10.dp))
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(programme.start.clock(), style = Type.Caption, color = Color.White.copy(alpha = 0.8f))
                            ProgressLine(programme.progressAt(now), Modifier.weight(1f).padding(horizontal = 10.dp), color = Color.White, track = Color.White.copy(alpha = 0.25f), height = 4.dp)
                            Text(programme.stop.clock(), style = Type.Caption, color = Color.White.copy(alpha = 0.8f))
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun GlassButton(icon: ImageVector, description: String, size: Dp, tint: Color = Color.White, onClick: () -> Unit) {
    Box(
        Modifier.size(size).clip(CircleShape).background(Color.White.copy(alpha = 0.16f)).clickable(onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Icon(icon, description, tint = tint, modifier = Modifier.size(size * 0.55f))
    }
}
