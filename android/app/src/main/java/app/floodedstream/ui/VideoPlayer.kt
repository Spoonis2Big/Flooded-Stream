package app.floodedstream.ui

import androidx.annotation.OptIn
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.ui.PlayerView
import kotlinx.coroutines.delay

/**
 * Media3 / ExoPlayer: plays HLS (.m3u8) and the continuous MPEG-TS streams Xtream panels send by default,
 * which Roku can't. Reconnects up to 3 times when a live stream drops.
 */
@OptIn(UnstableApi::class)
@Composable
fun VideoPlayer(url: String, showControls: Boolean, modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val player = remember {
        val http = DefaultHttpDataSource.Factory()
            .setUserAgent("FloodedStream/1.0")
            .setAllowCrossProtocolRedirects(true) // providers often redirect http -> https or the reverse
            .setConnectTimeoutMs(15_000)
            .setReadTimeoutMs(30_000)
        ExoPlayer.Builder(context)
            .setMediaSourceFactory(DefaultMediaSourceFactory(DefaultDataSource.Factory(context, http)))
            .build()
            .apply { playWhenReady = true }
    }
    var error by remember { mutableStateOf<String?>(null) }
    var errorCount by remember { mutableIntStateOf(0) } // keys the reconnect effect, so a repeated error retries again
    var retries by remember(url) { mutableIntStateOf(0) }

    DisposableEffect(player) {
        val listener = object : Player.Listener {
            override fun onPlayerError(e: PlaybackException) {
                error = e.errorCodeName
                errorCount++
            }

            override fun onPlaybackStateChanged(state: Int) {
                if (state == Player.STATE_READY) error = null
            }
        }
        player.addListener(listener)
        onDispose {
            player.removeListener(listener)
            player.release()
        }
    }

    LaunchedEffect(url) {
        error = null
        player.setMediaItem(MediaItem.fromUri(url))
        player.prepare()
    }

    LaunchedEffect(errorCount) {
        if (error != null && retries < 3) {
            delay(2_000)
            retries++
            player.prepare()
        }
    }

    Box(modifier.background(Color.Black)) {
        AndroidView(
            factory = { PlayerView(it).apply { keepScreenOn = true } },
            update = {
                it.player = player
                it.useController = showControls
                it.setShowBuffering(PlayerView.SHOW_BUFFERING_ALWAYS)
            },
            modifier = Modifier.matchParentSize(),
        )
        if (error != null && retries >= 3) {
            Text(
                "This channel can't be played right now ($error).",
                color = Color.White,
                style = MaterialTheme.typography.titleMedium,
                modifier = Modifier.align(Alignment.Center).background(Color(0xCC000000)).padding(16.dp),
            )
        }
    }
}
