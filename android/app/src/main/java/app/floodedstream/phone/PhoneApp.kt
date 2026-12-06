package app.floodedstream.phone

import android.app.Activity
import android.content.pm.ActivityInfo
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Star
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextField
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.floodedstream.AppViewModel
import app.floodedstream.LiveState
import app.floodedstream.core.Channel
import app.floodedstream.core.ChannelCategory
import app.floodedstream.ui.Brand
import app.floodedstream.ui.ChannelLogo
import app.floodedstream.ui.SetupScreen
import app.floodedstream.ui.VideoPlayer
import app.floodedstream.ui.rememberNow
import java.time.Instant

/** Phones and tablets: touch, a category list that opens into channels, full-screen landscape player. */
@Composable
fun PhoneApp(vm: AppViewModel) {
    val settings by vm.settings.collectAsStateWithLifecycle()
    val state by vm.state.collectAsStateWithLifecycle()
    val s = settings

    when {
        s == null -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
        state.showSetup -> {
            BackHandler(enabled = s.isConfigured) { vm.openSetup(false) }
            SetupScreen(
                initial = s,
                onSave = vm::saveSettings,
                onCancel = if (s.isConfigured) ({ vm.openSetup(false) }) else null,
                modifier = Modifier.fillMaxSize().statusBarsPadding(),
            )
        }
        state.playing != null -> PhonePlayer(vm, state)
        else -> LiveScreen(vm, state)
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun LiveScreen(vm: AppViewModel, state: LiveState) {
    val now by rememberNow()
    var searching by rememberSaveable { mutableStateOf(false) }
    val inList = state.category != null || state.query.isNotBlank()

    BackHandler(enabled = inList || searching) {
        if (searching) {
            searching = false
            vm.setQuery("")
        } else {
            vm.openCategory(null)
        }
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = {
                    if (searching) {
                        TextField(
                            value = state.query,
                            onValueChange = vm::setQuery,
                            placeholder = { Text("Channel or programme") },
                            singleLine = true,
                            modifier = Modifier.fillMaxWidth(),
                        )
                    } else {
                        Text(state.categoryName() ?: "Flooded Stream", maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                },
                navigationIcon = {
                    if (inList || searching) {
                        IconButton(onClick = {
                            searching = false
                            vm.setQuery("")
                            vm.openCategory(null)
                        }) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") }
                    }
                },
                actions = {
                    if (searching) {
                        IconButton(onClick = { searching = false; vm.setQuery("") }) { Icon(Icons.Filled.Close, "Close search") }
                    } else {
                        IconButton(onClick = { searching = true }) { Icon(Icons.Filled.Search, "Search") }
                    }
                    IconButton(onClick = { vm.openSetup() }) { Icon(Icons.Filled.Settings, "Settings") }
                },
            )
        },
    ) { padding ->
        Box(Modifier.padding(padding).fillMaxSize()) {
            when {
                state.loading -> CircularProgressIndicator(Modifier.align(Alignment.Center))
                state.error != null -> ErrorMessage(state.error, onRetry = vm::reload, onSettings = { vm.openSetup() })
                !inList -> CategoryList(state, onOpen = vm::openCategory)
                else -> {
                    val channels = state.visibleChannels(now)
                    ChannelList(state, channels, now, onPlay = { vm.play(channels, it) }, onFavorite = vm::toggleFavorite)
                }
            }
        }
    }
}

@Composable
private fun CategoryList(state: LiveState, onOpen: (String) -> Unit) {
    LazyColumn(Modifier.fillMaxSize()) {
        state.guideError?.let { item { Text(it, color = MaterialTheme.colorScheme.error, modifier = Modifier.padding(16.dp)) } }
        items(state.categories(), key = { it.id }) { c ->
            Row(
                Modifier.fillMaxWidth().clickable { onOpen(c.id) }.padding(horizontal = 16.dp, vertical = 14.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                if (c.id == ChannelCategory.FAVORITES) {
                    Icon(Icons.Filled.Star, null, tint = Brand.Star, modifier = Modifier.padding(end = 12.dp))
                }
                Text(c.name, Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
                Text(c.count.toString(), color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            HorizontalDivider(color = Brand.Line)
        }
    }
}

@Composable
private fun ChannelList(
    state: LiveState,
    channels: List<Channel>,
    now: Instant,
    onPlay: (Int) -> Unit,
    onFavorite: (Channel) -> Unit,
) {
    if (channels.isEmpty()) {
        Text("No channels here.", Modifier.padding(16.dp), color = MaterialTheme.colorScheme.onSurfaceVariant)
        return
    }
    LazyColumn(Modifier.fillMaxSize()) {
        itemsIndexed(channels, key = { i, c -> "$i|${c.streamUrl}" }) { i, c ->
            val programme = state.epg.now(c, now)
            Row(
                Modifier.fillMaxWidth().clickable { onPlay(i) }.padding(horizontal = 16.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                ChannelLogo(c.logoUrl, 44.dp)
                Spacer(Modifier.width(12.dp))
                Column(Modifier.weight(1f)) {
                    Text(c.name, style = MaterialTheme.typography.titleMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    if (programme != null) {
                        Text(programme.title, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        LinearProgressIndicator(
                            progress = { programme.progressAt(now) },
                            modifier = Modifier.fillMaxWidth().padding(top = 4.dp).height(3.dp),
                            trackColor = Brand.Raised,
                        )
                    }
                }
                IconButton(onClick = { onFavorite(c) }) {
                    val fav = c.streamUrl in state.favorites
                    Icon(Icons.Filled.Star, if (fav) "Remove favorite" else "Add favorite", tint = if (fav) Brand.Star else Brand.Line)
                }
            }
        }
    }
}

@Composable
private fun ErrorMessage(message: String, onRetry: () -> Unit, onSettings: () -> Unit) {
    Column(Modifier.fillMaxSize().padding(24.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text("Couldn't load the channels", style = MaterialTheme.typography.titleLarge)
        Text(message, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Button(onClick = onRetry) { Text("Try again") }
            Button(onClick = onSettings) { Text("Settings") }
        }
    }
}

@Composable
private fun PhonePlayer(vm: AppViewModel, state: LiveState) {
    val playing = state.playing ?: return
    val now by rememberNow()
    val activity = LocalContext.current as? Activity

    // Landscape while watching, back to whatever the user had afterwards.
    DisposableEffect(Unit) {
        val previous = activity?.requestedOrientation
        activity?.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
        onDispose { activity?.requestedOrientation = previous ?: ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED }
    }
    BackHandler { vm.stopPlaying() }

    Box(Modifier.fillMaxSize()) {
        VideoPlayer(playing.channel.streamUrl, showControls = true, modifier = Modifier.fillMaxSize())
        Row(
            Modifier.align(Alignment.TopStart).fillMaxWidth().padding(8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            IconButton(onClick = vm::stopPlaying) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back", tint = Color.White) }
            Column(Modifier.weight(1f)) {
                Text(playing.channel.name, color = Color.White, style = MaterialTheme.typography.titleMedium, maxLines = 1)
                state.epg.now(playing.channel, now)?.let {
                    Text(it.title, color = Color.White.copy(alpha = 0.8f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
            IconButton(onClick = { vm.step(-1) }) { Icon(Icons.Filled.KeyboardArrowUp, "Previous channel", tint = Color.White) }
            IconButton(onClick = { vm.step(1) }) { Icon(Icons.Filled.KeyboardArrowDown, "Next channel", tint = Color.White) }
        }
    }
}
