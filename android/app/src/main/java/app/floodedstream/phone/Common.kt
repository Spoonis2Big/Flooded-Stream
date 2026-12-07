package app.floodedstream.phone

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.floodedstream.core.Channel
import app.floodedstream.core.EpgIndex
import app.floodedstream.data.WatchProgress
import app.floodedstream.ui.Brand
import app.floodedstream.ui.ContinueCard
import app.floodedstream.ui.GlassButtonGroup
import app.floodedstream.ui.LogoArea
import app.floodedstream.ui.PosterImage
import app.floodedstream.ui.TextButtonLike
import app.floodedstream.ui.Type
import java.time.Instant
import java.util.Locale
import androidx.compose.ui.unit.sp

/** Settings and search, sharing one capsule: the top-right of every main screen. */
@Composable
fun HeaderButtons(ctx: PhoneContext) {
    GlassButtonGroup(
        listOf(
            Triple(Icons.Rounded.Settings, "Settings") { ctx.push(Route.Settings) },
            Triple(Icons.Rounded.Search, "Search") { ctx.push(Route.Search()) },
        ),
    )
}

/** A horizontally scrolling row of cards, inset like the section titles. */
@Composable
fun CardRow(spacing: Dp = 12.dp, content: LazyListScope.() -> Unit) {
    LazyRow(
        contentPadding = PaddingValues(horizontal = 18.dp),
        horizontalArrangement = Arrangement.spacedBy(spacing),
        content = content,
    )
}

/** Continue-watching card for a live channel: logo artwork, the programme on now. */
@Composable
fun LiveContinueCard(channel: Channel, epg: EpgIndex, now: Instant, width: Dp, onClick: () -> Unit) {
    val programme = epg.now(channel, now)
    ContinueCard(
        title = programme?.title ?: channel.name,
        caption = channel.name.uppercase(),
        progress = programme?.progressAt(now) ?: 0f,
        width = width,
        onClick = onClick,
    ) {
        LogoArea(channel, Modifier.matchParentSize(), initialsSize = 30.sp, padding = 26.dp)
        Text(
            "LIVE", style = Type.Caption2, color = Color.White,
            modifier = Modifier.align(Alignment.TopStart).padding(10.dp).clip(RoundedCornerShape(6.dp)).background(Brand.Live).padding(horizontal = 6.dp, vertical = 2.dp),
        )
    }
}

/** Continue-watching card for a movie or episode, resuming where it stopped. */
@Composable
fun VodContinueCard(p: WatchProgress, width: Dp, onClick: () -> Unit) {
    ContinueCard(
        title = p.title,
        caption = listOfNotNull(p.subtitle, remainingText(p)).joinToString("  ·  ").uppercase().ifEmpty { null },
        progress = p.fraction,
        width = width,
        onClick = onClick,
    ) {
        PosterImage(p.posterUrl, p.title, Modifier.matchParentSize(), alignment = Alignment.TopCenter)
        Box(Modifier.matchParentSize().background(Brush.verticalGradient(0.55f to Color.Transparent, 1f to Color(0xAA000000))))
    }
}

fun remainingText(p: WatchProgress): String? {
    if (p.durationMs <= 0) return null
    val minutes = ((p.durationMs - p.positionMs) / 60_000).coerceAtLeast(1)
    return if (minutes >= 60) "${minutes / 60}h ${minutes % 60}m left" else "${minutes}m left"
}

/** 1:02:03 / 4:05 */
fun formatTime(ms: Long): String {
    val total = (ms / 1000).coerceAtLeast(0)
    val h = total / 3600
    val m = (total % 3600) / 60
    val s = total % 60
    return if (h > 0) String.format(Locale.ROOT, "%d:%02d:%02d", h, m, s) else String.format(Locale.ROOT, "%d:%02d", m, s)
}

@Composable
fun LoadingBox(modifier: Modifier = Modifier) {
    Box(modifier.fillMaxWidth().height(220.dp), contentAlignment = Alignment.Center) {
        CircularProgressIndicator(color = Brand.Secondary)
    }
}

/** A problem with an optional fix ("Try again", "Settings"). */
@Composable
fun MessageCard(title: String, message: String?, modifier: Modifier = Modifier, actions: List<Pair<String, () -> Unit>> = emptyList()) {
    Column(
        modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 12.dp).clip(RoundedCornerShape(18.dp)).background(Brand.Cell).padding(20.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(title, style = Type.Headline, color = Color.White, textAlign = TextAlign.Center)
        if (message != null) {
            Spacer(Modifier.height(6.dp))
            Text(message, style = Type.Subhead, color = Brand.Secondary, textAlign = TextAlign.Center)
        }
        if (actions.isNotEmpty()) {
            Spacer(Modifier.height(10.dp))
            androidx.compose.foundation.layout.Row(horizontalArrangement = Arrangement.spacedBy(18.dp)) {
                actions.forEach { (label, onClick) -> TextButtonLike(label, onClick) }
            }
        }
    }
}

@Composable
fun EmptyMessage(text: String, modifier: Modifier = Modifier) {
    Box(modifier.fillMaxSize().padding(32.dp), contentAlignment = Alignment.Center) {
        Text(text, style = Type.Body, color = Brand.Secondary, textAlign = TextAlign.Center)
    }
}

/** Space under the content so the last row clears the floating tab bar. */
val BottomSpace = 120.dp
