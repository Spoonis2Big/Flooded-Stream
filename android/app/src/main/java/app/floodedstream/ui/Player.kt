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
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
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

    /** Multiview: only the tile being listened to has sound. */
    fun setMuted(muted: Boolean) {
        player?.volume = if (muted) 0f else 1f
    }
}

/**
 * Media3 / ExoPlayer for [urls]: HLS (.m3u8) and the continuous MPEG-TS streams Xtream panels send by default.
 * [urls] are versions of the same channel, movie or episode, the preferred one first: when one fails before it
 * ever plays, the next is tried. A stream that drops after playing is reconnected up to 3 times in a row; the count
 * starts over once it has played for 10 seconds.
 * [live] streams aren't meant to end: one that does was closed by the server, and is reconnected too.
 * In previews and screenshot tests no player is created.
 *
 * [compact] is for multiview tiles: a few seconds of buffer instead of up to 50, so four players fit in memory.
 * When the device's hardware decoders are all in use (TV sticks often have one or two), the next decoder is tried,
 * down to Android's software ones, rather than failing.
 */
@OptIn(UnstableApi::class)
@Composable
fun rememberLivePlayer(urls: List<String>, live: Boolean, startMs: Long = 0, compact: Boolean = false): LivePlayerState {
    if (LocalInspectionMode.current) return remember { LivePlayerState(null).apply { isBuffering = false } }

    val context = LocalContext.current
    val state = remember {
        val http = DefaultHttpDataSource.Factory()
            .setUserAgent("FloodedStream/1.0")
            .setAllowCrossProtocolRedirects(true) // providers often redirect http -> https or the reverse
            .setConnectTimeoutMs(15_000)
            .setReadTimeoutMs(30_000)
        val renderers = DefaultRenderersFactory(context).setEnableDecoderFallback(true)
        val player = ExoPlayer.Builder(context, renderers)
            .setMediaSourceFactory(DefaultMediaSourceFactory(DefaultDataSource.Factory(context, http)))
            .apply {
                if (compact) setLoadControl(
                    DefaultLoadControl.Builder()
                        .setBufferDurationsMs(5_000, 15_000, 1_500, 3_000)
                        .setTargetBufferBytes(16 * 1024 * 1024)
                        .build(),
                )
            }
            .build()
            .apply { playWhenReady = true }
        LivePlayerState(player)
    }
    val player = state.player!!
    var version by remember(urls) { mutableIntStateOf(0) }
    val url = urls.getOrElse(version) { urls.firstOrNull().orEmpty() }
    var errorCount by remember { mutableIntStateOf(0) }
    // Read by the player listener, so reset by hand below rather than re-created per stream.
    var retries by remember { mutableIntStateOf(0) }
    var played by remember { mutableStateOf(false) }

    DisposableEffect(player, urls) {
        val listener = object : Player.Listener {
            override fun onPlayerError(e: PlaybackException) = stopped(e.errorCodeName)

            private fun stopped(reason: String) {
                if (!played && version < urls.lastIndex) {
                    version++ // this version never played: try the next one
                    return
                }
                if (retries >= MAX_RETRIES) {
                    state.isBuffering = false
                    state.failure = reason
                } else {
                    state.isBuffering = true // reconnecting
                    errorCount++
                }
            }

            override fun onPlaybackStateChanged(playbackState: Int) {
                // Idle comes right after an error, which has already said whether a reconnect is under way.
                if (playbackState != Player.STATE_IDLE) state.isBuffering = playbackState == Player.STATE_BUFFERING
                if (playbackState == Player.STATE_READY) {
                    state.failure = null
                    played = true
                }
                if (live && playbackState == Player.STATE_ENDED) stopped("the stream ended")
                else state.ended = playbackState == Player.STATE_ENDED
            }

            override fun onIsPlayingChanged(isPlaying: Boolean) {
                state.isPlaying = isPlaying
            }
        }
        player.addListener(listener)
        onDispose { player.removeListener(listener) }
    }
    DisposableEffect(player) { onDispose { player.release() } }

    LaunchedEffect(url) {
        errorCount = 0 // drops a reconnect still waiting for the stream before this one
        retries = 0
        played = false
        state.failure = null
        state.ended = false
        player.setMediaItem(MediaItem.fromUri(url), startMs)
        player.prepare()
        player.play()
        var steadyMs = 0L
        while (true) {
            steadyMs = if (player.isPlaying) steadyMs + POLL_MS else 0
            if (steadyMs >= STEADY_MS) retries = 0
            state.positionMs = player.currentPosition
            state.durationMs = player.duration.takeIf { it > 0 } ?: 0
            delay(POLL_MS)
        }
    }

    LaunchedEffect(errorCount) {
        if (errorCount > 0) {
            delay(2_000)
            retries++
            // Live: from the start of a new connection. A movie carries on from where it was.
            if (live) player.setMediaItem(MediaItem.fromUri(url))
            player.prepare()
        }
    }
    return state
}

private const val MAX_RETRIES = 3
private const val POLL_MS = 500L

/** Playing this long means a reconnect worked. */
private const val STEADY_MS = 10_000L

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
