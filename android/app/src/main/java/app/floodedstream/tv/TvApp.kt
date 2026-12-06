package app.floodedstream.tv

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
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
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material.icons.rounded.Tv
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.tv.material3.ListItem
import androidx.tv.material3.ListItemDefaults
import androidx.tv.material3.Text
import app.floodedstream.AppViewModel
import app.floodedstream.LiveActions
import app.floodedstream.LiveState
import app.floodedstream.core.Channel
import app.floodedstream.core.ChannelCategory
import app.floodedstream.data.SourceSettings
import app.floodedstream.ui.Brand
import app.floodedstream.ui.ChannelLogo
import app.floodedstream.ui.LiveBadge
import app.floodedstream.ui.ProgressLine
import app.floodedstream.ui.SearchField
import app.floodedstream.ui.SetupScreen
import app.floodedstream.ui.Type
import app.floodedstream.ui.rememberNow
import app.floodedstream.ui.remaining
import app.floodedstream.ui.timeRange
import java.time.Instant

/**
 * Android TV, Google TV and Fire TV: categories in a sidebar, a hero panel describing the focused channel,
 * and channel rows that turn white and grow slightly when focused.
 */
@Composable
fun TvApp(vm: AppViewModel) {
    val settings by vm.settings.collectAsStateWithLifecycle()
    val state by vm.state.collectAsStateWithLifecycle()
    val now by rememberNow()
    TvShell(state, settings, now, vm)
}

@Composable
fun TvShell(state: LiveState, settings: SourceSettings?, now: Instant, actions: LiveActions, focusedForPreview: Channel? = null) {
    Box(Modifier.fillMaxSize().background(Brand.Bg)) {
        when {
            settings == null -> CircularProgressIndicator(Modifier.align(Alignment.Center), color = Brand.Secondary)
            state.showSetup || !settings.isConfigured -> {
                BackHandler(enabled = settings.isConfigured) { actions.openSetup(false) }
                Box(
                    Modifier.align(Alignment.Center).padding(vertical = 27.dp).widthIn(max = 680.dp)
                        .clip(RoundedCornerShape(24.dp)).background(Color(0xFF0E0E10)).padding(vertical = 12.dp),
                ) {
                    SetupScreen(
                        initial = settings,
                        onSave = actions::saveSettings,
                        onCancel = if (settings.isConfigured) ({ actions.openSetup(false) }) else null,
                    )
                }
            }
            state.playing != null -> TvPlayer(state, now, actions)
            else -> TvLiveScreen(state, now, actions, focusedForPreview)
        }
    }
}

/** Focused rows: white with black text, slightly larger, the standard 10-foot focus treatment. */
@Composable
private fun rowColors() = ListItemDefaults.colors(
    containerColor = Color.Transparent,
    contentColor = Brand.Text,
    focusedContainerColor = Color.White,
    focusedContentColor = Color.Black,
    selectedContainerColor = Brand.Cell,
    selectedContentColor = Brand.Text,
    focusedSelectedContainerColor = Color.White,
    focusedSelectedContentColor = Color.Black,
    pressedContainerColor = Color(0xFFDDDDDD),
    pressedContentColor = Color.Black,
)

private val rowShape @Composable get() = ListItemDefaults.shape(shape = RoundedCornerShape(12.dp))

@Composable
private fun TvLiveScreen(state: LiveState, now: Instant, actions: LiveActions, focusedForPreview: Channel?) {
    val selected = state.category ?: ChannelCategory.ALL
    val channels = state.visibleChannels(now)
    var focused by remember { mutableStateOf(focusedForPreview) }
    val hero = focused ?: channels.firstOrNull()

    Row(Modifier.fillMaxSize()) {
        // Sidebar, with the overscan-safe margin on its outer edge.
        Column(Modifier.width(320.dp).fillMaxHeight().background(Color(0xFF0B0B0D)).padding(start = 40.dp, end = 16.dp, top = 32.dp)) {
            Text("Flooded Stream", style = Type.Title2, color = Brand.Text)
            Spacer(Modifier.height(16.dp))
            SearchField(state.query, actions::setQuery, placeholder = "Search")
            Spacer(Modifier.height(12.dp))
            LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(vertical = 6.dp, horizontal = 4.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                items(state.categories(), key = { it.id }) { c ->
                    val icon = when (c.id) {
                        ChannelCategory.ALL -> Icons.Rounded.Tv
                        ChannelCategory.FAVORITES -> Icons.Rounded.Star
                        else -> Icons.Rounded.Folder
                    }
                    ListItem(
                        selected = c.id == selected && state.query.isBlank(),
                        onClick = { actions.setQuery(""); actions.openCategory(c.id) },
                        headlineContent = { Text(c.name, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Type.Callout) },
                        leadingContent = { Icon(icon, null, tint = androidx.tv.material3.LocalContentColor.current, modifier = Modifier.size(20.dp)) },
                        trailingContent = { Text(c.count.toString(), style = Type.Footnote) },
                        colors = rowColors(),
                        shape = rowShape,
                        scale = ListItemDefaults.scale(focusedScale = 1.02f),
                    )
                }
                item {
                    ListItem(
                        selected = false,
                        onClick = { actions.openSetup(true) },
                        headlineContent = { Text("Settings", style = Type.Callout) },
                        leadingContent = { Icon(Icons.Rounded.Settings, null, tint = androidx.tv.material3.LocalContentColor.current, modifier = Modifier.size(20.dp)) },
                        colors = rowColors(),
                        shape = rowShape,
                        modifier = Modifier.padding(top = 16.dp),
                    )
                }
            }
        }

        // Content: hero for the focused channel, then the channel list.
        Column(Modifier.weight(1f).fillMaxHeight()) {
            when {
                state.loading -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = Brand.Secondary) }
                state.error != null -> Column(Modifier.fillMaxSize().padding(48.dp), verticalArrangement = Arrangement.Center) {
                    Text("Couldn't load your channels", style = Type.Title1, color = Brand.Text)
                    Text(state.error, style = Type.Body, color = Brand.Secondary, modifier = Modifier.padding(top = 8.dp, bottom = 24.dp))
                    ListItem(selected = false, onClick = actions::reload, headlineContent = { Text("Try Again") }, colors = rowColors(), shape = rowShape, modifier = Modifier.width(260.dp))
                }
                else -> {
                    if (hero != null) Hero(hero, state, now)
                    LazyColumn(
                        Modifier.weight(1f),
                        contentPadding = PaddingValues(start = 32.dp, end = 48.dp, top = 8.dp, bottom = 27.dp),
                        verticalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        if (channels.isEmpty()) item { Text("No channels here.", style = Type.Body, color = Brand.Secondary, modifier = Modifier.padding(16.dp)) }
                        itemsIndexed(channels, key = { i, c -> "$i|${c.streamUrl}" }) { i, c ->
                            TvChannelRow(c, i + 1, state, now, isPreviewFocused = c == focusedForPreview,
                                onFocus = { focused = c }, onClick = { actions.play(channels, i) }, onLongClick = { actions.toggleFavorite(c) })
                        }
                    }
                }
            }
        }
    }
}

