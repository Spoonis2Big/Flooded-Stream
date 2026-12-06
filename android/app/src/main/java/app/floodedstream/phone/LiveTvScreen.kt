package app.floodedstream.phone

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material.icons.rounded.StarBorder
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.floodedstream.LiveActions
import app.floodedstream.LiveState
import app.floodedstream.core.Channel
import app.floodedstream.core.ChannelCategory
import app.floodedstream.ui.Brand
import app.floodedstream.ui.ChannelLogo
import app.floodedstream.ui.GroupDivider
import app.floodedstream.ui.Pill
import app.floodedstream.ui.ProgressLine
import app.floodedstream.ui.Type
import app.floodedstream.ui.timeRange
import java.time.Instant

/** Live TV: large title, category pills that stay at the top, channels as one rounded group. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun LiveTvScreen(state: LiveState, now: Instant, actions: LiveActions, modifier: Modifier = Modifier) {
    val selected = state.category ?: ChannelCategory.ALL
    val channels = state.catalog.channelsIn(selected, state.favorites)

    LazyColumn(modifier, contentPadding = PaddingValues(bottom = TabBarHeight + 32.dp)) {
        item { LargeTitle("Live TV", subtitle = "${state.catalog.channels.size} channels") }
        stickyHeader {
            LazyRow(
                Modifier.fillMaxWidth().background(Brand.Bg).padding(vertical = 8.dp),
                contentPadding = PaddingValues(horizontal = 16.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                items(state.categories(), key = { it.id }) { c ->
                    Pill(c.name, selected = c.id == selected, onClick = { actions.openCategory(c.id) })
                }
            }
        }
        item { Spacer(Modifier.height(8.dp)) }
        state.error?.let { item { ErrorCard(it, actions) } }
        state.guideError?.let { item { Text(it, style = Type.Footnote, color = Brand.Secondary, modifier = Modifier.padding(horizontal = 20.dp, vertical = 6.dp)) } }

        if (channels.isEmpty() && !state.loading && state.error == null) {
            item {
                EmptyMessage(
                    if (selected == ChannelCategory.FAVORITES) "No Favorites Yet" else "No Channels",
                    if (selected == ChannelCategory.FAVORITES) "Tap the star next to a channel to add it." else "This category is empty.",
                )
            }
        }
        channelGroup(channels, state, now, actions)
    }
}

/** Channels drawn as one inset rounded group: the first and last rows round the corners. */
fun LazyListScope.channelGroup(channels: List<Channel>, state: LiveState, now: Instant, actions: LiveActions) {
    itemsIndexed(channels, key = { i, c -> "$i|${c.streamUrl}" }) { i, c ->
        val shape: Shape = when {
            channels.size == 1 -> RoundedCornerShape(12.dp)
            i == 0 -> RoundedCornerShape(topStart = 12.dp, topEnd = 12.dp)
            i == channels.lastIndex -> RoundedCornerShape(bottomStart = 12.dp, bottomEnd = 12.dp)
            else -> RoundedCornerShape(0.dp)
        }
        Column(Modifier.padding(horizontal = 16.dp).clip(shape).background(Brand.Cell)) {
            ChannelRow(c, i + 1, state, now, onClick = { actions.play(channels, i) }, onFavorite = { actions.toggleFavorite(c) })
            if (i != channels.lastIndex) GroupDivider(inset = 84.dp)
        }
    }
}

@Composable
fun ChannelRow(channel: Channel, number: Int, state: LiveState, now: Instant, onClick: () -> Unit, onFavorite: () -> Unit) {
    val programme = state.epg.now(channel, now)
    val favorite = channel.streamUrl in state.favorites
    Row(
        Modifier.fillMaxWidth().clickable(onClick = onClick).padding(start = 14.dp, end = 4.dp, top = 10.dp, bottom = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        ChannelLogo(channel, 54.dp)
        Spacer(Modifier.width(14.dp))
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("$number", style = Type.Footnote, color = Brand.Tertiary, modifier = Modifier.padding(end = 6.dp))
                Text(channel.name, style = Type.Headline, color = Brand.Text, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            if (programme != null) {
                Text(programme.title, style = Type.Subhead, color = Brand.Secondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Spacer(Modifier.height(5.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    ProgressLine(programme.progressAt(now), Modifier.width(56.dp))
                    Spacer(Modifier.width(8.dp))
                    Text(programme.timeRange(), style = Type.Caption, color = Brand.Tertiary, maxLines = 1)
                }
            } else {
                Text(channel.group ?: "Live", style = Type.Subhead, color = Brand.Tertiary, maxLines = 1)
            }
        }
        Box(
            Modifier.size(44.dp).clip(CircleShape).clickable(onClick = onFavorite),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                if (favorite) Icons.Rounded.Star else Icons.Rounded.StarBorder,
                if (favorite) "Remove from favorites" else "Add to favorites",
                tint = if (favorite) Brand.Star else Brand.Tertiary,
                modifier = Modifier.size(22.dp),
            )
        }
    }
}
