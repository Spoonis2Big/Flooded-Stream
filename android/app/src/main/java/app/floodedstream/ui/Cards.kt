package app.floodedstream.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.isSpecified
import androidx.compose.ui.unit.sp
import app.floodedstream.core.Channel
import app.floodedstream.core.EpgIndex
import app.floodedstream.core.VodItem
import coil3.compose.AsyncImage
import java.time.Instant
import java.util.Locale

/**
 * Poster artwork (2:3 or any shape set by [modifier]). Without artwork, or until it loads,
 * a gradient with the title stands in, so rows never show blank boxes.
 */
@Composable
fun PosterImage(url: String?, title: String, modifier: Modifier, alignment: Alignment = Alignment.Center, showTitle: Boolean = true) {
    val (top, bottom) = remember(title) { tileColors(title) }
    var loaded by remember(url) { mutableStateOf(false) }
    Box(modifier.background(Brush.linearGradient(listOf(top, bottom)))) {
        if (!loaded && showTitle) {
            Text(
                title, color = Color.White.copy(alpha = 0.9f), textAlign = TextAlign.Center,
                style = Type.Headline.copy(fontWeight = FontWeight.Bold), maxLines = 4, overflow = TextOverflow.Ellipsis,
                modifier = Modifier.align(Alignment.Center).padding(14.dp),
            )
        }
        if (url != null) {
            AsyncImage(url, null, contentScale = ContentScale.Crop, alignment = alignment, onSuccess = { loaded = true }, modifier = Modifier.matchParentSize())
        }
    }
}

/** Small dark rating badge in a poster's corner. */
@Composable
fun BoxScope.RatingBadge(rating: Double?) {
    if (rating == null || rating <= 0) return
    Text(
        String.format(Locale.ROOT, "%.1f", rating),
        style = Type.Subhead.copy(fontWeight = FontWeight.Medium), color = Color.White,
        modifier = Modifier.align(Alignment.TopEnd).padding(8.dp).clip(RoundedCornerShape(9.dp)).background(Color(0x99000000)).padding(horizontal = 7.dp, vertical = 2.dp),
    )
}

/** Poster, title (two lines) and a grey upper-case caption: the movie / series row item. */
@Composable
fun PosterCard(item: VodItem, caption: String?, width: Dp, onClick: () -> Unit, modifier: Modifier = Modifier) {
    Column(modifier.then(if (width.isSpecified) Modifier.width(width) else Modifier.fillMaxWidth()).clickable(interactionSource = null, indication = null, onClick = onClick)) {
        Box(Modifier.fillMaxWidth().aspectRatio(2f / 3f).clip(RoundedCornerShape(14.dp)).border(0.5.dp, Brand.GlassStroke, RoundedCornerShape(14.dp))) {
            PosterImage(item.posterUrl, item.name, Modifier.fillMaxSize())
            RatingBadge(item.rating)
        }
        Spacer(Modifier.height(8.dp))
        Text(item.name, style = Type.Body, color = Color.White, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(horizontal = 4.dp))
        if (caption != null) {
            Text(caption.uppercase(), style = Type.Subhead, color = Brand.SectionGrey, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(horizontal = 4.dp))
        }
    }
}

/** Wide 16:9 Continue Watching card: artwork with a progress bar inside, title and caption under it. */
@Composable
fun ContinueCard(title: String, caption: String?, progress: Float, width: Dp, onClick: () -> Unit, artwork: @Composable BoxScope.() -> Unit) {
    Column(Modifier.width(width).clickable(interactionSource = null, indication = null, onClick = onClick)) {
        Box(Modifier.fillMaxWidth().aspectRatio(16f / 9f).clip(RoundedCornerShape(16.dp)).border(0.5.dp, Brand.GlassStroke, RoundedCornerShape(16.dp))) {
            artwork()
            ProgressLine(progress, Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(horizontal = 12.dp, vertical = 12.dp),
                color = Color.White, track = Color.White.copy(alpha = 0.3f), height = 5.dp)
        }
        Spacer(Modifier.height(8.dp))
        Text(title, style = Type.Body, color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(horizontal = 12.dp))
        if (caption != null) Text(caption, style = Type.Subhead, color = Brand.SectionGrey, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(horizontal = 12.dp))
    }
}

