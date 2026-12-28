package app.floodedstream.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.VolumeUp
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.key
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.floodedstream.Multiview
import app.floodedstream.core.Channel
import app.floodedstream.core.EpgIndex
import java.time.Instant

/**
 * Places the multiview slots: a 2×2 grid, or [expanded] filling the screen while the other slots shrink to nothing.
 * Every slot stays in the composition either way, so its player keeps running (muted) and comes back instantly.
 */
@Composable
fun MultiviewLayout(expanded: Int?, modifier: Modifier = Modifier, gap: Dp = 2.dp, slot: @Composable (index: Int, modifier: Modifier) -> Unit) {
    BoxWithConstraints(modifier) {
        val w = (maxWidth - gap) / 2
        val h = (maxHeight - gap) / 2
        for (i in 0 until Multiview.SLOTS) key(i) {
            val m = when (expanded) {
                null -> Modifier.offset(x = if (i % 2 == 1) w + gap else 0.dp, y = if (i / 2 == 1) h + gap else 0.dp).size(w, h)
                i -> Modifier.fillMaxSize()
                else -> Modifier.size(0.dp)
            }
            slot(i, m)
        }
    }
}

/** A tile's video: a small-buffer player, heard only when [heard]. */
@Composable
fun TileVideo(channel: Channel, heard: Boolean, modifier: Modifier = Modifier) {
    val player = rememberLivePlayer(channel.streamUrls, live = true, compact = true)
    SideEffect { player.setMuted(!heard) }
    Box(modifier.background(Color.Black)) {
        PlayerSurface(player, Modifier.fillMaxSize())
        if (player.isBuffering && player.failure == null) {
            CircularProgressIndicator(Modifier.align(Alignment.Center).size(28.dp), color = Color.White, strokeWidth = 3.dp)
        }
        player.failure?.let {
            Text(
                "Can't play this channel\n($it)", style = Type.Footnote, color = Color.White, textAlign = TextAlign.Center,
                modifier = Modifier.align(Alignment.Center).padding(12.dp).clip(RoundedCornerShape(10.dp)).background(Color(0xCC1C1C1E)).padding(10.dp),
            )
        }
    }
}

/** The ring round the tile being heard (and, on TV, focused). */
fun Modifier.tileRing(on: Boolean, width: Dp = 2.dp): Modifier =
    if (on) border(width, Color.White) else this

/** Channel name, what's on, and a speaker on the tile being heard. */
@Composable
fun BoxScope.TileLabel(channel: Channel, epg: EpgIndex, now: Instant, heard: Boolean, large: Boolean = false) {
    val programme = epg.now(channel, now)
    Row(
        Modifier.align(Alignment.BottomStart).padding(if (large) 12.dp else 6.dp).widthIn(max = if (large) 420.dp else 260.dp)
            .clip(RoundedCornerShape(8.dp)).background(Color(0xB3000000)).padding(horizontal = 8.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        if (heard) Icon(Icons.AutoMirrored.Rounded.VolumeUp, "Sound on", tint = Color.White, modifier = Modifier.size(if (large) 20.dp else 16.dp))
        Column {
            Text(channel.name, style = if (large) Type.Headline else Type.Caption, color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (programme != null) {
                Text(programme.title, style = if (large) Type.Footnote else Type.Caption2, color = Color.White.copy(alpha = 0.7f), maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
    }
}

/** An empty slot. */
@Composable
fun EmptyTile(modifier: Modifier = Modifier, large: Boolean = false) {
    Box(modifier.background(Brand.Cell), contentAlignment = Alignment.Center) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Icon(Icons.Rounded.Add, null, tint = Brand.Secondary, modifier = Modifier.size(if (large) 44.dp else 32.dp))
            Text("Add channel", style = if (large) Type.Headline else Type.Subhead, color = Brand.Secondary)
        }
    }
}
