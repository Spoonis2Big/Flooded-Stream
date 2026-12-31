package app.floodedstream.tv

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.LocalContentColor
import androidx.tv.material3.Text
import app.floodedstream.LiveActions
import app.floodedstream.LiveState
import app.floodedstream.core.Channel
import app.floodedstream.core.ChannelCategory
import app.floodedstream.ui.Brand
import app.floodedstream.ui.LogoArea
import app.floodedstream.ui.ProgressLine
import app.floodedstream.ui.SearchField
import app.floodedstream.ui.Type
import java.time.Instant

/** Live TV: categories in a panel on the left, the focused channel described above its list. */
@Composable
fun TvLive(state: LiveState, now: Instant, actions: LiveActions, focusContent: Boolean) {
    val selected = state.category ?: ChannelCategory.ALL
    // Searching looks through every channel and its guide: only again when something it depends on changes.
    val channels = remember(state.catalog, state.favorites, state.category, state.query, state.epg, if (state.query.isBlank()) null else now) {
        state.visibleChannels(now)
    }
    val first = remember { FocusRequester() }
    var menu by remember { mutableStateOf<String?>(null) }
    menu?.let { TvCategoryMenu(state.catalog, it, actions) { menu = null } }
    LaunchedEffect(focusContent, channels.isNotEmpty()) { if (focusContent && channels.isNotEmpty()) runCatching { first.requestFocus() } }

    Row(Modifier.fillMaxSize().padding(top = 84.dp)) {
        Column(Modifier.padding(start = TvSide, bottom = 27.dp).width(270.dp).fillMaxHeight().tvPanel(RoundedCornerShape(20.dp)).padding(12.dp)) {
            SearchField(state.query, actions::setQuery, placeholder = "Search channels")
            Spacer(Modifier.height(8.dp))
            LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(vertical = 4.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                // The chosen section (or the section of the chosen group) opens to show its groups under it.
                val open = state.catalog.parentOf(selected)?.id ?: selected
                val shown = state.categories().flatMap { c -> listOf(c) + if (c.id == open) state.catalog.subcategories(c.id) else emptyList() }
                items(shown, key = { it.id }) { c ->
                    FocusPill(
                        onClick = { actions.setQuery(""); actions.openCategory(c.id) },
                        selected = c.id == selected && state.query.isBlank(),
                        modifier = Modifier.fillMaxWidth(),
                        focusedScale = 1.02f,
                        // Hold OK: move the category to another section, or hide it.
                        onLongClick = if (c.isBuiltIn) null else ({ menu = c.id }),
                    ) {
                        Row(Modifier.padding(start = if (c.parent != null) 30.dp else 16.dp, end = 16.dp, top = 9.dp, bottom = 9.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text(c.name, style = Type.Callout, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                            Text(c.count.toString(), style = Type.Footnote, modifier = Modifier.alpha(0.6f))
                        }
                    }
                }
            }
            Text("Hold OK on a category to move or hide it", style = Type.Footnote, color = Brand.Secondary, modifier = Modifier.padding(start = 8.dp, top = 6.dp))
        }
        Column(Modifier.weight(1f).fillMaxHeight().padding(start = 24.dp, end = TvSide)) {
            when {
                state.loading && channels.isEmpty() -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = Brand.Secondary) }
                state.error != null -> TvMessage("Couldn't load your channels", state.error, "Try again" to actions::reload)
                else -> {
                    Text(state.categoryName(selected) ?: "Channels", style = Type.Title2, color = Brand.SectionGrey, modifier = Modifier.padding(start = 4.dp, bottom = 8.dp))
                    LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(top = 4.dp, bottom = 27.dp, start = 4.dp, end = 4.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        if (channels.isEmpty()) item { Text("No channels here.", style = Type.Body, color = Brand.Secondary, modifier = Modifier.padding(16.dp)) }
                        itemsIndexed(channels, key = { i, c -> "$i|${c.streamUrl}" }) { i, c ->
                            TvChannelRow(
                                c, i + 1, state, now, if (i == 0) Modifier.focusRequester(first) else Modifier,
                                onFocus = {}, onClick = { actions.play(channels, i) }, onLongClick = { actions.toggleFavorite(c) },
                            )
                        }
                    }
                }
            }
        }
    }
}

/** A channel as a rounded card that turns white when focused. Long-press OK toggles the favorite (like * on Roku). */
@Composable
fun TvChannelRow(channel: Channel, number: Int, state: LiveState, now: Instant, modifier: Modifier, onFocus: () -> Unit, onClick: () -> Unit, onLongClick: () -> Unit) {
    val programme = state.epg.now(channel, now)
    val favorite = channel.isIn(state.favorites)
    FocusPill(onClick, modifier.fillMaxWidth(), shape = RoundedCornerShape(14.dp), idle = Brand.Cell, onFocus = onFocus, onLongClick = onLongClick, focusedScale = 1.02f) {
        val content = LocalContentColor.current
        val dark = content == Color.Black
        Row(Modifier.padding(horizontal = 12.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Text("$number", style = Type.Callout, modifier = Modifier.width(36.dp).alpha(0.5f))
            LogoArea(channel, Modifier.size(84.dp, 48.dp).clip(RoundedCornerShape(10.dp)), initialsSize = 16.sp, padding = 6.dp)
            Spacer(Modifier.width(14.dp))
            Column(Modifier.weight(1f)) {
                Text(channel.name, style = Type.Headline, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (programme != null) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(programme.title, style = Type.Subhead, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false).alpha(0.75f))
                        Spacer(Modifier.width(12.dp))
                        ProgressLine(programme.progressAt(now), Modifier.width(80.dp),
                            color = if (dark) Color.Black else Color.White, track = if (dark) Color(0x33000000) else Brand.Raised2, height = 3.dp)
                    }
                } else {
                    Text(channel.group.orEmpty(), style = Type.Subhead, maxLines = 1, modifier = Modifier.alpha(0.6f))
                }
            }
            if (favorite) Icon(Icons.Rounded.Star, "Favorite", tint = Brand.Star, modifier = Modifier.padding(start = 10.dp).size(22.dp))
        }
    }
}
