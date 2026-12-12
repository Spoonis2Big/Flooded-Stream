package app.floodedstream.phone

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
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
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.FavoriteBorder
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Replay
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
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
import app.floodedstream.DetailsState
import app.floodedstream.VodState
import app.floodedstream.core.Episode
import app.floodedstream.core.VodItem
import app.floodedstream.core.VodKind
import app.floodedstream.data.WatchProgress
import app.floodedstream.ui.Brand
import app.floodedstream.ui.GlassCircle
import app.floodedstream.ui.InitialsAvatar
import app.floodedstream.ui.Pill
import app.floodedstream.ui.PosterImage
import app.floodedstream.ui.ProgressLine
import app.floodedstream.ui.Type

/** What the big Play button does, and what it says. */
private data class PlayTarget(val label: String, val progress: WatchProgress?, val episode: Episode?)

private fun playTarget(state: DetailsState, vod: VodState): PlayTarget? {
    val item = state.item
    if (item.kind == VodKind.Movie) {
        if (item.streamUrl == null) return null
        val p = vod.progressFor(item.streamUrl)
        return if (p != null && p.resumable) PlayTarget("Resume from ${formatTime(p.positionMs)}", p, null) else PlayTarget("Play movie", null, null)
    }
    val episodes = state.details.seasons.flatMap { it.episodes }
    if (episodes.isEmpty()) return null
    val last = vod.progress.firstOrNull { it.kind == VodKind.Series && it.itemId == item.id }
    val lastIndex = last?.let { l -> episodes.indexOfFirst { it.streamUrl == l.streamUrl } } ?: -1
    return when {
        last != null && lastIndex >= 0 && last.resumable -> episodes[lastIndex].let { PlayTarget("Resume S${it.season}: E${it.number}", last, it) }
        lastIndex >= 0 && lastIndex + 1 < episodes.size -> episodes[lastIndex + 1].let { PlayTarget("Play Season ${it.season}: Episode ${it.number}", null, it) }
        else -> episodes.first().let { PlayTarget("Play Season ${it.season}: Episode ${it.number}", null, it) }
    }
}

