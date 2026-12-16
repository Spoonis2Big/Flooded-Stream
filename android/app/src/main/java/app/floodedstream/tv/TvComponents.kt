package app.floodedstream.tv

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Border
import androidx.tv.material3.ClickableSurfaceDefaults
import androidx.tv.material3.LocalContentColor
import androidx.tv.material3.Surface
import androidx.tv.material3.Text
import app.floodedstream.core.Channel
import app.floodedstream.core.EpgIndex
import app.floodedstream.core.VodItem
import app.floodedstream.data.WatchProgress
import app.floodedstream.ui.Brand
import app.floodedstream.ui.LogoArea
import app.floodedstream.ui.PosterImage
import app.floodedstream.ui.ProgressLine
import app.floodedstream.ui.RatingBadge
import app.floodedstream.ui.Type
import java.time.Instant

/** Overscan-safe margins for TV screens. */
val TvSide = 48.dp
val TvTop = 24.dp

/** A focusable card: a white ring and a slight zoom when focused (the 10-foot focus treatment). */
@Composable
fun FocusCard(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    shape: Shape = RoundedCornerShape(14.dp),
    onFocus: (() -> Unit)? = null,
    onLongClick: (() -> Unit)? = null,
    focusedScale: Float = 1.06f,
    content: @Composable BoxScope.() -> Unit,
) {
    Surface(
        onClick = onClick,
        onLongClick = onLongClick,
        modifier = modifier.onFocusChanged { if (it.isFocused) onFocus?.invoke() },
        shape = ClickableSurfaceDefaults.shape(shape),
        colors = ClickableSurfaceDefaults.colors(containerColor = Brand.Cell, focusedContainerColor = Brand.Cell, pressedContainerColor = Brand.Raised),
        scale = ClickableSurfaceDefaults.scale(focusedScale = focusedScale),
        border = ClickableSurfaceDefaults.border(
            border = Border(BorderStroke(1.dp, Brand.GlassStroke), shape = shape),
            focusedBorder = Border(BorderStroke(3.dp, Color.White), inset = (-4).dp, shape = shape),
        ),
        glow = ClickableSurfaceDefaults.glow(),
        content = content,
    )
}

/** A row, pill or button that turns white with dark text when focused. */
@Composable
fun FocusPill(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    selected: Boolean = false,
    shape: Shape = CircleShape,
    idle: Color = Color.Transparent,
    onFocus: (() -> Unit)? = null,
    onLongClick: (() -> Unit)? = null,
    focusedScale: Float = 1.03f,
    content: @Composable BoxScope.() -> Unit,
) {
    Surface(
        onClick = onClick,
        onLongClick = onLongClick,
        modifier = modifier.onFocusChanged { if (it.isFocused) onFocus?.invoke() },
        shape = ClickableSurfaceDefaults.shape(shape),
        colors = ClickableSurfaceDefaults.colors(
            containerColor = if (selected) Brand.Raised else idle,
            contentColor = if (selected) Brand.Accent else Color.White,
            focusedContainerColor = Color.White,
            focusedContentColor = Color.Black,
            pressedContainerColor = Color(0xFFDDDDDD),
            pressedContentColor = Color.Black,
        ),
        scale = ClickableSurfaceDefaults.scale(focusedScale = focusedScale),
        content = content,
    )
}

/** Grey section title, as on the phone. */
@Composable
fun TvSectionTitle(text: String, modifier: Modifier = Modifier) {
    Text(text, style = Type.Title3, color = Brand.SectionGrey, modifier = modifier.padding(start = TvSide, top = 18.dp, bottom = 10.dp))
}

