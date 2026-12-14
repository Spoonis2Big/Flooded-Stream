package app.floodedstream.tv

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.focusable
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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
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
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.tv.material3.Text
import app.floodedstream.LiveActions
import app.floodedstream.LiveState
import app.floodedstream.Multiview
import app.floodedstream.core.ChannelCategory
import app.floodedstream.ui.Brand
import app.floodedstream.ui.EmptyTile
import app.floodedstream.ui.MultiviewLayout
import app.floodedstream.ui.SearchField
import app.floodedstream.ui.TileLabel
import app.floodedstream.ui.TileVideo
import app.floodedstream.ui.Type
import app.floodedstream.ui.tileRing
import kotlinx.coroutines.delay
import java.time.Instant

/**
 * Up to four channels at once. The arrows move between tiles and the sound follows; OK fills the screen with a tile
 * (and back); hold OK, or Menu, to change or remove its channel; OK on an empty tile adds one. Back leaves full
 * screen, then multiview, returning to the single player on the channel being heard.
 */
@Composable
fun TvMultiview(state: LiveState, now: Instant, actions: LiveActions) {
    val mv = state.multiview ?: return
    val focus = remember { List(Multiview.SLOTS) { FocusRequester() } }
    var hint by remember { mutableStateOf(true) }

    BackHandler {
        when {
            mv.picking != null -> actions.updateMultiview { it.copy(picking = null) }
            mv.expanded != null -> actions.updateMultiview { it.copy(expanded = null) }
            else -> actions.exitMultiview()
        }
    }
    // Focus the tile being heard on opening, and again when the picker closes.
    LaunchedEffect(mv.picking, mv.expanded) { if (mv.picking == null) runCatching { focus[mv.audio].requestFocus() } }
    LaunchedEffect(hint, mv.expanded) {
        if (hint) {
            delay(6_000)
            hint = false
        }
    }

    Box(Modifier.fillMaxSize().background(Color.Black)) {
        MultiviewLayout(mv.expanded, Modifier.fillMaxSize(), gap = 6.dp) { i, modifier ->
            val channel = mv.tiles[i]
            var focused by remember { mutableStateOf(false) }
            var held by remember { mutableStateOf(false) }
            Box(
                modifier
                    .focusRequester(focus[i])
                    .onFocusChanged {
                        focused = it.isFocused
                        if (it.isFocused && channel != null) actions.updateMultiview { m -> if (m.audio == i) m else m.copy(audio = i) }
                    }
                    .onKeyEvent { e ->
                        val ok = e.key == Key.DirectionCenter || e.key == Key.Enter || e.key == Key.NumPadEnter
                        when {
                            // Full screen: the other tiles are out of sight, so the arrows don't move to them.
                            mv.expanded == i && e.key in listOf(Key.DirectionUp, Key.DirectionDown, Key.DirectionLeft, Key.DirectionRight) -> true
                            ok && e.type == KeyEventType.KeyDown -> {
                                if (e.nativeKeyEvent.repeatCount > 0) held = true
                                true
                            }
                            // Act when OK is let go, so the picker doesn't receive the release as a click.
                            ok && e.type == KeyEventType.KeyUp -> {
                                when {
                                    channel == null -> actions.updateMultiview { it.copy(picking = i) }
                                    held -> actions.updateMultiview { it.copy(picking = i) }
                                    else -> {
                                        actions.updateMultiview { it.copy(audio = i, expanded = if (it.expanded == i) null else i) }
                                        hint = true
                                    }
                                }
                                held = false
                                true
                            }
                            e.key == Key.Menu && e.type == KeyEventType.KeyUp -> {
                                actions.updateMultiview { it.copy(picking = i) }
                                true
                            }
                            else -> false
                        }
                    }
                    .focusable()
                    .tileRing(focused && mv.expanded == null, 3.dp),
            ) {
                if (channel == null) {
                    EmptyTile(Modifier.fillMaxSize(), large = true)
                } else {
                    TileVideo(channel, i == mv.audio, Modifier.fillMaxSize())
                    if (mv.expanded == null || hint) TileLabel(channel, state.epg, now, i == mv.audio && mv.count > 1, large = true)
                }
            }
        }

        AnimatedVisibility(hint && mv.picking == null, enter = fadeIn(), exit = fadeOut(), modifier = Modifier.align(Alignment.TopCenter)) {
            Text(
                if (mv.expanded == null) "OK  full screen    ·    Hold OK  change channel    ·    Back  leave multiview"
                else "OK or Back  back to all four",
                style = Type.Callout, color = Color.White,
                modifier = Modifier.padding(top = TvTop).clip(RoundedCornerShape(50)).background(Color(0xCC1C1C1E)).padding(horizontal = 20.dp, vertical = 8.dp),
            )
        }

        mv.picking?.let { TvMultiviewPicker(state, now, it, mv, actions) }
    }
}

