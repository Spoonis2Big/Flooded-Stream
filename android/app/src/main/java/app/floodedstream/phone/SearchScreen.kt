package app.floodedstream.phone

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.floodedstream.LiveState
import app.floodedstream.VodState
import app.floodedstream.core.Channel
import app.floodedstream.core.VodItem
import app.floodedstream.core.VodKind
import app.floodedstream.ui.Brand
import app.floodedstream.ui.ChannelLogo
import app.floodedstream.ui.GlassCircle
import app.floodedstream.ui.HeaderBar
import app.floodedstream.ui.PosterCard
import app.floodedstream.ui.SearchCapsule
import app.floodedstream.ui.SectionHeader
import app.floodedstream.ui.Type
import app.floodedstream.ui.clock
import java.time.Instant

/** One search across channels, programmes on now, movies and series. */
@Composable
fun SearchScreen(state: LiveState, vod: VodState, now: Instant, ctx: PhoneContext, initialQuery: String = "") {
    var query by rememberSaveable { mutableStateOf(initialQuery) }
    val focus = remember { FocusRequester() }
    val inspection = LocalInspectionMode.current
    LaunchedEffect(Unit) {
        if (!inspection && query.isEmpty()) focus.requestFocus()
        if (vod.available) {
            ctx.vod.loadVod(VodKind.Movie)
            ctx.vod.loadVod(VodKind.Series)
        }
    }
    val q = query.trim()
    val channels = remember(q, state.catalog, state.epg) { if (q.length < 2) emptyList() else state.catalog.search(q, state.epg, now).take(40) }
    fun vodMatches(items: List<VodItem>?) = if (q.length < 2) emptyList() else items.orEmpty().filter { it.name.contains(q, ignoreCase = true) }.take(40)
    val movies = remember(q, vod.movies.catalog) { vodMatches(vod.movies.catalog?.items) }
    val series = remember(q, vod.series.catalog) { vodMatches(vod.series.catalog?.items) }

    LazyColumn(Modifier.fillMaxSize()) {
        item(key = "header") {
            HeaderBar(start = {
                GlassCircle(Icons.AutoMirrored.Rounded.ArrowBack, "Back", ctx.pop)
                SearchCapsule(query, { query = it }, Modifier.weight(1f).height(46.dp), placeholder = "Channels, movies and series", focusRequester = focus)
            })
        }
        when {
            q.length < 2 -> item { EmptyMessage("Search live channels, what's on now, movies and series.", Modifier.height(300.dp)) }
            channels.isEmpty() && movies.isEmpty() && series.isEmpty() -> item { EmptyMessage("No results for “$q”.", Modifier.height(300.dp)) }
        }
        if (movies.isNotEmpty()) item(key = "movies") { ResultRow("Movies", movies, ctx) }
        if (series.isNotEmpty()) item(key = "series") { ResultRow("Series", series, ctx) }
        if (channels.isNotEmpty()) {
            item(key = "channels") { SectionHeader("Channels") }
            itemsIndexed(channels, key = { _, c -> c.streamUrl }) { i, c -> ChannelResult(c, state, now) { ctx.live.play(channels, i) } }
        }
        item(key = "bottom") { Spacer(Modifier.height(40.dp)) }
    }
}

@Composable
private fun ResultRow(title: String, items: List<VodItem>, ctx: PhoneContext) {
    Column {
        SectionHeader(title)
        CardRow(spacing = 14.dp) { items(items, key = { it.id }) { PosterCard(it, caption(it), ctx.posterWidth * 0.82f, { ctx.vod.openDetails(it) }) } }
    }
}

@Composable
internal fun ChannelResult(channel: Channel, state: LiveState, now: Instant, onClick: () -> Unit) {
    val programme = state.epg.now(channel, now)
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 18.dp, vertical = 7.dp), verticalAlignment = Alignment.CenterVertically) {
        ChannelLogo(channel, 52.dp)
        Spacer(Modifier.width(14.dp))
        Column(Modifier.weight(1f)) {
            Text(channel.name, style = Type.Body, color = Brand.Text, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(
                programme?.let { "${it.start.clock()}  ${it.title}" } ?: (channel.group ?: ""),
                style = Type.Subhead, color = Brand.SectionGrey, maxLines = 1, overflow = TextOverflow.Ellipsis,
            )
        }
    }
}