/** A horizontally scrolling row of cards; the padding leaves room for the focus zoom. */
@Composable
fun TvRow(content: LazyListScope.() -> Unit) {
    LazyRow(contentPadding = PaddingValues(horizontal = TvSide, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(16.dp), content = content)
}

@Composable
fun TvPosterCard(item: VodItem, width: Dp, onClick: () -> Unit, onFocus: () -> Unit, onLongClick: (() -> Unit)? = null) {
    Column(Modifier.width(width)) {
        FocusCard(onClick, Modifier.fillMaxWidth().aspectRatio(2f / 3f), onFocus = onFocus, onLongClick = onLongClick) {
            PosterImage(item.posterUrl, item.name, Modifier.fillMaxSize())
            RatingBadge(item.rating)
        }
        Spacer(Modifier.height(8.dp))
        Text(item.name, style = Type.Footnote.copy(fontSize = 14.sp), color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
        item.year?.let { Text(it.toString(), style = Type.Caption, color = Brand.SectionGrey) }
    }
}

/** 16:9 card with a progress bar and a two-line caption under it. */
@Composable
fun TvWideCard(title: String, caption: String?, progress: Float?, width: Dp, onClick: () -> Unit, onFocus: () -> Unit, onLongClick: (() -> Unit)? = null, artwork: @Composable BoxScope.() -> Unit) {
    Column(Modifier.width(width)) {
        FocusCard(onClick, Modifier.fillMaxWidth().aspectRatio(16f / 9f), onFocus = onFocus, onLongClick = onLongClick) {
            artwork()
            if (progress != null) {
                ProgressLine(progress, Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(10.dp), color = Color.White, track = Color.White.copy(alpha = 0.3f), height = 4.dp)
            }
        }
        Spacer(Modifier.height(8.dp))
        Text(title, style = Type.Footnote.copy(fontSize = 14.sp), color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
        if (caption != null) Text(caption.uppercase(), style = Type.Caption, color = Brand.SectionGrey, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
fun TvChannelCard(channel: Channel, epg: EpgIndex, now: Instant, width: Dp, onClick: () -> Unit, onFocus: () -> Unit, onLongClick: (() -> Unit)? = null) {
    val programme = epg.now(channel, now)
    TvWideCard(programme?.title ?: channel.name, channel.name, programme?.progressAt(now), width, onClick, onFocus, onLongClick) {
        LogoArea(channel, Modifier.matchParentSize(), initialsSize = 26.sp, padding = 22.dp)
        LiveTag(Modifier.align(Alignment.TopStart).padding(8.dp))
    }
}

@Composable
fun TvProgressCard(p: WatchProgress, width: Dp, onClick: () -> Unit, onFocus: () -> Unit) {
    TvWideCard(p.title, p.subtitle, p.fraction, width, onClick, onFocus) {
        PosterImage(p.posterUrl, p.title, Modifier.matchParentSize(), alignment = Alignment.TopCenter)
        Box(Modifier.matchParentSize().background(Brush.verticalGradient(0.5f to Color.Transparent, 1f to Color(0xAA000000))))
    }
}

@Composable
fun LiveTag(modifier: Modifier = Modifier) {
    Text(
        "LIVE", style = Type.Caption2, color = Color.White,
        modifier = modifier.clip(RoundedCornerShape(5.dp)).background(Brand.Live).padding(horizontal = 6.dp, vertical = 2.dp),
    )
}

/** Capsule button with an icon (Play, Resume, My list). */
@Composable
fun TvButton(text: String, icon: ImageVector?, onClick: () -> Unit, modifier: Modifier = Modifier, primary: Boolean = false, onFocus: (() -> Unit)? = null) {
    FocusPill(onClick, modifier, idle = if (primary) Color.White.copy(alpha = 0.9f) else Brand.Glass, onFocus = onFocus, focusedScale = 1.05f) {
        Row(Modifier.padding(horizontal = 22.dp, vertical = 11.dp), verticalAlignment = Alignment.CenterVertically) {
            val tint = if (primary) Color.Black else LocalContentColor.current
            if (icon != null) {
                Icon(icon, null, tint = tint, modifier = Modifier.size(20.dp))
                Spacer(Modifier.width(8.dp))
            }
            Text(text, style = Type.Callout.copy(fontWeight = FontWeight.SemiBold), color = tint)
        }
    }
}

/** A glass panel (settings, messages). */
fun Modifier.tvPanel(shape: Shape = RoundedCornerShape(24.dp)): Modifier =
    this.clip(shape).background(Brand.Cell).border(1.dp, Brand.GlassStroke, shape)
