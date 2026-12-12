package app.floodedstream.tv

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.ClickableSurfaceDefaults
import androidx.tv.material3.LocalContentColor
import androidx.tv.material3.Surface
import androidx.tv.material3.Text
import app.floodedstream.LiveActions
import app.floodedstream.LiveState
import app.floodedstream.core.Channel
import app.floodedstream.core.ChannelCategory
import app.floodedstream.core.Programme
import app.floodedstream.ui.Brand
import app.floodedstream.ui.LogoArea
import app.floodedstream.ui.Type
import app.floodedstream.ui.clock
import app.floodedstream.ui.guideColors
import app.floodedstream.ui.timeRange
import java.time.Duration
import java.time.Instant
import java.time.temporal.ChronoUnit

private const val SpanMinutes = 150L
private val LogoColumn = 128.dp
private val RowHeight = 54.dp

/**
 * The TV guide for the category chosen in Live TV: 2½ hours from the half hour before now. Every programme can be
 * focused (◀ ▶ ▲ ▼); the focused one is described at the top, and OK watches the channel.
 */
@Composable
fun TvGuide(state: LiveState, now: Instant, actions: LiveActions, focusContent: Boolean) {
    val category = state.category ?: ChannelCategory.ALL
    val channels = state.catalog.channelsIn(category, state.favorites)
    val start = remember(now.epochSecond / 1800) { now.truncatedTo(ChronoUnit.MINUTES).let { it.minusSeconds((it.epochSecond / 60 % 30) * 60) } }
    val end = start.plus(Duration.ofMinutes(SpanMinutes))
    var focused by remember { mutableStateOf<Pair<Channel, Programme?>?>(null) }
    val first = remember { FocusRequester() }
    LaunchedEffect(focusContent, channels.isNotEmpty()) { if (focusContent && channels.isNotEmpty()) runCatching { first.requestFocus() } }

    Column(Modifier.fillMaxSize().padding(top = 84.dp, start = TvSide, end = TvSide)) {
        // The focused programme.
        Column(Modifier.fillMaxWidth().height(92.dp)) {
            val (channel, p) = focused ?: (channels.firstOrNull()?.let { it to state.epg.now(it, now) } ?: (null to null))
            Text(p?.title ?: channel?.name ?: "", style = Type.Title1, color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(
                listOfNotNull(p?.timeRange(), channel?.name, p?.extra).joinToString("  ·  "),
                style = Type.Callout, color = Brand.Secondary, maxLines = 1,
            )
            p?.description?.let { Text(it, style = Type.Footnote, color = Brand.SectionGrey, maxLines = 2, overflow = TextOverflow.Ellipsis) }
        }
        if (channels.isEmpty()) {
            Text("No channels in ${state.categoryName(category) ?: "this category"}. Pick another in Live TV.", style = Type.Body, color = Brand.Secondary)
            return@Column
        }
        BoxWithConstraints(Modifier.fillMaxSize()) {
            val gridWidth = maxWidth - LogoColumn - 8.dp
            val perMinute = gridWidth / SpanMinutes.toFloat()
            Column {
                // Time header with a dot at "now".
                Row(Modifier.fillMaxWidth().height(28.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(state.categoryName(category) ?: "", style = Type.Subhead.copy(fontWeight = FontWeight.SemiBold), color = Color.White,
                        maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.width(LogoColumn + 8.dp))
                    Box(Modifier.weight(1f).fillMaxHeight()) {
                        for (slot in 0 until SpanMinutes / 30) {
                            Text(start.plus(Duration.ofMinutes(30 * slot)).clock(), style = Type.Footnote.copy(fontWeight = FontWeight.Medium), color = Brand.SectionGrey,
                                modifier = Modifier.offset(x = perMinute * (30f * slot)).padding(start = 6.dp).align(Alignment.CenterStart))
                        }
                        Box(Modifier.offset(x = perMinute * minutes(start, now) - 4.dp).align(Alignment.BottomStart).size(8.dp).clip(CircleShape).background(Brand.Accent))
                    }
                }
                LazyColumn(contentPadding = PaddingValues(top = 6.dp, bottom = 27.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    itemsIndexed(channels, key = { _, c -> c.streamUrl }) { i, c ->
                        GuideRow(c, state, now, start, end, perMinute, if (i == 0) Modifier.focusRequester(first) else Modifier,
                            onFocus = { p -> focused = c to p }, onClick = { actions.play(channels, i) })
                    }
                }
            }
        }
    }
}

@Composable
private fun GuideRow(channel: Channel, state: LiveState, now: Instant, start: Instant, end: Instant, perMinute: Dp, firstModifier: Modifier, onFocus: (Programme?) -> Unit, onClick: () -> Unit) {
    val (nowColor, otherColor) = guideColors(channel)
    val shown = state.epg.forChannel(channel).filter { it.stop > start && it.start < end }
    Row(Modifier.fillMaxWidth().height(RowHeight)) {
        LogoArea(channel, Modifier.width(LogoColumn).fillMaxHeight().clip(RoundedCornerShape(12.dp)), initialsSize = 16.sp, padding = 8.dp)
        Spacer(Modifier.width(8.dp))
        Box(Modifier.weight(1f).fillMaxHeight()) {
            if (shown.isEmpty()) {
                Block(Modifier.fillMaxWidth(), otherColor, null, "No information", null, firstModifier, { onFocus(null) }, onClick)
            }
            shown.forEachIndexed { k, p ->
                val from = maxOf(p.start, start)
                val to = minOf(p.stop, end)
                val airing = p.isAiringAt(now)
                Block(
                    Modifier.offset(x = perMinute * minutes(start, from)).width((perMinute * minutes(from, to) - 5.dp).coerceAtLeast(8.dp)),
                    if (airing) nowColor else otherColor, if (airing) p.progressAt(now) else null, p.title, p.start.clock(),
                    if (k == 0) firstModifier else Modifier, { onFocus(p) }, onClick,
                )
            }
        }
    }
}

@Composable
private fun Block(size: Modifier, color: Color, aired: Float?, title: String, time: String?, extra: Modifier, onFocus: () -> Unit, onClick: () -> Unit) {
    val shape = RoundedCornerShape(12.dp)
    Surface(
        onClick = onClick,
        modifier = size.then(extra).fillMaxHeight().onFocusChanged { if (it.isFocused) onFocus() },
        shape = ClickableSurfaceDefaults.shape(shape),
        colors = ClickableSurfaceDefaults.colors(containerColor = color, contentColor = Color.White, focusedContainerColor = Color.White, focusedContentColor = Color.Black),
        scale = ClickableSurfaceDefaults.scale(focusedScale = 1f),
    ) {
        val dark = LocalContentColor.current == Color.Black
        if (aired != null && !dark) Box(Modifier.fillMaxHeight().fillMaxWidth(aired).background(Color.White.copy(alpha = 0.08f)))
        Column(Modifier.fillMaxSize().padding(horizontal = 10.dp), verticalArrangement = Arrangement.Center) {
            Text(title, style = Type.Subhead.copy(fontWeight = FontWeight.SemiBold), maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (time != null) Text(time, style = Type.Caption, maxLines = 1, modifier = Modifier.padding(top = 1.dp), color = if (dark) Brand.Raised2 else Color.White.copy(alpha = 0.6f))
        }
    }
}

private fun minutes(a: Instant, b: Instant): Float = (b.toEpochMilli() - a.toEpochMilli()) / 60_000f
