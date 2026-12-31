package app.floodedstream.phone

import app.floodedstream.ui.Pill
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.floodedstream.LiveState
import app.floodedstream.core.Channel
import app.floodedstream.core.ChannelCategory
import app.floodedstream.core.Programme
import app.floodedstream.ui.Brand
import app.floodedstream.ui.GlassCircle
import app.floodedstream.ui.GuideBlockText
import app.floodedstream.ui.HeaderBar
import app.floodedstream.ui.LogoArea
import app.floodedstream.ui.SearchCapsule
import app.floodedstream.ui.TitlePill
import app.floodedstream.ui.Type
import app.floodedstream.ui.clock
import app.floodedstream.ui.guideColors
import java.time.Duration
import java.time.Instant
import java.time.temporal.ChronoUnit

private val RowHeight = 62.dp
private val LogoWidth = 96.dp
private val PerMinute = 4.dp            // 30 minutes = 120 dp
private const val WindowHours = 12L

/** The full TV guide for one category: channels down the side, a shared horizontally-scrolling timeline. */
@Composable
fun GuideScreen(state: LiveState, now: Instant, initialCategory: String, ctx: PhoneContext) {
    var chosen by rememberSaveable { mutableStateOf(initialCategory) }
    // The chosen one may be gone: hidden, or a section whose groups were moved away.
    val category = if (state.catalog.has(chosen)) chosen else ChannelCategory.ALL
    var query by rememberSaveable { mutableStateOf("") }
    var menu by remember { mutableStateOf(false) }
    val categories = state.categoriesWithGroups()
    val name = categories.firstOrNull { it.id == category }?.name ?: "TV Guide"
    // In a section, or one of its groups: the section and each of its groups, to narrow the list down.
    val section = if (state.catalog.subcategories(category).isNotEmpty()) categories.firstOrNull { it.id == category } else state.catalog.parentOf(category)
    val channels = remember(state.catalog, state.favorites, category, query, state.epg) {
        val all = state.catalog.channelsIn(category, state.favorites)
        val q = query.trim()
        if (q.isEmpty()) all
        else all.filter { c -> c.name.contains(q, true) || state.epg.forChannel(c).any { p -> p.stop > now && p.title.contains(q, true) } }
    }
    // The timeline starts on the half hour before now.
    val windowStart = remember(now.epochSecond / 1800) { now.truncatedTo(ChronoUnit.MINUTES).let { it.minusSeconds((it.epochSecond / 60 % 30) * 60) } }
    val windowEnd = windowStart.plus(Duration.ofHours(WindowHours))
    val scroll = rememberScrollState()

    Column(Modifier.fillMaxSize()) {
        HeaderBar(
            start = {
                GlassCircle(Icons.AutoMirrored.Rounded.ArrowBack, "Back", ctx.pop)
                Box {
                    TitlePill(name, chevron = true, onClick = { menu = true })
                    DropdownMenu(menu, { menu = false }, containerColor = Brand.Raised) {
                        categories.forEach { c ->
                            DropdownMenuItem(
                                text = { Text("${if (c.parent != null) "›  " else ""}${c.name}  ·  ${c.count}", color = if (c.id == category) Brand.Accent else Color.White) },
                                onClick = { chosen = c.id; menu = false },
                            )
                        }
                    }
                }
            },
        )
        SearchCapsule(query, { query = it }, Modifier.padding(horizontal = 18.dp, vertical = 6.dp), placeholder = "Search by program name")
        if (section != null) {
            LazyRow(contentPadding = PaddingValues(horizontal = 18.dp, vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                item(key = section.id) { Pill("All ${section.name}", category == section.id, { chosen = section.id }, onLongClick = { ctx.categoryMenu(section.id) }) }
                items(state.catalog.subcategories(section.id), key = { it.id }) { g -> Pill(g.name, category == g.id, { chosen = g.id }, count = g.count, onLongClick = { ctx.categoryMenu(g.id) }) }
            }
        }
        TimeHeader(windowStart, now, scroll)
        if (channels.isEmpty()) {
            EmptyMessage(if (query.isBlank()) "No channels in $name." else "Nothing matches “$query”.")
        } else {
            LazyColumn(Modifier.fillMaxSize()) {
                itemsIndexed(channels, key = { _, c -> c.streamUrl }) { i, c ->
                    GuideRow(c, state.epg.forChannel(c), now, windowStart, windowEnd, scroll) { ctx.live.play(channels, i) }
                }
                item { Spacer(Modifier.height(BottomSpace / 2)) }
            }
        }
    }
}

@Composable
private fun TimeHeader(windowStart: Instant, now: Instant, scroll: ScrollState) {
    Row(Modifier.fillMaxWidth().padding(top = 8.dp, bottom = 6.dp).height(28.dp), verticalAlignment = Alignment.CenterVertically) {
        Text("Today", style = Type.Headline, color = Color.White, modifier = Modifier.padding(start = 18.dp).width(LogoWidth + 4.dp))
        Box(Modifier.weight(1f).fillMaxHeight().horizontalScroll(scroll)) {
            Row {
                for (slot in 0 until WindowHours * 2) {
                    val t = windowStart.plus(Duration.ofMinutes(30 * slot))
                    Text(t.clock(), style = Type.Subhead.copy(fontWeight = FontWeight.Medium), color = Brand.SectionGrey, modifier = Modifier.width(PerMinute * 30).padding(start = 8.dp))
                }
            }
            val offset = PerMinute * minutesBetween(windowStart, now)
            Box(Modifier.offset(x = offset - 4.dp).align(Alignment.BottomStart).size(8.dp).clip(CircleShape).background(Brand.Accent))
        }
    }
}

@Composable
private fun GuideRow(channel: Channel, programmes: List<Programme>, now: Instant, start: Instant, end: Instant, scroll: ScrollState, onClick: () -> Unit) {
    val (nowColor, otherColor) = guideColors(channel)
    val shown = programmes.filter { it.stop > start && it.start < end }
    Row(Modifier.fillMaxWidth().height(RowHeight).padding(vertical = 3.dp)) {
        LogoArea(channel, Modifier.padding(start = 18.dp).width(LogoWidth).fillMaxHeight().clip(RoundedCornerShape(12.dp)).clickable(onClick = onClick), initialsSize = 18.sp, padding = 9.dp)
        Spacer(Modifier.width(4.dp))
        Box(Modifier.weight(1f).fillMaxHeight().horizontalScroll(scroll)) {
            Box(Modifier.width(PerMinute * (WindowHours * 60).toInt()).fillMaxHeight()) {
                if (shown.isEmpty()) {
                    Block(Modifier.width(PerMinute * 240), otherColor, null, channel.name.uppercase(), "No information", onClick)
                }
                shown.forEach { p ->
                    val from = maxOf(p.start, start)
                    val to = minOf(p.stop, end)
                    val x = PerMinute * minutesBetween(start, from)
                    val w = (PerMinute * minutesBetween(from, to) - 4.dp).coerceAtLeast(6.dp)
                    val airing = p.isAiringAt(now)
                    Block(
                        Modifier.offset(x = x).width(w), if (airing) nowColor else otherColor,
                        if (airing) p.progressAt(now) else null,
                        if (airing && w >= 220.dp) channel.name.uppercase() else null, p.title, onClick,
                        time = if (w >= 90.dp) p.start.clock() else null,
                    )
                }
            }
        }
    }
}

@Composable
private fun Block(modifier: Modifier, color: Color, elapsed: Float?, label: String?, title: String, onClick: () -> Unit, time: String? = null) {
    Box(modifier.fillMaxHeight().clip(RoundedCornerShape(12.dp)).background(color).clickable(onClick = onClick)) {
        if (elapsed != null) Box(Modifier.fillMaxHeight().fillMaxWidth(elapsed).background(Color.White.copy(alpha = 0.07f)))
        GuideBlockText(label, time, title, Modifier.padding(horizontal = 12.dp))
    }
}

private fun minutesBetween(a: Instant, b: Instant): Float = (b.toEpochMilli() - a.toEpochMilli()) / 60_000f