/** What's on the focused channel, large. */
@Composable
private fun Hero(channel: Channel, state: LiveState, now: Instant) {
    val programme = state.epg.now(channel, now)
    val next = state.epg.next(channel, now)
    Box(
        Modifier.fillMaxWidth().height(260.dp)
            .background(Brush.horizontalGradient(listOf(Color(0xFF14284A), Color(0xFF0A1220), Brand.Bg))),
    ) {
        Row(Modifier.fillMaxSize().padding(start = 40.dp, end = 48.dp, top = 32.dp, bottom = 20.dp), verticalAlignment = Alignment.CenterVertically) {
            ChannelLogo(channel, 132.dp, corner = 24.dp)
            Spacer(Modifier.width(28.dp))
            Column(Modifier.weight(1f)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    LiveBadge()
                    Spacer(Modifier.width(10.dp))
                    Text(channel.name, style = Type.Callout.copy(fontWeight = FontWeight.SemiBold), color = Brand.Secondary, maxLines = 1)
                }
                Spacer(Modifier.height(6.dp))
                Text(programme?.title ?: channel.name, style = Type.Title1.copy(fontSize = Type.LargeTitle.fontSize), color = Brand.Text, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (programme != null) {
                    Spacer(Modifier.height(6.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(programme.timeRange(), style = Type.Callout, color = Brand.Secondary)
                        Spacer(Modifier.width(14.dp))
                        ProgressLine(programme.progressAt(now), Modifier.width(110.dp), height = 4.dp)
                        Spacer(Modifier.width(10.dp))
                        Text(programme.remaining(now), style = Type.Callout, color = Brand.Secondary, maxLines = 1, softWrap = false)
                    }
                    programme.description?.let {
                        Spacer(Modifier.height(8.dp))
                        Text(it, style = Type.Callout, color = Brand.Secondary, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    }
                }
                if (next != null) {
                    Spacer(Modifier.height(6.dp))
                    Text("Up next: ${next.title}", style = Type.Callout, color = Brand.Tertiary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
        }
    }
}

@Composable
private fun TvChannelRow(
    channel: Channel,
    number: Int,
    state: LiveState,
    now: Instant,
    isPreviewFocused: Boolean,
    onFocus: () -> Unit,
    onClick: () -> Unit,
    onLongClick: () -> Unit,
) {
    val programme = state.epg.now(channel, now)
    val favorite = channel.streamUrl in state.favorites
    // In screenshots nothing has focus; draw the preview's "focused" row as selected instead.
    ListItem(
        selected = isPreviewFocused,
        onClick = onClick,
        onLongClick = onLongClick, // long-press OK toggles the favorite, like * on Roku
        modifier = Modifier.onFocusChanged { if (it.isFocused) onFocus() },
        colors = if (isPreviewFocused) ListItemDefaults.colors(selectedContainerColor = Color.White, selectedContentColor = Color.Black) else rowColors(),
        shape = rowShape,
        scale = ListItemDefaults.scale(focusedScale = 1.02f),
        leadingContent = { ChannelLogo(channel, 52.dp) },
        headlineContent = {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("$number", style = Type.Callout, modifier = Modifier.padding(end = 10.dp).alpha(0.5f))
                Text(channel.name, style = Type.Headline, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        },
        supportingContent = if (programme != null) {
            {
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(top = 2.dp)) {
                    Text(programme.title, style = Type.Subhead, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
                    Spacer(Modifier.width(12.dp))
                    ProgressLine(programme.progressAt(now), Modifier.width(64.dp))
                }
            }
        } else null,
        trailingContent = if (favorite) {
            { Icon(Icons.Rounded.Star, "Favorite", tint = Brand.Star, modifier = Modifier.size(22.dp)) }
        } else null,
    )
}
