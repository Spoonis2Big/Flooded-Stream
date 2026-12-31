package app.floodedstream.tv

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.tv.material3.Text
import app.floodedstream.LiveActions
import app.floodedstream.LiveState
import app.floodedstream.VodActions
import app.floodedstream.VodState
import app.floodedstream.core.VodItem
import app.floodedstream.core.VodKind
import app.floodedstream.ui.Brand
import app.floodedstream.ui.SearchField
import app.floodedstream.ui.Type
import java.time.Instant

/** One search across live channels, programmes on now, movies and series. */
@Composable
fun TvSearch(query: String, onQuery: (String) -> Unit, state: LiveState, vod: VodState, now: Instant, live: LiveActions, vodActions: VodActions) {
    val q = query.trim()
    val searching = q.length >= 2
    // The libraries can be large: they are only fetched once something is searched for.
    LaunchedEffect(searching, vod.available) {
        if (searching && vod.available) VodKind.entries.forEach(vodActions::loadVod)
    }
    val channels = remember(q, state.catalog, state.epg, now) { if (searching) state.catalog.search(q, state.epg, now).take(40) else emptyList() }
    val movies = remember(q, vod.movies.catalog) { if (searching) vod.movies.search(q) else emptyList() }
    val series = remember(q, vod.series.catalog) { if (searching) vod.series.search(q) else emptyList() }
    val loading = vod.movies.loading || vod.series.loading

    Column(Modifier.fillMaxSize().padding(top = 96.dp)) {
        SearchField(query, onQuery, Modifier.padding(horizontal = TvSide).width(520.dp), placeholder = if (vod.available) "Channels, movies and series" else "Channels and what's on now")
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(bottom = 27.dp)) {
            if (!searching) message(if (vod.available) "Search live channels, what's on now, movies and series." else "Search live channels and what's on now.")
            else if (loading) message("Searching movies and series…")
            else if (channels.isEmpty() && movies.isEmpty() && series.isEmpty()) message("No results for “$q”.")
            if (searching) listOf("movies" to vod.movies.error, "series" to vod.series.error).forEach { (what, error) ->
                if (error != null) message("Couldn't search $what: $error")
            }
            posters("Movies", movies, vodActions)
            posters("Series", series, vodActions)
            if (channels.isNotEmpty()) {
                item("channels") { TvSectionTitle("Channels") }
                itemsIndexed(channels, key = { _, c -> c.streamUrl }) { i, c ->
                    TvChannelRow(c, i + 1, state, now, Modifier.padding(horizontal = TvSide, vertical = 3.dp),
                        onFocus = {}, onClick = { live.play(channels, i) }, onLongClick = { live.toggleFavorite(c) })
                }
            }
        }
    }
}

private fun LazyListScope.message(text: String) = item {
    Text(text, style = Type.Body, color = Brand.Secondary, modifier = Modifier.padding(start = TvSide, top = 20.dp))
}

private fun LazyListScope.posters(title: String, found: List<VodItem>, actions: VodActions) {
    if (found.isEmpty()) return
    item(title) {
        TvSectionTitle(title)
        TvRow { items(found, key = { it.id }) { TvPosterCard(it, 116.dp, { actions.openDetails(it) }, onFocus = {}) } }
    }
}
