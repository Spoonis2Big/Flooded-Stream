package app.floodedstream.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Cancel
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.produceState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.floodedstream.core.Channel
import app.floodedstream.core.Programme
import coil3.compose.AsyncImage
import kotlinx.coroutines.delay
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlin.math.abs

/** The current time, refreshed every 30 s so now-playing and progress bars move along. */
@Composable
fun rememberNow(): State<Instant> = produceState(Instant.now()) {
    while (true) {
        delay(30_000)
        value = Instant.now()
    }
}

private val timeFormat = DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT)

fun Instant.clock(): String = timeFormat.format(atZone(ZoneId.systemDefault()))

fun Programme.timeRange(): String = "${start.clock()} – ${stop.clock()}"

/** Minutes left, "12 min left" / "1 h 5 min left". */
fun Programme.remaining(now: Instant): String {
    val minutes = ((stop.toEpochMilli() - now.toEpochMilli()) / 60_000).coerceAtLeast(0)
    return if (minutes >= 60) "${minutes / 60} h ${minutes % 60} min left" else "$minutes min left"
}

/**
 * A channel logo on a rounded tile. Loaded logos sit on a light tile (most are dark artwork on transparent);
 * until then, or without a logo, the tile shows the channel's initials on a colour derived from its name.
 */
@Composable
fun ChannelLogo(channel: Channel, size: Dp, modifier: Modifier = Modifier, corner: Dp = size * 0.22f) {
    LogoArea(channel, modifier.size(size).clip(RoundedCornerShape(corner)), initialsSize = (size.value * 0.34f).sp, padding = size * 0.12f)
}

/** Logo filling [modifier]'s bounds (any shape): used by tiles, guide rows and the big cards. */
@Composable
fun LogoArea(channel: Channel, modifier: Modifier, initialsSize: TextUnit = 20.sp, padding: Dp = 10.dp) {
    val (top, bottom) = remember(channel.name) { tileColors(channel.name) }
    var loaded by remember(channel.logoUrl) { mutableStateOf(false) }
    Box(
        modifier.background(if (loaded) SolidColor(Brand.LogoTile) else Brush.linearGradient(listOf(top, bottom))),
        contentAlignment = Alignment.Center,
    ) {
        if (!loaded) {
            Text(initials(channel.name), color = Color.White.copy(alpha = 0.92f), style = Type.Headline.copy(fontSize = initialsSize), maxLines = 1)
        }
        if (channel.logoUrl != null) {
            AsyncImage(
                model = channel.logoUrl,
                contentDescription = null,
                contentScale = ContentScale.Fit,
                onSuccess = { loaded = true },
                modifier = Modifier.matchParentSize().padding(padding),
            )
        }
    }
}

private fun initials(name: String): String {
    val words = name.replace(Regex("""\b(HD|FHD|UHD|4K|SD)\b|[|:\-_()\[\]]"""), " ").split(' ').filter { it.isNotBlank() }
    return when {
        words.isEmpty() -> "?"
        words.size == 1 -> words[0].take(2).uppercase()
        else -> (words[0].take(1) + words[1].take(1)).uppercase()
    }
}

fun tileColors(name: String): Pair<Color, Color> {
    val hue = (abs(name.hashCode()) % 360).toFloat()
    return Color.hsv(hue, 0.45f, 0.42f) to Color.hsv((hue + 25) % 360, 0.55f, 0.26f)
}

