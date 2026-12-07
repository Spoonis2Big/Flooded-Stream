package app.floodedstream.ui

import androidx.annotation.OptIn
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalInspectionMode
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

/** Playback state the overlays draw from. */
@Stable
class LivePlayerState internal constructor(internal val player: ExoPlayer?) {
    var isPlaying by mutableStateOf(true)
        internal set
    var isBuffering by mutableStateOf(true)
        internal set
    /** Set once reconnecting has given up. */
    var failure by mutableStateOf<String?>(null)
        internal set

    /** Movies and episodes only: position and length, refreshed twice a second while on screen. */
    var positionMs by mutableLongStateOf(0L)
        internal set
    var durationMs by mutableLongStateOf(0L)
        internal set
    var ended by mutableStateOf(false)
        internal set

    fun togglePause() {
        val p = player ?: return
        if (p.isPlaying) p.pause() else p.play()
    }

    fun seekTo(ms: Long) {
        val p = player ?: return
        val target = if (durationMs > 0) ms.coerceIn(0, durationMs) else ms.coerceAtLeast(0)
        p.seekTo(target)
        positionMs = target
    }

    fun seekBy(deltaMs: Long) = seekTo(positionMs + deltaMs)
}

/**
 * Media3 / ExoPlayer for [url]: HLS (.m3u8) and the continuous MPEG-TS streams Xtream panels send by default.
 * Reconnects up to 3 times when a live stream drops. In previews and screenshot tests no player is created.
 */
@OptIn(UnstableApi::class)
@Composable
fun rememberLivePlayer(url: String, startMs: Long = 0): LivePlayerState {
    if (LocalInspectionMode.current) return remember { LivePlayerState(null).apply { isBuffering = false } }

    val context = LocalContext.current
    val state = remember {
        val http = DefaultHttpDataSource.Factory()
            .setUserAgent("FloodedStream/1.0")
            .setAllowCrossProtocolRedirects(true) // providers often redirect http -> https or the reverse
            .setConnectTimeoutMs(15_000)
            .setReadTimeoutMs(30_000)
        val player = ExoPlayer.Builder(context)
            .setMediaSourceFactory(DefaultMediaSourceFactory(DefaultDataSource.Factory(context, http)))
            .build()
            .apply { playWhenReady = true }
        LivePlayerState(player)
    }
    val player = state.player!!
    var errorCount by remember { mutableIntStateOf(0) }
    var retries by remember(url) { mutableIntStateOf(0) }

    DisposableEffect(player) {
        val listener = object : Player.Listener {
            override fun onPlayerError(e: PlaybackException) {
                errorCount++
                if (retries >= 3) state.failure = e.errorCodeName
            }

            override fun onPlaybackStateChanged(playbackState: Int) {
                state.isBuffering = playbackState == Player.STATE_BUFFERING
                if (playbackState == Player.STATE_READY) state.failure = null
                state.ended = playbackState == Player.STATE_ENDED
            }

            override fun onIsPlayingChanged(isPlaying: Boolean) {
                state.isPlaying = isPlaying
            }
        }
        player.addListener(listener)
        onDispose {
            player.removeListener(listener)
            player.release()
        }
    }

    LaunchedEffect(url) {
        state.failure = null
        state.ended = false
        player.setMediaItem(MediaItem.fromUri(url), startMs)
        player.prepare()
        player.play()
        while (true) {
            state.positionMs = player.currentPosition
            state.durationMs = player.duration.takeIf { it > 0 } ?: 0
            delay(500)
        }
    }

    LaunchedEffect(errorCount) {
        if (errorCount > 0 && retries < 3) {
            delay(2_000)
            retries++
            player.prepare()
        }
    }
    return state
}

/** The video itself, without any controls: the overlays are drawn in Compose. */
@OptIn(UnstableApi::class)
@Composable
fun PlayerSurface(state: LivePlayerState, modifier: Modifier = Modifier) {
    val player = state.player ?: return
    AndroidView(
        factory = {
            PlayerView(it).apply {
                useController = false
                keepScreenOn = true
                setShowBuffering(PlayerView.SHOW_BUFFERING_NEVER)
                setShutterBackgroundColor(android.graphics.Color.BLACK)
            }
        },
        update = { it.player = player },
        modifier = modifier,
    )
}
