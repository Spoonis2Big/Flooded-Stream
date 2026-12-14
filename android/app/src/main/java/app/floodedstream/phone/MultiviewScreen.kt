package app.floodedstream.phone

import android.content.pm.ActivityInfo
import androidx.activity.compose.BackHandler
import androidx.activity.compose.LocalActivity
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.CloseFullscreen
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.OpenInFull
import androidx.compose.material.icons.rounded.SwapHoriz
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.floodedstream.LiveActions
import app.floodedstream.LiveState
import app.floodedstream.Multiview
import app.floodedstream.core.Channel
import app.floodedstream.core.ChannelCategory
import app.floodedstream.ui.Brand
import app.floodedstream.ui.EmptyTile
import app.floodedstream.ui.GlassCircle
import app.floodedstream.ui.HeaderBar
import app.floodedstream.ui.MultiviewLayout
import app.floodedstream.ui.Pill
import app.floodedstream.ui.SearchCapsule
import app.floodedstream.ui.SectionHeader
import app.floodedstream.ui.TileLabel
import app.floodedstream.ui.TileVideo
import app.floodedstream.ui.Type
import app.floodedstream.ui.tileRing
import kotlinx.coroutines.delay
import java.time.Instant

/**
 * Up to four channels at once, landscape. Tap a tile to hear it and show its buttons; double-tap fills the screen
 * with it (and back). Empty slots add a channel. Close returns to the single player on the channel being heard.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun MultiviewScreen(state: LiveState, now: Instant, actions: LiveActions, wide: Boolean, controlsInitiallyVisible: Boolean = true) {
    val mv = state.multiview ?: return
    var controls by remember { mutableStateOf(controlsInitiallyVisible) }
    var interactions by remember { mutableIntStateOf(0) }
    val activity = LocalActivity.current

    DisposableEffect(Unit) {
        val previous = activity?.requestedOrientation
        activity?.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
        onDispose { activity?.requestedOrientation = previous ?: ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED }
    }
    BackHandler {
        when {
            mv.picking != null -> actions.updateMultiview { it.copy(picking = null) }
            mv.expanded != null -> actions.updateMultiview { it.copy(expanded = null) }
            else -> actions.exitMultiview()
        }
    }
    LaunchedEffect(controls, interactions, mv.picking) {
        if (controls && mv.picking == null) {
            delay(4_000)
            controls = false
        }
    }
    fun touch() {
        controls = true
        interactions++
    }

    Box(Modifier.fillMaxSize().background(Color.Black)) {
        MultiviewLayout(mv.expanded, Modifier.fillMaxSize()) { i, modifier ->
            val channel = mv.tiles[i]
            val heard = i == mv.audio
            if (channel == null) {
                if (mv.expanded == null) EmptyTile(modifier.clickable { actions.updateMultiview { it.copy(picking = i) } }, large = wide)
            } else {
                Box(
                    modifier.tileRing(heard && mv.expanded == null && mv.count > 1)
                        .combinedClickable(
                            onClick = { actions.updateMultiview { it.copy(audio = i) }; touch() },
                            onDoubleClick = { actions.updateMultiview { it.copy(audio = i, expanded = if (it.expanded == i) null else i) }; touch() },
                        ),
                ) {
                    TileVideo(channel, heard, Modifier.fillMaxSize())
                    if (controls || mv.expanded == null) TileLabel(channel, state.epg, now, heard && mv.count > 1, large = wide || mv.expanded == i)
                    if (heard) {
                        AnimatedVisibility(controls, enter = fadeIn(), exit = fadeOut(), modifier = Modifier.align(Alignment.BottomEnd)) {
                            Row(Modifier.padding(8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                val expanded = mv.expanded == i
                                GlassCircle(if (expanded) Icons.Rounded.CloseFullscreen else Icons.Rounded.OpenInFull, if (expanded) "Back to the grid" else "Full screen", {
                                    actions.updateMultiview { it.copy(expanded = if (expanded) null else i) }; touch()
                                }, size = 38.dp)
                                GlassCircle(Icons.Rounded.SwapHoriz, "Change channel", { actions.updateMultiview { it.copy(picking = i) } }, size = 38.dp)
                                GlassCircle(Icons.Rounded.Close, "Remove", { actions.updateMultiview { it.withTile(i, null) }; touch() }, size = 38.dp)
                            }
                        }
                    }
                }
            }
        }

        AnimatedVisibility(controls, enter = fadeIn(), exit = fadeOut(), modifier = Modifier.align(Alignment.TopStart)) {
            Row(
                Modifier.background(Brush.verticalGradient(listOf(Color(0x99000000), Color.Transparent))).safeDrawingPadding().padding(12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                GlassCircle(Icons.Rounded.KeyboardArrowDown, "Close multiview", { actions.exitMultiview() }, size = 40.dp)
                Spacer(Modifier.width(10.dp))
                Text("Multiview", style = Type.Headline, color = Color.White)
            }
        }

        mv.picking?.let { slot -> MultiviewPicker(state, now, slot, mv, actions) }
    }
}

/** Chooses the channel for [slot]: search, or a category and its channels. */
@Composable
fun MultiviewPicker(state: LiveState, now: Instant, slot: Int, mv: Multiview, actions: LiveActions) {
    var query by remember { mutableStateOf("") }
    var category by remember { mutableStateOf(ChannelCategory.ALL) }
    val categories = remember(state.catalog, state.favorites) { state.categories() }
    val channels = remember(query, category, state.catalog, state.epg, state.favorites) {
        if (query.isNotBlank()) state.catalog.search(query, state.epg, now) else state.catalog.channelsIn(category, state.favorites)
    }
    val current = mv.tiles[slot]
    fun pick(c: Channel?) = actions.updateMultiview { it.withTile(slot, c) }

    Column(Modifier.fillMaxSize().background(Brand.Bg)) {
        HeaderBar(start = {
            GlassCircle(Icons.AutoMirrored.Rounded.ArrowBack, "Back", { actions.updateMultiview { it.copy(picking = null) } })
            Text(if (current == null) "Add channel" else "Change channel", style = Type.Title3, color = Brand.Text)
            SearchCapsule(query, { query = it }, Modifier.weight(1f).height(44.dp), placeholder = "Channels and what's on")
        })
        if (query.isBlank()) {
            LazyRow(contentPadding = PaddingValues(horizontal = 18.dp, vertical = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                items(categories, key = { it.id }) { c -> Pill(c.name, c.id == category, { category = c.id }, count = c.count) }
            }
        }
        LazyColumn(Modifier.fillMaxWidth().weight(1f), contentPadding = PaddingValues(bottom = 24.dp)) {
            if (current != null) item(key = "remove") {
                Row(
                    Modifier.fillMaxWidth().clickable { pick(null) }.padding(horizontal = 18.dp, vertical = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Icon(Icons.Rounded.Close, null, tint = Brand.Secondary, modifier = Modifier.size(24.dp))
                    Spacer(Modifier.width(14.dp))
                    Text("Remove ${current.name}", style = Type.Body, color = Brand.Text, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
            if (query.isNotBlank()) item(key = "results") { SectionHeader(if (channels.isEmpty()) "No channels match" else "Channels") }
            itemsIndexed(channels, key = { i, c -> "$i|${c.streamUrl}" }) { _, c -> ChannelResult(c, state, now) { pick(c) } }
        }
    }
}
