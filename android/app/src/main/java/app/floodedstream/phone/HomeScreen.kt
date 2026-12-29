package app.floodedstream.phone

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.min
import androidx.compose.ui.unit.sp
import app.floodedstream.LiveState
import app.floodedstream.VodState
import app.floodedstream.core.Channel
import app.floodedstream.core.ChannelCategory
import app.floodedstream.core.VodItem
import app.floodedstream.core.VodKind
import app.floodedstream.ui.Brand
import app.floodedstream.ui.FavoriteChannelCard
import app.floodedstream.ui.GradientCategoryCard
import app.floodedstream.ui.GuidePreviewRow
import app.floodedstream.ui.HeaderBar
import app.floodedstream.ui.LogoArea
import app.floodedstream.ui.PosterImage
import app.floodedstream.ui.SectionHeader
import app.floodedstream.ui.TitlePill
import app.floodedstream.ui.Type
import app.floodedstream.ui.timeRange
import java.time.Instant

/** What the hero carousel shows: new movies and series, or channels when there is no on-demand library. */
private sealed interface Hero {
    data class Vod(val item: VodItem) : Hero
    data class Live(val channel: Channel, val list: List<Channel>, val index: Int) : Hero
}

@Composable
fun HomeScreen(state: LiveState, vod: VodState, now: Instant, ctx: PhoneContext) {
    LaunchedEffect(vod.available) {
        if (vod.available) {
            ctx.vod.loadVod(VodKind.Movie)
            ctx.vod.loadVod(VodKind.Series)
        }
    }
    val recents = state.recentChannels()
    val favorites = state.favoriteChannels()
    val guideChannels = (favorites.asSequence() + recents + state.catalog.channels).distinctBy { it.streamUrl }.take(5).toList()
    val heroes = remember(vod.movies.catalog, vod.series.catalog, state.catalog, recents) {
        val newest = (vod.movies.recentlyAdded(5) + vod.series.recentlyAdded(5)).sortedByDescending { it.added }
        if (newest.isNotEmpty()) newest.take(6).map { Hero.Vod(it) }
        else guideChannels.take(5).mapIndexed { i, c -> Hero.Live(c, guideChannels, i) }
    }
    val groups = state.categories().filter { it.id != ChannelCategory.ALL && it.id != ChannelCategory.FAVORITES }
    val continueVod = vod.continueWatching()

    BoxWithConstraints(Modifier.fillMaxSize()) {
        val heroHeight = if (ctx.wide) min(maxHeight * 0.62f, 520.dp) else min(maxWidth * 1.32f, maxHeight * 0.72f)
        LazyColumn(Modifier.fillMaxSize()) {
            item(key = "hero") {
                if (heroes.isEmpty()) {
                    Column {
                        HeaderBar(start = { TitlePill("Home") }, end = { HeaderButtons(ctx) })
                        when {
                            state.loading -> LoadingBox()
                            state.error != null -> MessageCard("Couldn't load your channels", state.error,
                                actions = listOf("Try again" to ctx.live::reload, "Settings" to { ctx.push(Route.Settings) }))
                            else -> MessageCard("No channels yet", "Your playlist didn't contain any live channels.")
                        }
                    }
                } else {
                    HeroCarousel(heroes, state, now, ctx, Modifier.fillMaxWidth().height(heroHeight))
                }
            }
            if (continueVod.isNotEmpty() || recents.isNotEmpty()) {
                item(key = "continue") {
                    SectionHeader("Continue watching")
                    CardRow {
                        items(continueVod, key = { "v" + it.streamUrl }) { p -> VodContinueCard(p, ctx.cardWidth) { ctx.vod.resume(p) } }
                        itemsIndexed(recents, key = { _, c -> "c" + c.streamUrl }) { i, c ->
                            LiveContinueCard(c, state.epg, now, ctx.cardWidth) { ctx.live.play(recents, i) }
                        }
                    }
                }
            }
            if (guideChannels.isNotEmpty()) {
                item(key = "guide-title") {
                    SectionHeader("TV Guide", onViewAll = { ctx.push(Route.Guide(if (favorites.isNotEmpty()) ChannelCategory.FAVORITES else ChannelCategory.ALL)) })
                }
                itemsIndexed(guideChannels, key = { _, c -> "g" + c.streamUrl }) { i, c ->
                    GuidePreviewRow(c, state.epg, now, { ctx.live.play(guideChannels, i) }, Modifier.padding(horizontal = 18.dp, vertical = 3.dp))
                }
            }
            if (groups.isNotEmpty()) {
                item(key = "groups") {
                    SectionHeader("Categories", onViewAll = { ctx.selectTab(Tab.Live) })
                    CardRow {
                        items(groups, key = { it.id }) { g ->
                            GradientCategoryCard(g.name, g.count, ctx.cardWidth * 0.72f, { ctx.push(Route.Guide(g.id)) }, { ctx.live.hideCategory(g.id) })
                        }
                    }
                }
            }
            if (favorites.isNotEmpty()) {
                item(key = "favorites") {
                    SectionHeader("Favorite channels", onViewAll = { ctx.push(Route.Guide(ChannelCategory.FAVORITES)) })
                    CardRow {
                        itemsIndexed(favorites, key = { _, c -> c.streamUrl }) { i, c ->
                            FavoriteChannelCard(c, state.epg, now, ctx.cardWidth * 0.72f) { ctx.live.play(favorites, i) }
                        }
                    }
                }
            }
            item(key = "bottom") { Spacer(Modifier.height(BottomSpace)) }
        }
    }
}