/** Favorite channel: logo on top with the programme's progress, programme and channel in a dark footer. */
@Composable
fun FavoriteChannelCard(channel: Channel, epg: EpgIndex, now: Instant, width: Dp, onClick: () -> Unit) {
    val programme = epg.now(channel, now)
    Column(Modifier.width(width).clip(RoundedCornerShape(14.dp)).background(Brand.Cell).border(0.5.dp, Brand.GlassStroke, RoundedCornerShape(14.dp)).clickable(onClick = onClick)) {
        Box(Modifier.fillMaxWidth().height(width * 0.4f)) {
            LogoArea(channel, Modifier.matchParentSize(), initialsSize = 26.sp, padding = 14.dp)
            if (programme != null) {
                ProgressLine(programme.progressAt(now), Modifier.align(Alignment.BottomCenter).fillMaxWidth(), color = Color.White, track = Color(0x33000000), height = 4.dp)
            }
        }
        Column(Modifier.padding(horizontal = 12.dp, vertical = 10.dp)) {
            Text(programme?.title ?: channel.name, style = Type.Body.copy(fontWeight = FontWeight.Medium), color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(channel.name.uppercase(), style = Type.Subhead, color = Brand.SectionGrey, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}

/** Dark guide-block colours for a channel (UHF-style rows are tinted per channel). */
fun guideColors(channel: Channel): Pair<Color, Color> {
    val hue = (kotlin.math.abs(channel.name.hashCode()) % 360).toFloat()
    return Color.hsv(hue, 0.42f, 0.30f) to Color.hsv(hue, 0.36f, 0.22f)
}

/**
 * Compact guide row for previews: logo tile, the programme on now (the part already aired is lighter),
 * then what's next. The full, scrollable guide is GuideScreen.
 */
@Composable
fun GuidePreviewRow(channel: Channel, epg: EpgIndex, now: Instant, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val current = epg.now(channel, now)
    val next = epg.next(channel, now)
    val (nowColor, nextColor) = guideColors(channel)
    Row(modifier.fillMaxWidth().height(58.dp).clickable(interactionSource = null, indication = null, onClick = onClick), horizontalArrangement = Arrangement.spacedBy(5.dp)) {
        Row(Modifier.weight(1.35f).fillMaxHeight().clip(RoundedCornerShape(14.dp)).background(nowColor)) {
            LogoArea(channel, Modifier.width(96.dp).fillMaxHeight().clip(RoundedCornerShape(14.dp)), initialsSize = 20.sp)
            Box(Modifier.weight(1f).fillMaxHeight()) {
                if (current != null) {
                    Box(Modifier.fillMaxHeight().fillMaxWidth(current.progressAt(now)).background(Color.White.copy(alpha = 0.07f)))
                }
                GuideBlockText(null, current?.start?.clock(), current?.title ?: "No information", Modifier.padding(start = 14.dp, end = 8.dp))
            }
        }
        Box(Modifier.weight(1f).fillMaxHeight().clip(RoundedCornerShape(14.dp)).background(nextColor)) {
            GuideBlockText(null, next?.start?.clock(), next?.title ?: "No information", Modifier.padding(horizontal = 14.dp))
        }
    }
}

@Composable
fun GuideBlockText(label: String?, time: String?, title: String, modifier: Modifier = Modifier) {
    Column(modifier.fillMaxHeight(), verticalArrangement = Arrangement.Center) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            if (label != null) Text(label, style = Type.Subhead.copy(fontWeight = FontWeight.Medium), color = Color.White.copy(alpha = 0.55f), maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
            if (label != null && time != null) Spacer(Modifier.width(10.dp))
            if (time != null) Text(time, style = Type.Subhead, color = Color.White.copy(alpha = 0.55f), maxLines = 1)
        }
        Text(title, style = Type.Body.copy(fontSize = 18.sp), color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** Two-column category card with an upper-case name. [onLongClick]: touch and hold (hides the category). */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun CategoryTile(name: String, onClick: () -> Unit, modifier: Modifier = Modifier, onLongClick: (() -> Unit)? = null) {
    Box(modifier.height(64.dp).clip(RoundedCornerShape(14.dp)).background(Brand.Cell).combinedClickable(onClick = onClick, onLongClick = onLongClick).padding(horizontal = 16.dp, vertical = 10.dp)) {
        Text(name.uppercase(), style = Type.Body.copy(fontWeight = FontWeight.Medium), color = Color.White, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.align(Alignment.TopStart))
    }
}

/** Colourful category card (Home rows). [onLongClick]: touch and hold (hides the category). */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun GradientCategoryCard(name: String, count: Int, width: Dp, onClick: () -> Unit, onLongClick: (() -> Unit)? = null) {
    val hue = (kotlin.math.abs(name.hashCode()) % 360).toFloat()
    Box(
        Modifier.width(width).height(width * 0.55f).clip(RoundedCornerShape(16.dp))
            .background(Brush.linearGradient(listOf(Color.hsv(hue, 0.6f, 0.75f), Color.hsv((hue + 40) % 360, 0.7f, 0.35f))))
            .border(0.5.dp, Brand.GlassStroke, RoundedCornerShape(16.dp))
            .combinedClickable(onClick = onClick, onLongClick = onLongClick).padding(14.dp),
    ) {
        Column(Modifier.align(Alignment.BottomStart)) {
            Text(name.uppercase(), style = Type.Headline, color = Color.White, maxLines = 2, overflow = TextOverflow.Ellipsis)
            if (count > 0) Text("$count channels", style = Type.Footnote, color = Color.White.copy(alpha = 0.75f))
        }
    }
}

/** Initials avatar for cast names (Xtream gives names, not photos). */
@Composable
fun InitialsAvatar(name: String, size: Dp) {
    val (top, bottom) = remember(name) { tileColors(name) }
    Box(Modifier.width(size).aspectRatio(1f).clip(CircleShape).background(Brush.linearGradient(listOf(top, bottom))), contentAlignment = Alignment.Center) {
        val initials = name.split(' ').filter { it.isNotBlank() }.take(2).joinToString("") { it.take(1) }.uppercase()
        Text(initials, style = Type.Title3, color = Color.White)
    }
}