/** A movie or series page: full-bleed artwork, Play / Resume, plot, cast and, for series, seasons and episodes. */
@Composable
fun DetailsScreen(state: DetailsState, vod: VodState, ctx: PhoneContext) {
    BackHandler { ctx.vod.closeDetails() }
    val item = state.item
    val details = state.details
    val target = playTarget(state, vod)
    val seasons = details.seasons
    var seasonIndex by remember(item.id, seasons.size) {
        val last = vod.progress.firstOrNull { it.kind == VodKind.Series && it.itemId == item.id }
        mutableIntStateOf(seasons.indexOfFirst { s -> s.episodes.any { it.streamUrl == last?.streamUrl } }.coerceAtLeast(0))
    }
    fun play(t: PlayTarget, fromStart: Boolean) {
        val ep = t.episode
        if (ep != null) ctx.vod.playEpisode(item, ep, fromStart) else ctx.vod.playMovie(item, fromStart)
    }

    BoxWithConstraints(Modifier.fillMaxSize().background(Color.Black)) {
        val artHeight = if (ctx.wide) min(maxHeight * 0.6f, 560.dp) else min(maxWidth * 1.3f, maxHeight * 0.68f)
        LazyColumn(Modifier.fillMaxSize()) {
            item(key = "art") {
                Box(Modifier.fillMaxWidth().height(artHeight)) {
                    PosterImage(if (ctx.wide) details.backdropUrl ?: item.posterUrl else item.posterUrl ?: details.backdropUrl, item.name, Modifier.matchParentSize(), alignment = Alignment.TopCenter, showTitle = false)
                    Box(Modifier.matchParentSize().background(Brush.verticalGradient(0f to Color(0x66000000), 0.2f to Color.Transparent, 0.6f to Color.Transparent, 1f to Color.Black)))
                    Column(
                        Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(horizontal = 24.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        Text(item.name, style = Type.LargeTitle.copy(fontSize = 34.sp, lineHeight = 38.sp), color = Color.White, textAlign = TextAlign.Center, maxLines = 3, overflow = TextOverflow.Ellipsis)
                        Spacer(Modifier.height(10.dp))
                        MetaLine(item, details.duration, details.genre)
                    }
                }
            }
            item(key = "actions") {
                Column(Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 18.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    when {
                        target != null -> {
                            PlayCapsule(target.label, target.progress?.fraction) { play(target, fromStart = false) }
                            if (target.progress != null) {
                                Row(
                                    Modifier.padding(top = 10.dp).clip(CircleShape).clickable { play(target, fromStart = true) }.padding(horizontal = 12.dp, vertical = 6.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Icon(Icons.Rounded.Replay, null, tint = Brand.Secondary, modifier = Modifier.size(18.dp))
                                    Spacer(Modifier.width(6.dp))
                                    Text("Play from the beginning", style = Type.Subhead, color = Brand.Secondary)
                                }
                            }
                        }
                        state.loading -> CircularProgressIndicator(color = Brand.Secondary, modifier = Modifier.size(32.dp))
                        state.error != null -> Text("Couldn't load details: ${state.error}", style = Type.Subhead, color = Brand.Secondary, textAlign = TextAlign.Center)
                    }
                    state.notice?.let { Text(it, style = Type.Footnote, color = Brand.Tertiary, textAlign = TextAlign.Center, modifier = Modifier.padding(top = 8.dp)) }
                    Spacer(Modifier.height(16.dp))
                    val favorite = vod.isFavorite(item)
                    Row(horizontalArrangement = Arrangement.spacedBy(28.dp)) {
                        RoundAction(if (favorite) Icons.Rounded.Favorite else Icons.Rounded.FavoriteBorder, if (favorite) "In my list" else "My list",
                            tint = if (favorite) Brand.Live else Color.White) { ctx.vod.toggleVodFavorite(item) }
                    }
                }
            }
            details.plot?.takeIf { it.isNotBlank() }?.let { plot ->
                item(key = "plot") {
                    Text(plot.trim(), style = Type.Body, color = Color.White.copy(alpha = 0.85f), modifier = Modifier.padding(horizontal = 20.dp, vertical = 4.dp))
                }
            }
            val facts = listOfNotNull(details.director?.takeIf { it.isNotBlank() }?.let { "Director" to it }, details.releaseDate?.takeIf { it.isNotBlank() }?.let { "Released" to it })
            if (facts.isNotEmpty()) {
                item(key = "facts") {
                    Column(Modifier.padding(horizontal = 20.dp, vertical = 12.dp)) {
                        facts.forEach { (k, v) ->
                            Row(Modifier.padding(vertical = 2.dp)) {
                                Text(k, style = Type.Subhead, color = Brand.SectionGrey, modifier = Modifier.width(90.dp))
                                Text(v, style = Type.Subhead, color = Color.White, maxLines = 2, overflow = TextOverflow.Ellipsis)
                            }
                        }
                    }
                }
            }
            if (seasons.isNotEmpty()) {
                item(key = "seasons") {
                    Text("EPISODES", style = Type.Footnote.copy(fontWeight = FontWeight.SemiBold, letterSpacing = 1.sp), color = Brand.SectionGrey, modifier = Modifier.padding(start = 20.dp, top = 22.dp, bottom = 10.dp))
                    LazyRow(contentPadding = PaddingValues(horizontal = 18.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        items(seasons.size) { i -> Pill(seasons[i].name, i == seasonIndex, { seasonIndex = i }) }
                    }
                    Spacer(Modifier.height(8.dp))
                }
                val season = seasons.getOrNull(seasonIndex) ?: seasons.first()
                items(season.episodes, key = { "e" + it.id }) { ep ->
                    EpisodeRow(ep, item, vod.progressFor(ep.streamUrl)) { ctx.vod.playEpisode(item, ep, fromStart = false) }
                }
            }
            val cast = details.cast?.split(',')?.map { it.trim() }?.filter { it.isNotEmpty() }.orEmpty().take(15)
            if (cast.isNotEmpty()) {
                item(key = "cast") {
                    Text("CAST", style = Type.Footnote.copy(fontWeight = FontWeight.SemiBold, letterSpacing = 1.sp), color = Brand.SectionGrey, modifier = Modifier.padding(start = 20.dp, top = 24.dp, bottom = 12.dp))
                    LazyRow(contentPadding = PaddingValues(horizontal = 18.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                        items(cast) { name ->
                            Column(Modifier.width(84.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                                InitialsAvatar(name, 72.dp)
                                Spacer(Modifier.height(6.dp))
                                Text(name, style = Type.Footnote, color = Color.White, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
                            }
                        }
                    }
                }
            }
            item(key = "bottom") { Spacer(Modifier.height(60.dp)) }
        }
        GlassCircle(Icons.Rounded.Close, "Close", ctx.vod::closeDetails, Modifier.statusBarsPadding().padding(16.dp), size = 42.dp)
    }
}

@Composable
private fun MetaLine(item: VodItem, duration: String?, genre: String?) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        item.rating?.takeIf { it > 0 }?.let { r ->
            Row(
                Modifier.clip(RoundedCornerShape(8.dp)).background(Color.White.copy(alpha = 0.16f)).padding(horizontal = 8.dp, vertical = 3.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(Icons.Rounded.Star, null, tint = Brand.Star, modifier = Modifier.size(14.dp))
                Spacer(Modifier.width(3.dp))
                Text(String.format(java.util.Locale.ROOT, "%.1f", r), style = Type.Footnote.copy(fontWeight = FontWeight.SemiBold), color = Color.White)
            }
        }
        val rest = listOfNotNull(item.year?.toString(), duration?.takeIf { it.isNotBlank() }, genre?.takeIf { it.isNotBlank() }).joinToString("  ·  ")
        if (rest.isNotEmpty()) Text(rest, style = Type.Subhead, color = Color.White.copy(alpha = 0.75f), maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
private fun PlayCapsule(label: String, progress: Float?, onClick: () -> Unit) {
    Column(
        Modifier.widthIn(max = 420.dp).fillMaxWidth().clip(CircleShape).background(Color.White).clickable(onClick = onClick).padding(horizontal = 24.dp, vertical = 13.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Rounded.PlayArrow, null, tint = Color.Black, modifier = Modifier.size(24.dp))
            Spacer(Modifier.width(6.dp))
            Text(label, style = Type.Headline, color = Color.Black, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        if (progress != null) {
            ProgressLine(progress, Modifier.padding(top = 6.dp).width(120.dp), color = Color.Black, track = Color.Black.copy(alpha = 0.15f), height = 3.dp)
        }
    }
}

@Composable
private fun RoundAction(icon: androidx.compose.ui.graphics.vector.ImageVector, label: String, tint: Color = Color.White, onClick: () -> Unit) {
    Column(Modifier.clip(RoundedCornerShape(12.dp)).clickable(onClick = onClick).padding(6.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Box(Modifier.size(50.dp).clip(CircleShape).background(Brand.Raised).border(0.75.dp, Brand.GlassStroke, CircleShape), contentAlignment = Alignment.Center) {
            Icon(icon, null, tint = tint, modifier = Modifier.size(24.dp))
        }
        Spacer(Modifier.height(6.dp))
        Text(label, style = Type.Footnote, color = Brand.Secondary)
    }
}

@Composable
private fun EpisodeRow(ep: Episode, series: VodItem, progress: WatchProgress?, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 18.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.width(140.dp).aspectRatio(16f / 9f).clip(RoundedCornerShape(10.dp))) {
            PosterImage(ep.imageUrl ?: series.posterUrl, "E${ep.number}", Modifier.matchParentSize())
            Box(Modifier.align(Alignment.Center).size(34.dp).clip(CircleShape).background(Color(0x88000000)), contentAlignment = Alignment.Center) {
                Icon(Icons.Rounded.PlayArrow, null, tint = Color.White, modifier = Modifier.size(22.dp))
            }
            if (progress != null && progress.fraction > 0.01f) {
                ProgressLine(progress.fraction, Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(6.dp), color = Color.White, track = Color.White.copy(alpha = 0.3f), height = 3.dp)
            }
        }
        Spacer(Modifier.width(14.dp))
        Column(Modifier.weight(1f)) {
            Text("${ep.number}. ${ep.title}", style = Type.Body.copy(fontWeight = FontWeight.Medium), color = Color.White, maxLines = 2, overflow = TextOverflow.Ellipsis)
            val meta = listOfNotNull(ep.label, ep.duration?.takeIf { it.isNotBlank() }, progress?.let(::remainingText)).joinToString("  ·  ")
            Text(meta, style = Type.Footnote, color = Brand.SectionGrey, maxLines = 1)
            ep.plot?.takeIf { it.isNotBlank() }?.let { Text(it, style = Type.Footnote, color = Brand.Secondary, maxLines = 2, overflow = TextOverflow.Ellipsis) }
        }
    }
}