@Composable
private fun HeroCarousel(heroes: List<Hero>, state: LiveState, now: Instant, ctx: PhoneContext, modifier: Modifier) {
    val pager = rememberPagerState { heroes.size }
    Box(modifier) {
        HorizontalPager(pager, Modifier.fillMaxSize(), key = { i -> heroes[i].hashCode() }) { page ->
            when (val hero = heroes[page]) {
                is Hero.Vod -> VodHero(hero.item, ctx)
                is Hero.Live -> LiveHero(hero, state, now, ctx)
            }
        }
        HeaderBar(Modifier.align(Alignment.TopCenter), start = { TitlePill("Home") }, end = { HeaderButtons(ctx) })
        if (heroes.size > 1) {
            Row(Modifier.align(Alignment.BottomCenter).padding(bottom = 4.dp), horizontalArrangement = Arrangement.spacedBy(7.dp)) {
                repeat(heroes.size) { i ->
                    Box(Modifier.size(7.dp).clip(CircleShape).background(if (i == pager.currentPage) Color.White else Color.White.copy(alpha = 0.35f)))
                }
            }
        }
    }
}

/** Shade so the white text reads over any artwork: dark at the very top (status bar) and fading into black below. */
private val heroShade = Brush.verticalGradient(
    0f to Color(0x80000000), 0.18f to Color.Transparent, 0.5f to Color.Transparent, 0.82f to Color(0xD9000000), 1f to Color.Black,
)

@Composable
private fun VodHero(item: VodItem, ctx: PhoneContext) {
    Box(Modifier.fillMaxSize().clickable(interactionSource = null, indication = null) { ctx.vod.openDetails(item) }) {
        PosterImage(item.posterUrl, item.name, Modifier.matchParentSize(), alignment = Alignment.TopCenter, showTitle = false)
        Box(Modifier.matchParentSize().background(heroShade))
        HeroText(
            chip = if (item.kind == VodKind.Movie) "New movie" else "New series",
            title = item.name,
            meta = listOfNotNull(if (item.kind == VodKind.Movie) "Movie" else "Series", item.year?.toString(), item.ratingText).joinToString("  ·  "),
            button = "More info", icon = Icons.Rounded.Info,
            onClick = { ctx.vod.openDetails(item) },
        )
    }
}

@Composable
private fun LiveHero(hero: Hero.Live, state: LiveState, now: Instant, ctx: PhoneContext) {
    val programme = state.epg.now(hero.channel, now)
    Box(Modifier.fillMaxSize().clickable(interactionSource = null, indication = null) { ctx.live.play(hero.list, hero.index) }) {
        LogoArea(hero.channel, Modifier.matchParentSize().padding(bottom = 140.dp), initialsSize = 72.sp, padding = 70.dp)
        Box(Modifier.matchParentSize().background(heroShade))
        HeroText(
            chip = "On now",
            title = programme?.title ?: hero.channel.name,
            meta = listOfNotNull(hero.channel.name, programme?.timeRange()).joinToString("  ·  "),
            button = "Watch live", icon = Icons.Rounded.PlayArrow,
            onClick = { ctx.live.play(hero.list, hero.index) },
        )
    }
}

@Composable
private fun androidx.compose.foundation.layout.BoxScope.HeroText(
    chip: String, title: String, meta: String, button: String, icon: androidx.compose.ui.graphics.vector.ImageVector, onClick: () -> Unit,
) {
    Column(
        Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(start = 24.dp, end = 24.dp, bottom = 26.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(
            chip, style = Type.Footnote.copy(fontWeight = FontWeight.SemiBold), color = Color.White,
            modifier = Modifier.clip(RoundedCornerShape(8.dp)).background(Color.White.copy(alpha = 0.2f)).padding(horizontal = 10.dp, vertical = 3.dp),
        )
        Spacer(Modifier.height(10.dp))
        Text(title, style = Type.LargeTitle.copy(fontSize = 36.sp, lineHeight = 40.sp), color = Color.White, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
        Spacer(Modifier.height(6.dp))
        Text(meta, style = Type.Subhead, color = Color.White.copy(alpha = 0.75f), maxLines = 1, overflow = TextOverflow.Ellipsis)
        Spacer(Modifier.height(16.dp))
        Row(
            Modifier.height(44.dp).clip(CircleShape).background(Color.White).clickable(onClick = onClick).padding(horizontal = 22.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(icon, null, tint = Color.Black, modifier = Modifier.size(20.dp))
            Spacer(Modifier.width(8.dp))
            Text(button, style = Type.Headline, color = Color.Black)
        }
    }
}
