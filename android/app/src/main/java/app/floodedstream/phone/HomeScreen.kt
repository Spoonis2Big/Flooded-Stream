package app.floodedstream.phone

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.floodedstream.LiveActions
import app.floodedstream.LiveState
import app.floodedstream.core.Channel
import app.floodedstream.core.ChannelCategory
import app.floodedstream.ui.Brand
import app.floodedstream.ui.ChannelLogo
import app.floodedstream.ui.LiveBadge
import app.floodedstream.ui.ProgressLine
import app.floodedstream.ui.SectionTitle
import app.floodedstream.ui.Type
import app.floodedstream.ui.remaining
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/** Home: continue watching, favorites, and the categories as cards. */
@Composable
fun HomeScreen(
    state: LiveState,
    now: Instant,
    actions: LiveActions,
    onSeeAll: (String) -> Unit,
    modifier: Modifier = Modifier,
    showTitle: Boolean = true,
    columns: Int = 2,
) {
    LazyColumn(modifier, contentPadding = PaddingValues(bottom = TabBarHeight + 32.dp)) {
        if (showTitle) item { LargeTitle("Home", subtitle = today(now)) }

        when {
            state.loading && state.catalog.channels.isEmpty() -> item {
                Box(Modifier.fillMaxWidth().padding(64.dp), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator(color = Brand.Secondary)
                }
            }
            state.error != null -> item { ErrorCard(state.error, actions) }
        }

        state.lastChannel()?.let { last ->
            item { SectionTitle("Continue Watching", Modifier.padding(top = 8.dp, bottom = 10.dp)) }
            item {
                HeroCard(last, state, now, Modifier.padding(horizontal = 16.dp)) {
                    val all = state.catalog.channels
                    actions.play(all, all.indexOf(last))
                }
            }
        }

        if (state.catalog.channels.isNotEmpty()) {
            val favorites = state.favoriteChannels()
            item {
                SectionTitle("Favorites", Modifier.padding(top = 28.dp, bottom = 10.dp)) {
                    if (favorites.isNotEmpty()) SeeAll { onSeeAll(ChannelCategory.FAVORITES) }
                }
            }
            item {
                if (favorites.isEmpty()) {
                    Row(
                        Modifier.padding(horizontal = 16.dp).fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(Brand.Cell).padding(16.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Icon(Icons.Rounded.Star, null, tint = Brand.Star, modifier = Modifier.size(22.dp))
                        Spacer(Modifier.width(12.dp))
                        Text("Tap the star on a channel to keep it here.", style = Type.Subhead, color = Brand.Secondary)
                    }
                } else {
                    LazyRow(contentPadding = PaddingValues(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        items(favorites, key = { it.streamUrl }) { c ->
                            ChannelCard(c, state, now) { actions.play(favorites, favorites.indexOf(c)) }
                        }
                    }
                }
            }

            item { SectionTitle("Categories", Modifier.padding(top = 28.dp, bottom = 10.dp)) }
            val categories = state.categories().filter { it.id != ChannelCategory.FAVORITES }
            categories.chunked(columns).forEach { row ->
                item {
                    Row(Modifier.padding(horizontal = 16.dp, vertical = 5.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        row.forEach { c ->
                            CategoryCard(c.name, c.count, Modifier.weight(1f)) { onSeeAll(c.id) }
                        }
                        repeat(columns - row.size) { Spacer(Modifier.weight(1f)) }
                    }
                }
            }
        }
    }
}

@Composable
fun LargeTitle(text: String, modifier: Modifier = Modifier, subtitle: String? = null) {
    Column(modifier.statusBarsPadding().padding(start = 20.dp, end = 20.dp, top = 12.dp, bottom = 12.dp)) {
        if (subtitle != null) Text(subtitle.uppercase(), style = Type.Footnote.copy(fontWeight = androidx.compose.ui.text.font.FontWeight.SemiBold), color = Brand.Secondary)
        Text(text, style = Type.LargeTitle, color = Brand.Text)
    }
}

private fun today(now: Instant): String =
    now.atZone(ZoneId.systemDefault()).toLocalDate().format(DateTimeFormatter.ofPattern("EEEE d MMMM", Locale.getDefault()))

@Composable
private fun SeeAll(onClick: () -> Unit) {
    Row(Modifier.clip(RoundedCornerShape(8.dp)).clickable(onClick = onClick).padding(4.dp), verticalAlignment = Alignment.CenterVertically) {
        Text("See All", style = Type.Body, color = Brand.Accent)
    }
}

/** The big 16:9 card for the channel watched last. */
@Composable
fun HeroCard(channel: Channel, state: LiveState, now: Instant, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val programme = state.epg.now(channel, now)
    Box(
        modifier.widthIn(max = 640.dp).fillMaxWidth().aspectRatio(16f / 9f).clip(RoundedCornerShape(16.dp))
            .background(Brush.linearGradient(listOf(Color(0xFF1D3B6E), Color(0xFF0B1426), Color(0xFF05070C))))
            .clickable(onClick = onClick),
    ) {
        ChannelLogo(channel, 84.dp, Modifier.align(androidx.compose.ui.BiasAlignment(0f, -0.55f)), corner = 20.dp)
        Box(Modifier.matchParentSize().background(Brush.verticalGradient(0.45f to Color.Transparent, 1f to Color(0xD9000000))))
        Column(Modifier.align(Alignment.BottomStart).fillMaxWidth().padding(16.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                LiveBadge()
                Spacer(Modifier.width(8.dp))
                Text(channel.name, style = Type.Footnote.copy(fontWeight = androidx.compose.ui.text.font.FontWeight.SemiBold), color = Color.White.copy(alpha = 0.85f), maxLines = 1)
            }
            Spacer(Modifier.height(4.dp))
            Text(programme?.title ?: channel.name, style = Type.Title2, color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (programme != null) {
                Spacer(Modifier.height(8.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    ProgressLine(programme.progressAt(now), Modifier.weight(1f), color = Color.White, track = Color.White.copy(alpha = 0.25f), height = 4.dp)
                    Spacer(Modifier.width(10.dp))
                    Text(programme.remaining(now), style = Type.Caption, color = Color.White.copy(alpha = 0.8f))
                }
            }
        }
        Box(
            Modifier.align(Alignment.TopEnd).padding(12.dp).size(40.dp).clip(CircleShape).background(Color.White.copy(alpha = 0.18f)),
            contentAlignment = Alignment.Center,
        ) { Icon(Icons.Rounded.PlayArrow, "Play", tint = Color.White, modifier = Modifier.size(26.dp)) }
    }
}

/** Square favorite card: big logo tile, name, what's on. */
@Composable
fun ChannelCard(channel: Channel, state: LiveState, now: Instant, onClick: () -> Unit) {
    val programme = state.epg.now(channel, now)
    Column(Modifier.width(128.dp).clickable(interactionSource = null, indication = null, onClick = onClick)) {
        Box {
            ChannelLogo(channel, 128.dp, corner = 16.dp)
            if (programme != null) {
                ProgressLine(
                    programme.progressAt(now),
                    Modifier.align(Alignment.BottomCenter).padding(horizontal = 12.dp, vertical = 10.dp).fillMaxWidth(),
                    color = Color.White, track = Color.White.copy(alpha = 0.25f),
                )
            }
        }
        Spacer(Modifier.height(8.dp))
        Text(channel.name, style = Type.Subhead.copy(fontWeight = androidx.compose.ui.text.font.FontWeight.SemiBold), color = Brand.Text, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text(programme?.title ?: " ", style = Type.Footnote, color = Brand.Secondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
private fun CategoryCard(name: String, count: Int, modifier: Modifier = Modifier, onClick: () -> Unit) {
    Row(
        modifier.height(64.dp).clip(RoundedCornerShape(14.dp)).background(Brand.Cell).clickable(onClick = onClick).padding(horizontal = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f)) {
            Text(name, style = Type.Headline, color = Brand.Text, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text("$count channels", style = Type.Footnote, color = Brand.Secondary)
        }
        Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = Brand.Tertiary)
    }
}

@Composable
fun ErrorCard(message: String, actions: LiveActions, modifier: Modifier = Modifier) {
    Column(modifier.padding(16.dp).fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(Brand.Cell).padding(16.dp)) {
        Text("Couldn't load your channels", style = Type.Headline, color = Brand.Text)
        Spacer(Modifier.height(4.dp))
        Text(message, style = Type.Subhead, color = Brand.Secondary)
        Spacer(Modifier.height(12.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(20.dp)) {
            app.floodedstream.ui.TextButtonLike("Try Again", actions::reload)
            app.floodedstream.ui.TextButtonLike("Settings", { actions.openSetup(true) })
        }
    }
}

@Composable
fun EmptyMessage(title: String, text: String, modifier: Modifier = Modifier) {
    Column(modifier.fillMaxSize().padding(40.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        Text(title, style = Type.Title3, color = Brand.Text)
        Spacer(Modifier.height(6.dp))
        Text(text, style = Type.Subhead, color = Brand.Secondary, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
    }
}