/** Red "LIVE" capsule. */
@Composable
fun LiveBadge(modifier: Modifier = Modifier) {
    Row(
        modifier.clip(RoundedCornerShape(4.dp)).background(Brand.Live).padding(horizontal = 6.dp, vertical = 2.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text("LIVE", color = Color.White, style = Type.Caption2)
    }
}

/** A thin rounded progress line, as under programmes. */
@Composable
fun ProgressLine(progress: Float, modifier: Modifier = Modifier, color: Color = Brand.Accent, track: Color = Brand.Raised2, height: Dp = 3.dp) {
    Box(modifier.height(height).clip(CircleShape).background(track)) {
        Box(Modifier.fillMaxWidth(progress.coerceIn(0f, 1f)).height(height).clip(CircleShape).background(color))
    }
}

/** Small caps-free section title above a group, e.g. "Favorites". */
@Composable
fun SectionTitle(text: String, modifier: Modifier = Modifier, trailing: (@Composable RowScope.() -> Unit)? = null) {
    Row(modifier.fillMaxWidth().padding(horizontal = 20.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(text, style = Type.Title3.copy(fontWeight = androidx.compose.ui.text.font.FontWeight.Bold), color = Brand.Text, modifier = Modifier.weight(1f))
        trailing?.invoke(this)
    }
}

/** An inset, rounded group of rows (the grouped-list look). Put [GroupRow]s inside, separated by [GroupDivider]. */
@Composable
fun InsetGroup(modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) {
    Column(
        modifier.fillMaxWidth().padding(horizontal = 16.dp).clip(RoundedCornerShape(12.dp)).background(Brand.Cell),
        content = content,
    )
}

@Composable
fun GroupRow(
    modifier: Modifier = Modifier,
    onClick: (() -> Unit)? = null,
    padding: PaddingValues = PaddingValues(horizontal = 16.dp, vertical = 11.dp),
    content: @Composable RowScope.() -> Unit,
) {
    Row(
        modifier.fillMaxWidth().then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier).padding(padding),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        content = content,
    )
}

/** Hairline between rows, inset to line up with the text rather than the icon. */
@Composable
fun GroupDivider(inset: Dp = 16.dp) {
    HorizontalDivider(Modifier.padding(start = inset), thickness = 0.5.dp, color = Brand.Separator)
}

/** Rounded filled search field with magnifier and clear button. */
@Composable
fun SearchField(value: String, onValueChange: (String) -> Unit, modifier: Modifier = Modifier, placeholder: String = "Channels and programmes") {
    Row(
        modifier.fillMaxWidth().height(38.dp).clip(RoundedCornerShape(10.dp)).background(Brand.Raised).padding(horizontal = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(Icons.Rounded.Search, null, tint = Brand.Secondary, modifier = Modifier.size(20.dp))
        Box(Modifier.weight(1f).padding(horizontal = 6.dp)) {
            if (value.isEmpty()) Text(placeholder, color = Brand.Secondary, style = Type.Body, maxLines = 1, overflow = TextOverflow.Ellipsis)
            BasicTextField(
                value = value,
                onValueChange = onValueChange,
                singleLine = true,
                textStyle = Type.Body.copy(color = Brand.Text),
                cursorBrush = SolidColor(Brand.Accent),
                modifier = Modifier.fillMaxWidth(),
            )
        }
        if (value.isNotEmpty()) {
            Icon(
                Icons.Rounded.Cancel, "Clear", tint = Brand.Secondary,
                modifier = Modifier.size(18.dp).clip(CircleShape).clickable { onValueChange("") },
            )
        }
    }
}

/** Rounded pill used for category filters. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun Pill(text: String, selected: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier, count: Int? = null, onLongClick: (() -> Unit)? = null) {
    Row(
        modifier
            .clip(CircleShape)
            .background(if (selected) Color.White else Brand.Cell)
            .combinedClickable(onClick = onClick, onLongClick = onLongClick)
            .padding(horizontal = 14.dp, vertical = 7.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Text(text, style = Type.Subhead.copy(fontWeight = androidx.compose.ui.text.font.FontWeight.SemiBold), color = if (selected) Color.Black else Brand.Text, maxLines = 1)
        if (count != null) Text(count.toString(), style = Type.Footnote, color = if (selected) Color.Black.copy(alpha = 0.55f) else Brand.Secondary)
    }
}

/** Two-line "now / time" text used in channel rows and cards. */
@Composable
fun NowPlayingText(programme: Programme?, now: Instant, titleSize: TextUnit = 15.sp) {
    if (programme == null) {
        Text("No guide information", style = Type.Subhead.copy(fontSize = titleSize), color = Brand.Tertiary, maxLines = 1)
        return
    }
    Text(programme.title, style = Type.Subhead.copy(fontSize = titleSize), color = Brand.Secondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
}
