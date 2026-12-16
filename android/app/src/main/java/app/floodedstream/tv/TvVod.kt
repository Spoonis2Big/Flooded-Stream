package app.floodedstream.tv

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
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
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.FavoriteBorder
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Replay
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Text
import app.floodedstream.DetailsState
import app.floodedstream.VodActions
import app.floodedstream.VodState
import app.floodedstream.byCategory
import app.floodedstream.core.Episode
import app.floodedstream.core.VodItem
import app.floodedstream.core.VodKind
import app.floodedstream.ui.Brand
import app.floodedstream.ui.PosterImage
import app.floodedstream.ui.ProgressLine
import app.floodedstream.ui.Type
import java.util.Locale

/** Movies or Series: the focused title described at the top, then rows (continue watching, my list, recent, categories). */
@Composable
fun TvBrowse(kind: VodKind, vod: VodState, actions: VodActions, focusContent: Boolean) {
    LaunchedEffect(kind) { actions.loadVod(kind) }
    val section = vod.section(kind)
    val catalog = section.catalog
    val progress = vod.continueWatching(kind)
    val byCategory = remember(catalog) { catalog?.items.orEmpty().byCategory() }
    val favorites = remember(catalog, vod.favorites) { catalog?.items.orEmpty().filter { vod.isFavorite(it) } }
    var featured by remember(kind) { mutableStateOf<Featured?>(null) }
    val first = remember { FocusRequester() }
    LaunchedEffect(focusContent, catalog != null) { if (focusContent && catalog != null) runCatching { first.requestFocus() } }

    when {
        section.error != null -> { TvMessage("Couldn't load ${kind.name.lowercase()}s", section.error); return }
        catalog == null -> { Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = Brand.Secondary) }; return }
        catalog.items.isEmpty() -> { TvMessage("Nothing here", "Your provider doesn't list any."); return }
    }
    // Rows: title, items, and the category a row shows (holding OK on one of its posters hides that category).
    val rows = buildList {
        if (favorites.isNotEmpty()) add(Triple("My list", favorites, null))
        add(Triple("Recently added", section.recentlyAdded(30), null))
        catalog.categories.forEach { c -> byCategory[c.id]?.takeIf { it.isNotEmpty() }?.let { add(Triple(c.name, it.take(30), c.id)) } }
    }
    val default = rows.firstOrNull()?.second?.firstOrNull()?.let { Featured.Vod(it) }

    Column(Modifier.fillMaxSize()) {
        FeatureHero(featured ?: default, app.floodedstream.LiveState(), java.time.Instant.EPOCH, Modifier.fillMaxWidth().height(220.dp))
        LazyColumn(Modifier.fillMaxWidth().weight(1f)) {
            if (progress.isNotEmpty()) {
                item("continue") {
                    TvSectionTitle("Continue watching")
                    TvRow {
                        itemsIndexed(progress, key = { _, p -> p.streamUrl }) { i, p ->
                            Box(if (i == 0) Modifier.focusRequester(first) else Modifier) {
                                TvProgressCard(p, 216.dp, { actions.resume(p) }, { featured = Featured.Progress(p) })
                            }
                        }
                    }
                }
            }
            itemsIndexed(rows, key = { _, r -> r.third ?: r.first }) { rowIndex, (title, items, categoryId) ->
                TvSectionTitle(if (categoryId != null && rowIndex == rows.indexOfFirst { it.third != null }) "$title   ·   hold OK to hide a category" else title)
                TvRow {
                    itemsIndexed(items, key = { _, it -> it.id }) { i, item ->
                        val mod = if (progress.isEmpty() && rowIndex == 0 && i == 0) Modifier.focusRequester(first) else Modifier
                        Box(mod) {
                            TvPosterCard(item, 116.dp, { actions.openDetails(item) }, { featured = Featured.Vod(item) },
                                onLongClick = categoryId?.let { id -> { actions.hideVodCategory(kind, id) } })
                        }
                    }
                }
            }
            item { Spacer(Modifier.height(27.dp)) }
        }
    }
}

