package app.floodedstream.tv

import androidx.activity.compose.BackHandler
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
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Star
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.OutlinedTextField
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.tv.material3.ListItem
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import app.floodedstream.AppViewModel
import app.floodedstream.LiveState
import app.floodedstream.core.ChannelCategory
import app.floodedstream.ui.Brand
import app.floodedstream.ui.ChannelLogo
import app.floodedstream.ui.SetupScreen
import app.floodedstream.ui.VideoPlayer
import app.floodedstream.ui.rememberNow
import kotlinx.coroutines.delay

/**
 * Android TV, Google TV and Fire TV: D-pad focus, categories and channels side by side (like the Roku app),
 * and a full-screen player where Up / Down and the remote's channel keys change channel.
 */
@Composable
fun TvApp(vm: AppViewModel) {
    val settings by vm.settings.collectAsStateWithLifecycle()
    val state by vm.state.collectAsStateWithLifecycle()
    val s = settings

    Box(Modifier.fillMaxSize().background(Brand.Bg)) {
        when {
            s == null -> CircularProgressIndicator(Modifier.align(Alignment.Center))
            state.showSetup -> {
                BackHandler(enabled = s.isConfigured) { vm.openSetup(false) }
                SetupScreen(
                    initial = s,
                    onSave = vm::saveSettings,
                    onCancel = if (s.isConfigured) ({ vm.openSetup(false) }) else null,
                    modifier = Modifier.align(Alignment.Center).widthIn(max = 720.dp),
                )
            }
            state.playing != null -> TvPlayer(vm, state)
            else -> TvLiveScreen(vm, state)
        }
    }
}

@Composable
private fun TvLiveScreen(vm: AppViewModel, state: LiveState) {
    val now by rememberNow()
    val selected = state.category ?: ChannelCategory.ALL

    // Overscan-safe margins: TVs may crop the outer 5% of the picture.
    Row(Modifier.fillMaxSize().padding(horizontal = 48.dp, vertical = 27.dp)) {
        Column(Modifier.width(300.dp).fillMaxHeight()) {
            Text("Flooded Stream", style = MaterialTheme.typography.headlineSmall, color = Brand.Text)
            Spacer(Modifier.height(12.dp))
            OutlinedTextField(
                value = state.query,
                onValueChange = vm::setQuery,
                label = { androidx.compose.material3.Text("Search") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth(),
            )
            Spacer(Modifier.height(8.dp))
            LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(vertical = 4.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                items(state.categories(), key = { it.id }) { c ->
                    ListItem(
                        selected = c.id == selected && state.query.isBlank(),
                        onClick = { vm.setQuery(""); vm.openCategory(c.id) },
                        headlineContent = { Text(c.name, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                        trailingContent = { Text(c.count.toString()) },
                    )
                }
                item {
                    ListItem(
                        selected = false,
                        onClick = { vm.openSetup() },
                        headlineContent = { Text("Settings") },
                        leadingContent = { Icon(Icons.Filled.Settings, null) },
                    )
                }
            }
        }

        Spacer(Modifier.width(24.dp))

        Box(Modifier.weight(1f).fillMaxHeight()) {
            when {
                state.loading -> CircularProgressIndicator(Modifier.align(Alignment.Center))
                state.error != null -> Column(Modifier.align(Alignment.Center), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text("Couldn't load the channels", style = MaterialTheme.typography.titleLarge, color = Brand.Text)
                    Text(state.error, color = Brand.Muted)
                    Spacer(Modifier.height(16.dp))
                    ListItem(selected = false, onClick = vm::reload, headlineContent = { Text("Try again") }, modifier = Modifier.width(240.dp))
                }
                else -> {
                    val channels = state.visibleChannels(now)
                    LazyColumn(contentPadding = PaddingValues(vertical = 4.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        state.guideError?.let { item { Text(it, color = Brand.Muted) } }
                        if (channels.isEmpty()) item { Text("No channels here.", color = Brand.Muted) }
                        itemsIndexed(channels, key = { i, c -> "$i|${c.streamUrl}" }) { i, c ->
                            val programme = state.epg.now(c, now)
                            ListItem(
                                selected = false,
                                onClick = { vm.play(channels, i) },
                                onLongClick = { vm.toggleFavorite(c) }, // long-press OK, like * on Roku
                                leadingContent = { ChannelLogo(c.logoUrl, 48.dp) },
                                headlineContent = { Text("${i + 1}  ${c.name}", maxLines = 1, overflow = TextOverflow.Ellipsis) },
                                supportingContent = if (programme != null) {
                                    {
                                        Column {
                                            Text(programme.title, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                            LinearProgressIndicator(
                                                progress = { programme.progressAt(now) },
                                                modifier = Modifier.fillMaxWidth(0.6f).padding(top = 4.dp).height(3.dp),
                                                trackColor = Brand.Raised,
                                            )
                                        }
                                    }
                                } else null,
                                trailingContent = if (c.streamUrl in state.favorites) {
                                    { Icon(Icons.Filled.Star, "Favorite", tint = Brand.Star) }
                                } else null,
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun TvPlayer(vm: AppViewModel, state: LiveState) {
    val playing = state.playing ?: return
    val now by rememberNow()
    val focus = remember { FocusRequester() }
    var showBanner by remember { mutableStateOf(true) }

    BackHandler { vm.stopPlaying() }
    LaunchedEffect(Unit) { focus.requestFocus() }
    // The banner shows on every channel change and hides after 5 s.
    LaunchedEffect(playing.index, showBanner) {
        if (showBanner) {
            delay(5_000)
            showBanner = false
        }
    }

    Box(
        Modifier.fillMaxSize()
            .focusRequester(focus)
            .onKeyEvent { e ->
                if (e.type != KeyEventType.KeyDown) return@onKeyEvent false
                when (e.key) {
                    Key.DirectionUp, Key.ChannelUp -> { vm.step(-1); showBanner = true; true }
                    Key.DirectionDown, Key.ChannelDown -> { vm.step(1); showBanner = true; true }
                    Key.DirectionCenter, Key.Enter, Key.Info -> { showBanner = !showBanner; true }
                    else -> false
                }
            }
            .focusable(),
    ) {
        VideoPlayer(playing.channel.streamUrl, showControls = false, modifier = Modifier.fillMaxSize())

        if (showBanner) {
            val current = state.epg.now(playing.channel, now)
            val next = state.epg.next(playing.channel, now)
            Row(
                Modifier.align(Alignment.BottomCenter)
                    .padding(horizontal = 48.dp, vertical = 27.dp)
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(12.dp))
                    .background(Color(0xE6171A21))
                    .padding(20.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                ChannelLogo(playing.channel.logoUrl, 72.dp)
                Spacer(Modifier.size(20.dp))
                Column(Modifier.weight(1f)) {
                    Text("${playing.index + 1}  ${playing.channel.name}", style = MaterialTheme.typography.titleLarge, color = Brand.Text)
                    if (current != null) {
                        Text("Now: ${current.title}", color = Brand.Text, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        LinearProgressIndicator(
                            progress = { current.progressAt(now) },
                            modifier = Modifier.fillMaxWidth().padding(vertical = 6.dp).height(4.dp),
                            trackColor = Brand.Raised,
                        )
                    }
                    if (next != null) Text("Next: ${next.title}", color = Brand.Muted, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text("▲ ▼ change channel   OK info   Back list", color = Brand.Muted, style = MaterialTheme.typography.bodySmall)
                }
            }
        }
    }
}
