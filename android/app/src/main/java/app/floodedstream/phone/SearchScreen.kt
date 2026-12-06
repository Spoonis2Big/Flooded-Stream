package app.floodedstream.phone

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.layout.Spacer
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import app.floodedstream.LiveActions
import app.floodedstream.LiveState
import app.floodedstream.ui.Brand
import app.floodedstream.ui.SearchField
import app.floodedstream.ui.Type
import java.time.Instant

@Composable
fun SearchScreen(state: LiveState, now: Instant, actions: LiveActions, modifier: Modifier = Modifier) {
    val results = if (state.query.isBlank()) emptyList() else state.catalog.search(state.query, state.epg, now)
    LazyColumn(modifier, contentPadding = PaddingValues(bottom = TabBarHeight + 32.dp)) {
        item { LargeTitle("Search") }
        item { SearchField(state.query, actions::setQuery, Modifier.padding(horizontal = 16.dp)) }
        item { Spacer(Modifier.height(16.dp)) }
        when {
            state.query.isBlank() -> item {
                EmptyMessage("Find a Channel", "Search by channel name, or by what's on now.", Modifier.padding(top = 40.dp))
            }
            results.isEmpty() -> item { EmptyMessage("No Results", "Nothing matches “${state.query.trim()}”.", Modifier.padding(top = 40.dp)) }
            else -> {
                item {
                    Text(
                        "${results.size} ${if (results.size == 1) "channel" else "channels"}".uppercase(),
                        style = Type.Footnote, color = Brand.Secondary,
                        modifier = Modifier.fillMaxWidth().padding(start = 32.dp, bottom = 7.dp),
                    )
                }
                channelGroup(results, state, now, actions)
            }
        }
    }
}