/** Chooses a tile's channel: categories on the left, channels on the right, as in Live TV. */
@Composable
private fun TvMultiviewPicker(state: LiveState, now: Instant, slot: Int, mv: Multiview, actions: LiveActions) {
    var query by remember { mutableStateOf("") }
    var category by remember { mutableStateOf(ChannelCategory.ALL) }
    val categories = remember(state.catalog, state.favorites) { state.categories() }
    val channels = remember(query, category, state.catalog, state.epg, state.favorites) {
        if (query.isNotBlank()) state.catalog.search(query, state.epg, now) else state.catalog.channelsIn(category, state.favorites)
    }
    val current = mv.tiles[slot]
    val first = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { first.requestFocus() } }

    Row(Modifier.fillMaxSize().background(Color(0xF2000000)).padding(top = 40.dp)) {
        Column(Modifier.padding(start = TvSide, bottom = 27.dp).width(270.dp).fillMaxHeight().tvPanel(RoundedCornerShape(20.dp)).padding(12.dp)) {
            SearchField(query, { query = it }, placeholder = "Search")
            Spacer(Modifier.height(8.dp))
            LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(vertical = 4.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                items(categories, key = { it.id }) { c ->
                    FocusPill(
                        onClick = { query = ""; category = c.id },
                        selected = c.id == category && query.isBlank(),
                        modifier = Modifier.fillMaxWidth(),
                        focusedScale = 1.02f,
                    ) {
                        Row(Modifier.padding(horizontal = 16.dp, vertical = 9.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text(c.name, style = Type.Callout, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                            Text(c.count.toString(), style = Type.Footnote, modifier = Modifier.alpha(0.6f))
                        }
                    }
                }
            }
        }
        Column(Modifier.weight(1f).fillMaxHeight().padding(start = 24.dp, end = TvSide)) {
            Text(if (current == null) "Add a channel" else "Change ${current.name}", style = Type.Title2, color = Brand.Text,
                maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(start = 4.dp, bottom = 8.dp))
            LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(top = 4.dp, bottom = 27.dp, start = 4.dp, end = 4.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                if (current != null) item(key = "remove") {
                    FocusPill(
                        onClick = { actions.updateMultiview { it.withTile(slot, null) } },
                        modifier = Modifier.fillMaxWidth().focusRequester(first),
                        shape = RoundedCornerShape(14.dp), idle = Brand.Cell, focusedScale = 1.02f,
                    ) {
                        Text("Remove this channel from multiview", style = Type.Headline, modifier = Modifier.padding(horizontal = 20.dp, vertical = 14.dp))
                    }
                }
                if (channels.isEmpty()) item { Text("No channels here.", style = Type.Body, color = Brand.Secondary, modifier = Modifier.padding(16.dp)) }
                itemsIndexed(channels, key = { i, c -> "$i|${c.streamUrl}" }) { i, c ->
                    TvChannelRow(
                        c, i + 1, state, now, if (i == 0 && current == null) Modifier.focusRequester(first) else Modifier,
                        onFocus = {}, onClick = { actions.updateMultiview { it.withTile(slot, c) } }, onLongClick = { actions.toggleFavorite(c) },
                    )
                }
            }
        }
    }
}
