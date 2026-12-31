package app.floodedstream.phone

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import app.floodedstream.ui.Brand
import app.floodedstream.ui.Type
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import app.floodedstream.LiveState
import app.floodedstream.core.ChannelCategory
import app.floodedstream.ui.CategoryTile
import app.floodedstream.ui.FavoriteChannelCard
import app.floodedstream.ui.GuidePreviewRow
import app.floodedstream.ui.HeaderBar
import app.floodedstream.ui.SearchCapsule
import app.floodedstream.ui.SectionHeader
import app.floodedstream.ui.TitlePill
import java.time.Instant

@Composable
fun LiveTvScreen(state: LiveState, now: Instant, ctx: PhoneContext) {
    val recents = state.recentChannels()
    val favorites = state.favoriteChannels()
    val preview = (favorites.asSequence() + recents + state.catalog.channels).distinctBy { it.streamUrl }.take(4).toList()
    val categories = state.categories()
    val columns = ctx.columns

    LazyColumn(Modifier.fillMaxSize()) {
        item(key = "header") {
            HeaderBar(start = { TitlePill("Live TV") }, end = { HeaderButtons(ctx) })
            SearchCapsule("", {}, Modifier.padding(horizontal = 18.dp, vertical = 6.dp), placeholder = "Channels and programs", onClick = { ctx.push(Route.Search()) })
        }
        when {
            state.loading && state.catalog.channels.isEmpty() -> item { LoadingBox() }
            state.error != null -> item {
                MessageCard("Couldn't load your channels", state.error, actions = listOf("Try again" to ctx.live::reload, "Settings" to { ctx.push(Route.Settings) }))
            }
        }
        if (recents.isNotEmpty()) {
            item(key = "continue") {
                SectionHeader("Continue watching")
                CardRow {
                    itemsIndexed(recents, key = { _, c -> c.streamUrl }) { i, c -> LiveContinueCard(c, state.epg, now, ctx.cardWidth) { ctx.live.play(recents, i) } }
                }
            }
        }
        if (favorites.isNotEmpty()) {
            item(key = "favorites") {
                SectionHeader("Favorites", onViewAll = { ctx.push(Route.Guide(ChannelCategory.FAVORITES)) })
                CardRow {
                    itemsIndexed(favorites, key = { _, c -> c.streamUrl }) { i, c -> FavoriteChannelCard(c, state.epg, now, ctx.cardWidth * 0.72f) { ctx.live.play(favorites, i) } }
                }
            }
        }
        if (preview.isNotEmpty()) {
            item(key = "guide") { SectionHeader("TV Guide", onViewAll = { ctx.push(Route.Guide(ChannelCategory.ALL)) }) }
            itemsIndexed(preview, key = { _, c -> "g" + c.streamUrl }) { i, c ->
                GuidePreviewRow(c, state.epg, now, { ctx.live.play(preview, i) }, Modifier.padding(horizontal = 18.dp, vertical = 3.dp))
            }
        }
        if (state.catalog.channels.isNotEmpty()) {
            item(key = "categories") {
                SectionHeader("Categories")
                if (state.catalog.hidden.isEmpty() && state.catalog.moved.isEmpty()) {
                    Text("Touch and hold a category to move it to another one, or hide it.", style = Type.Footnote, color = Brand.Secondary,
                        modifier = Modifier.padding(start = 18.dp, end = 18.dp, bottom = 8.dp))
                }
            }
            items(categories.chunked(columns), key = { row -> row.first().id }) { row ->
                Row(Modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 5.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    row.forEach { c ->
                        CategoryTile(c.name, { ctx.push(Route.Guide(c.id)) }, Modifier.weight(1f),
                            onLongClick = if (c.isBuiltIn) null else ({ ctx.categoryMenu(c.id) }))
                    }
                    repeat(columns - row.size) { Spacer(Modifier.weight(1f)) }
                }
            }
        }
        item(key = "bottom") { Spacer(Modifier.height(BottomSpace)) }
    }
}
