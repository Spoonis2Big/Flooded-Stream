package app.floodedstream.phone

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.floodedstream.VodSection
import app.floodedstream.VodState
import app.floodedstream.byCategory
import app.floodedstream.core.VodItem
import app.floodedstream.core.VodKind
import app.floodedstream.ui.GlassCircle
import app.floodedstream.ui.HeaderBar
import app.floodedstream.ui.PosterCard
import app.floodedstream.ui.SearchCapsule
import app.floodedstream.ui.SectionHeader
import app.floodedstream.ui.TitlePill

val VodKind.title: String get() = if (this == VodKind.Movie) "Movies" else "Series"

/** Movies or Series tab: continue watching, favorites, recently added, then one row per category. */
@Composable
fun VodHomeScreen(kind: VodKind, vod: VodState, ctx: PhoneContext) {
    LaunchedEffect(kind) { ctx.vod.loadVod(kind) }
    val section = vod.section(kind)
    val catalog = section.catalog
    val continueWatching = vod.continueWatching(kind)
    val byCategory = remember(catalog) { catalog?.items.orEmpty().byCategory() }
    val favorites = remember(catalog, vod.favorites) { catalog?.items.orEmpty().filter { vod.isFavorite(it) } }

    LazyColumn(Modifier.fillMaxSize()) {
        item(key = "header") {
            HeaderBar(start = { TitlePill(kind.title) }, end = { HeaderButtons(ctx) })
            SearchCapsule("", {}, Modifier.padding(horizontal = 18.dp, vertical = 6.dp), onClick = { ctx.push(Route.Search()) })
        }
        when {
            section.error != null -> item {
                MessageCard("Couldn't load ${kind.title.lowercase()}", section.error, actions = listOf("Settings" to { ctx.push(Route.Settings) }))
            }
            catalog == null -> item { LoadingBox() }
            catalog.items.isEmpty() -> item { MessageCard("No ${kind.title.lowercase()}", "Your provider doesn't list any ${kind.title.lowercase()}.") }
        }
        if (continueWatching.isNotEmpty()) {
            item(key = "continue") {
                SectionHeader("Continue watching")
                CardRow { items(continueWatching, key = { it.streamUrl }) { p -> VodContinueCard(p, ctx.cardWidth) { ctx.vod.resume(p) } } }
            }
        }
        if (favorites.isNotEmpty()) {
            item(key = "favorites") { PosterRow("My list", favorites, ctx, onViewAll = null) }
        }
        if (catalog != null && catalog.items.isNotEmpty()) {
            item(key = "recent") {
                PosterRow("Recently added", section.recentlyAdded(), ctx) { ctx.push(Route.VodGrid(kind, null, "Recently added")) }
            }
            items(catalog.categories.filter { byCategory[it.id].orEmpty().isNotEmpty() }, key = { "c" + it.id }) { c ->
                PosterRow(c.name, byCategory[c.id].orEmpty().take(20), ctx, onHide = { ctx.vod.hideVodCategory(kind, c.id) }) {
                    ctx.push(Route.VodGrid(kind, c.id, c.name))
                }
            }
        }
        item(key = "bottom") { Spacer(Modifier.height(BottomSpace)) }
    }
}

@Composable
private fun PosterRow(title: String, items: List<VodItem>, ctx: PhoneContext, onHide: (() -> Unit)? = null, onViewAll: (() -> Unit)?) {
    Column {
        SectionHeader(title, onViewAll = onViewAll, onLongClick = onHide)
        CardRow(spacing = 14.dp) {
            items(items, key = { it.kind.name + it.id }) { item -> PosterCard(item, caption(item), ctx.posterWidth, { ctx.vod.openDetails(item) }) }
        }
    }
}

fun caption(item: VodItem): String? = item.year?.toString()

/** Every title in a category (or recently added), as a poster grid with its own filter. */
@Composable
fun VodGridScreen(route: Route.VodGrid, vod: VodState, ctx: PhoneContext) {
    val section: VodSection = vod.section(route.kind)
    var query by rememberSaveable { mutableStateOf("") }
    val all = remember(section.catalog, route) {
        val items = section.catalog?.items.orEmpty()
        if (route.categoryId == null) section.recentlyAdded(200) else items.filter { it.inCategory(route.categoryId) }
    }
    val shown = if (query.isBlank()) all else all.filter { it.name.contains(query.trim(), ignoreCase = true) }
    val minCell: Dp = if (ctx.wide) 150.dp else 104.dp

    LazyVerticalGrid(
        GridCells.Adaptive(minCell),
        Modifier.fillMaxSize(),
        contentPadding = PaddingValues(start = 18.dp, end = 18.dp, bottom = BottomSpace / 2),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalArrangement = Arrangement.spacedBy(18.dp),
    ) {
        item(span = { GridItemSpan(maxLineSpan) }, key = "header") {
            Column {
                HeaderBar(horizontalPadding = 0.dp, start = {
                    GlassCircle(Icons.AutoMirrored.Rounded.ArrowBack, "Back", ctx.pop)
                    TitlePill(route.title)
                })
                SearchCapsule(query, { query = it }, Modifier.padding(vertical = 6.dp), placeholder = "Search ${route.title}")
            }
        }
        if (shown.isEmpty()) item(span = { GridItemSpan(maxLineSpan) }) { EmptyMessage(if (section.catalog == null) "Loading…" else "Nothing here.") }
        items(shown, key = { it.id }) { item -> PosterCard(item, caption(item), Dp.Unspecified, { ctx.vod.openDetails(item) }) }
    }
}
