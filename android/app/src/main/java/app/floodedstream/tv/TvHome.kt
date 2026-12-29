package app.floodedstream.tv

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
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
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Text
import app.floodedstream.LiveActions
import app.floodedstream.LiveState
import app.floodedstream.VodActions
import app.floodedstream.VodState
import app.floodedstream.core.Channel
import app.floodedstream.core.VodItem
import app.floodedstream.core.VodKind
import app.floodedstream.data.WatchProgress
import app.floodedstream.ui.Brand
import app.floodedstream.ui.LogoArea
import app.floodedstream.ui.PosterImage
import app.floodedstream.ui.Type
import app.floodedstream.ui.guideColors
import app.floodedstream.ui.timeRange
import java.time.Instant

/** What the large panel at the top describes: the focused card. */
sealed interface Featured {
    data class Vod(val item: VodItem) : Featured
    data class Progress(val p: WatchProgress) : Featured
    data class Live(val channel: Channel) : Featured
}

private val CardWide: Dp = 216.dp
private val CardPoster: Dp = 116.dp

@Composable
fun TvHome(state: LiveState, vod: VodState, now: Instant, live: LiveActions, vodActions: VodActions, focusContent: Boolean) {
    LaunchedEffect(vod.available) {
        if (vod.available) {
            vodActions.loadVod(VodKind.Movie)
            vodActions.loadVod(VodKind.Series)
        }
    }
    val recents = state.recentChannels()
    val favorites = state.favoriteChannels()
    val progress = vod.continueWatching()
    val movies = remember(vod.movies) { vod.movies.recentlyAdded(20) }
    val series = remember(vod.series) { vod.series.recentlyAdded(20) }
    val default = remember(movies, series, recents, state.catalog) {
        (movies + series).maxByOrNull { it.added ?: Instant.EPOCH }?.let { Featured.Vod(it) }
            ?: (recents + favorites + state.catalog.channels).firstOrNull()?.let { Featured.Live(it) }
    }
    var featured by remember { mutableStateOf<Featured?>(null) }
    val first = remember { FocusRequester() }
    LaunchedEffect(focusContent) { if (focusContent) runCatching { first.requestFocus() } }

    if (state.error != null && state.catalog.channels.isEmpty()) {
        TvMessage("Couldn't load your channels", state.error, "Try again" to live::reload)
        return
    }
    Column(Modifier.fillMaxSize()) {
        FeatureHero(featured ?: default, state, now, Modifier.fillMaxWidth().height(250.dp))
        LazyColumn(Modifier.fillMaxWidth().weight(1f)) {
            var firstUsed = false
            fun firstMod(): Modifier = if (!firstUsed) { firstUsed = true; Modifier.focusRequester(first) } else Modifier
            if (progress.isNotEmpty() || recents.isNotEmpty()) {
                val mod = firstMod()
                item("continue") {
                    TvSectionTitle("Continue watching")
                    TvRow {
                        itemsIndexed(progress, key = { _, p -> "v" + p.streamUrl }) { i, p ->
                            Box(if (i == 0) mod else Modifier) { TvProgressCard(p, CardWide, { vodActions.resume(p) }, { featured = Featured.Progress(p) }) }
                        }
                        itemsIndexed(recents, key = { _, c -> "c" + c.streamUrl }) { i, c ->
                            Box(if (i == 0 && progress.isEmpty()) mod else Modifier) {
                                TvChannelCard(c, state.epg, now, CardWide, { live.play(recents, i) }, { featured = Featured.Live(c) })
                            }
                        }
                    }
                }
            }
            if (favorites.isNotEmpty()) {
                val mod = firstMod()
                item("favorites") {
                    TvSectionTitle("Favorite channels")
                    TvRow {
                        itemsIndexed(favorites, key = { _, c -> c.streamUrl }) { i, c ->
                            Box(if (i == 0) mod else Modifier) {
                                TvChannelCard(c, state.epg, now, CardWide, { live.play(favorites, i) }, { featured = Featured.Live(c) }, onLongClick = { live.toggleFavorite(c) })
                            }
                        }
                    }
                }
            }
            listOf("Recently added movies" to movies, "Recently added series" to series).forEach { (title, items) ->
                if (items.isNotEmpty()) {
                    val mod = firstMod()
                    item(title) {
                        TvSectionTitle(title)
                        TvRow {
                            itemsIndexed(items, key = { _, it -> it.id }) { i, it ->
                                Box(if (i == 0) mod else Modifier) { TvPosterCard(it, CardPoster, { vodActions.openDetails(it) }, { featured = Featured.Vod(it) }) }
                            }
                        }
                    }
                }
            }
            if (!firstUsed && state.loading) item { TvSectionTitle("Loading your channels…") }
            item { Spacer(Modifier.height(27.dp)) }
        }
    }
}