/** A movie or series: backdrop fading into black, title, facts, Play / Resume, plot, and seasons with episodes. */
@Composable
fun TvDetails(state: DetailsState, vod: VodState, actions: VodActions) {
    BackHandler { actions.closeDetails() }
    val item = state.item
    val d = state.details
    val play = remember { FocusRequester() }
    val seasons = d.seasons
    var seasonIndex by remember(item.id, seasons.size) {
        val last = vod.progress.firstOrNull { it.kind == VodKind.Series && it.itemId == item.id }
        mutableIntStateOf(seasons.indexOfFirst { s -> s.episodes.any { it.streamUrl == last?.streamUrl } }.coerceAtLeast(0))
    }
    val episodes = seasons.getOrNull(seasonIndex)?.episodes.orEmpty()
    val lastEpisode = vod.progress.firstOrNull { it.kind == VodKind.Series && it.itemId == item.id }
    val resumeEpisode = seasons.flatMap { it.episodes }.firstOrNull { it.streamUrl == lastEpisode?.streamUrl && lastEpisode.resumable }
    val movieProgress = vod.progressFor(item.streamUrl)?.takeIf { it.resumable }
    LaunchedEffect(item.id, state.loading) { runCatching { play.requestFocus() } }

    Box(Modifier.fillMaxSize().background(Color.Black)) {
        Row(Modifier.fillMaxSize()) {
            Spacer(Modifier.weight(0.35f))
            Box(Modifier.weight(0.65f).fillMaxHeight()) {
                PosterImage(d.backdropUrl ?: item.posterUrl, item.name, Modifier.fillMaxSize(), alignment = Alignment.TopCenter, showTitle = false)
                Box(Modifier.fillMaxSize().background(Brush.horizontalGradient(0f to Color.Black, 0.5f to Color(0x66000000), 1f to Color.Transparent)))
                Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.45f to Color.Transparent, 1f to Color.Black)))
            }
        }
        LazyColumn(Modifier.fillMaxSize()) {
            item("head") {
                Column(Modifier.fillMaxWidth(0.6f).padding(start = TvSide, top = 40.dp)) {
                    Text(item.name, style = Type.LargeTitle.copy(fontSize = 40.sp, lineHeight = 44.sp), color = Color.White, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    Spacer(Modifier.height(10.dp))
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        item.rating?.takeIf { it > 0 }?.let { r ->
                            Row(Modifier.clip(RoundedCornerShape(8.dp)).background(Color.White.copy(alpha = 0.16f)).padding(horizontal = 8.dp, vertical = 3.dp), verticalAlignment = Alignment.CenterVertically) {
                                Icon(Icons.Rounded.Star, null, tint = Brand.Star, modifier = Modifier.size(15.dp))
                                Spacer(Modifier.width(4.dp))
                                Text(String.format(Locale.ROOT, "%.1f", r), style = Type.Footnote.copy(fontWeight = FontWeight.SemiBold), color = Color.White)
                            }
                        }
                        val facts = listOfNotNull(item.year?.toString(), d.duration?.takeIf { it.isNotBlank() }, d.genre?.takeIf { it.isNotBlank() }).joinToString("  ·  ")
                        if (facts.isNotEmpty()) Text(facts, style = Type.Callout, color = Brand.Secondary, maxLines = 1)
                    }
                    Spacer(Modifier.height(14.dp))
                    d.plot?.takeIf { it.isNotBlank() }?.let { Text(it.trim(), style = Type.Callout, color = Color.White.copy(alpha = 0.85f), maxLines = 4, overflow = TextOverflow.Ellipsis) }
                    d.cast?.takeIf { it.isNotBlank() }?.let { Text("Cast: $it", style = Type.Footnote, color = Brand.SectionGrey, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 8.dp)) }
                    Spacer(Modifier.height(20.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
                        val focusMod = Modifier.focusRequester(play)
                        when {
                            item.kind == VodKind.Movie && item.streamUrl != null -> {
                                if (movieProgress != null) {
                                    TvButton("Resume from ${formatTime(movieProgress.positionMs)}", Icons.Rounded.PlayArrow, { actions.playMovie(item) }, focusMod, primary = true)
                                    TvButton("From the start", Icons.Rounded.Replay, { actions.playMovie(item, fromStart = true) })
                                } else {
                                    TvButton("Play", Icons.Rounded.PlayArrow, { actions.playMovie(item) }, focusMod, primary = true)
                                }
                            }
                            item.kind == VodKind.Series && seasons.isNotEmpty() -> {
                                val target: Episode = resumeEpisode ?: seasons.first().episodes.first()
                                val label = if (resumeEpisode != null) "Resume S${target.season}: E${target.number}" else "Play S${target.season}: E${target.number}"
                                TvButton(label, Icons.Rounded.PlayArrow, { actions.playEpisode(item, target) }, focusMod, primary = true)
                            }
                            state.loading -> CircularProgressIndicator(color = Brand.Secondary, modifier = Modifier.size(28.dp))
                        }
                        val fav = vod.isFavorite(item)
                        TvButton(if (fav) "In my list" else "My list", if (fav) Icons.Rounded.Favorite else Icons.Rounded.FavoriteBorder, { actions.toggleVodFavorite(item) },
                            if (item.kind == VodKind.Series && seasons.isEmpty() && !state.loading) Modifier.focusRequester(play) else Modifier)
                    }
                    state.error?.let { Text("Couldn't load details: $it", style = Type.Footnote, color = Brand.Secondary, modifier = Modifier.padding(top = 10.dp)) }
                    state.notice?.let { Text(it, style = Type.Footnote, color = Brand.Tertiary, modifier = Modifier.padding(top = 10.dp)) }
                }
            }
            if (seasons.isNotEmpty()) {
                item("seasons") {
                    androidx.compose.foundation.lazy.LazyRow(
                        contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = TvSide, vertical = 14.dp),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        itemsIndexed(seasons) { i, s ->
                            FocusPill({ seasonIndex = i }, selected = i == seasonIndex, idle = Brand.Glass, onFocus = { seasonIndex = i }) {
                                Text(s.name, style = Type.Subhead.copy(fontWeight = FontWeight.SemiBold), modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp))
                            }
                        }
                    }
                }
                item("episodes") {
                    TvRow {
                        items(episodes, key = { it.id }) { ep ->
                            val p = vod.progressFor(ep.streamUrl)
                            Column(Modifier.width(230.dp)) {
                                FocusCard({ actions.playEpisode(item, ep) }, Modifier.fillMaxWidth().aspectRatio(16f / 9f)) {
                                    PosterImage(ep.imageUrl ?: item.posterUrl, "E${ep.number}", Modifier.fillMaxSize(), alignment = Alignment.TopCenter)
                                    if (p != null && p.fraction > 0.01f) {
                                        ProgressLine(p.fraction, Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(8.dp), color = Color.White, track = Color.White.copy(alpha = 0.3f), height = 4.dp)
                                    }
                                }
                                Spacer(Modifier.height(8.dp))
                                Text("${ep.number}. ${ep.title}", style = Type.Footnote.copy(fontSize = 14.sp, fontWeight = FontWeight.Medium), color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                Text(listOfNotNull(ep.label, ep.duration).joinToString("  ·  "), style = Type.Caption, color = Brand.SectionGrey, maxLines = 1)
                            }
                        }
                    }
                }
            }
            item { Spacer(Modifier.height(27.dp)) }
        }
    }
}

fun formatTime(ms: Long): String {
    val total = (ms / 1000).coerceAtLeast(0)
    val h = total / 3600
    val m = (total % 3600) / 60
    val s = total % 60
    return if (h > 0) String.format(Locale.ROOT, "%d:%02d:%02d", h, m, s) else String.format(Locale.ROOT, "%d:%02d", m, s)
}

