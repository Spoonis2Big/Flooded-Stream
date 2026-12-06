package app.floodedstream.phone

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material.icons.rounded.Home
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material.icons.rounded.Tv
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.VerticalDivider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.floodedstream.LiveActions
import app.floodedstream.LiveState
import app.floodedstream.core.ChannelCategory
import app.floodedstream.data.SourceSettings
import app.floodedstream.ui.Brand
import app.floodedstream.ui.SearchField
import app.floodedstream.ui.SetupScreen
import app.floodedstream.ui.Type

private const val HOME = "__home"
private const val SETTINGS = "__settings"

/** Tablets: a sidebar (library and categories) beside the content, like a split view. */
@Composable
fun TabletLayout(state: LiveState, settings: SourceSettings, now: java.time.Instant, actions: LiveActions, initialPane: String = HOME) {
    var pane by rememberSaveable { mutableStateOf(initialPane) }
    val searching = state.query.isNotBlank()
    val current = if (searching) "" else if (pane == HOME || pane == SETTINGS) pane else state.category ?: ChannelCategory.ALL

    fun openCategory(id: String) {
        actions.setQuery("")
        actions.openCategory(id)
        pane = id
    }

    Row(Modifier.fillMaxSize()) {
        // Sidebar
        Column(Modifier.width(320.dp).fillMaxHeight().background(Color(0xFF0E0E10)).statusBarsPadding()) {
            Text("Flooded Stream", style = Type.Title1, color = Brand.Text, modifier = Modifier.padding(start = 20.dp, top = 16.dp, bottom = 12.dp))
            SearchField(state.query, actions::setQuery, Modifier.padding(horizontal = 16.dp))
            Spacer(Modifier.height(12.dp))
            LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(bottom = 24.dp)) {
                item { SidebarRow("Home", Icons.Rounded.Home, current == HOME) { actions.setQuery(""); pane = HOME } }
                item { SidebarHeader("Channels") }
                items(state.categories(), key = { it.id }) { c ->
                    val icon = when (c.id) {
                        ChannelCategory.ALL -> Icons.Rounded.Tv
                        ChannelCategory.FAVORITES -> Icons.Rounded.Star
                        else -> Icons.Rounded.Folder
                    }
                    SidebarRow(c.name, icon, current == c.id, count = c.count) { openCategory(c.id) }
                }
                item { SidebarHeader("App") }
                item { SidebarRow("Settings", Icons.Rounded.Settings, current == SETTINGS) { actions.setQuery(""); pane = SETTINGS } }
            }
        }
        VerticalDivider(thickness = 0.5.dp, color = Brand.Separator)

        // Content
        Box(Modifier.weight(1f).fillMaxHeight()) {
            when {
                searching -> {
                    val results = state.catalog.search(state.query, state.epg, now)
                    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 32.dp)) {
                        item { LargeTitle("Results", subtitle = "${results.size} channels") }
                        channelGroup(results, state, now, actions)
                    }
                }
                current == HOME -> HomeScreen(
                    state, now, actions, onSeeAll = ::openCategory,
                    modifier = Modifier.fillMaxSize().widthIn(max = 980.dp), columns = 3,
                )
                current == SETTINGS -> SetupScreen(
                    initial = settings,
                    onSave = { actions.saveSettings(it); openCategory(ChannelCategory.ALL) },
                    onCancel = null,
                    modifier = Modifier.fillMaxSize().statusBarsPadding().widthIn(max = 640.dp),
                )
                else -> {
                    val channels = state.catalog.channelsIn(current, state.favorites)
                    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 32.dp)) {
                        item { LargeTitle(state.categoryName() ?: "All channels", subtitle = "${channels.size} channels") }
                        state.error?.let { item { ErrorCard(it, actions) } }
                        if (channels.isEmpty() && state.error == null) item { EmptyMessage("No Channels", "Nothing in this category yet.") }
                        channelGroup(channels, state, now, actions)
                    }
                }
            }
        }
    }
}

@Composable
private fun SidebarHeader(text: String) {
    Text(text, style = Type.Title3.copy(fontWeight = FontWeight.Bold), color = Brand.Text, modifier = Modifier.padding(start = 20.dp, top = 22.dp, bottom = 6.dp))
}

@Composable
private fun SidebarRow(label: String, icon: ImageVector, selected: Boolean, count: Int? = null, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 10.dp, vertical = 1.dp).clip(RoundedCornerShape(10.dp))
            .background(if (selected) Brand.Accent else Color.Transparent)
            .clickable(onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(icon, null, tint = if (selected) Color.White else Brand.Accent, modifier = Modifier.size(22.dp))
        Spacer(Modifier.width(12.dp))
        Text(label, style = Type.Body, color = Brand.Text, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
        if (count != null) Text(count.toString(), style = Type.Subhead, color = if (selected) Color.White.copy(alpha = 0.8f) else Brand.Secondary)
    }
}