/**
 * Large panel for the focused item: artwork on the right fading into black, title, details and description on
 * the left, under the section tabs.
 */
@Composable
fun FeatureHero(featured: Featured?, state: LiveState, now: Instant, modifier: Modifier) {
    Box(modifier) {
        when (featured) {
            is Featured.Vod -> Artwork { PosterImage(featured.item.posterUrl, featured.item.name, Modifier.fillMaxSize(), alignment = Alignment.TopCenter, showTitle = false) }
            is Featured.Progress -> Artwork { PosterImage(featured.p.posterUrl, featured.p.title, Modifier.fillMaxSize(), alignment = Alignment.TopCenter, showTitle = false) }
            is Featured.Live -> {
                val (tint, _) = guideColors(featured.channel)
                Artwork(Modifier.background(Brush.linearGradient(listOf(tint, Color.Black)))) {
                    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                        LogoArea(featured.channel, Modifier.size(220.dp, 124.dp).clip(RoundedCornerShape(20.dp)), initialsSize = 40.sp, padding = 18.dp)
                    }
                }
            }
            null -> {}
        }
        Column(Modifier.align(Alignment.BottomStart).fillMaxWidth(0.56f).padding(start = TvSide, bottom = 8.dp)) {
            when (featured) {
                is Featured.Vod -> HeroText(
                    if (featured.item.kind == VodKind.Movie) "Movie" else "Series", featured.item.name,
                    listOfNotNull(featured.item.year?.toString(), featured.item.ratingText).joinToString("  ·  "), null,
                )
                is Featured.Progress -> HeroText("Continue watching", featured.p.title, featured.p.subtitle.orEmpty(), null)
                is Featured.Live -> {
                    val p = state.epg.now(featured.channel, now)
                    val next = state.epg.next(featured.channel, now)
                    HeroText(
                        "LIVE  ·  ${featured.channel.name}", p?.title ?: featured.channel.name,
                        listOfNotNull(p?.timeRange(), next?.let { "Next: ${it.title}" }).joinToString("  ·  "), p?.description,
                    )
                }
                null -> {}
            }
        }
    }
}

@Composable
private fun Artwork(modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    Row(Modifier.fillMaxSize()) {
        Spacer(Modifier.weight(0.38f))
        Box(Modifier.weight(0.62f).fillMaxHeight().then(modifier)) {
            content()
            Box(Modifier.fillMaxSize().background(Brush.horizontalGradient(0f to Color.Black, 0.45f to Color.Transparent)))
            Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0f to Color(0x99000000), 0.3f to Color.Transparent, 0.65f to Color.Transparent, 1f to Color.Black)))
        }
    }
}

@Composable
private fun HeroText(label: String, title: String, meta: String, description: String?) {
    Text(label.uppercase(), style = Type.Caption.copy(letterSpacing = 1.sp), color = Brand.SectionGrey, maxLines = 1)
    Spacer(Modifier.height(4.dp))
    Text(title, style = Type.LargeTitle, color = Color.White, maxLines = 2, overflow = TextOverflow.Ellipsis)
    if (meta.isNotBlank()) {
        Spacer(Modifier.height(6.dp))
        Text(meta, style = Type.Callout.copy(fontWeight = FontWeight.Medium), color = Brand.Secondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
    if (description != null) {
        Spacer(Modifier.height(6.dp))
        Text(description, style = Type.Footnote, color = Brand.Secondary, maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}

