package app.floodedstream

import android.app.Application
import androidx.core.net.toUri
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import app.floodedstream.core.Channel
import app.floodedstream.core.ChannelCache
import app.floodedstream.core.GuideCache
import app.floodedstream.core.ChannelCatalog
import app.floodedstream.core.Duplicates
import app.floodedstream.core.ChannelCategory
import app.floodedstream.core.EpgIndex
import app.floodedstream.core.Episode
import app.floodedstream.core.Http
import app.floodedstream.core.PlaylistLibrary
import app.floodedstream.core.SourceLoader
import app.floodedstream.core.TmdbClient
import app.floodedstream.core.TmdbParser
import app.floodedstream.core.findOrNull
import app.floodedstream.core.VodCatalog
import app.floodedstream.core.VodDetails
import app.floodedstream.core.VodItem
import app.floodedstream.core.VodKind
import app.floodedstream.core.VodLibrary
import app.floodedstream.core.XtreamLibrary
import app.floodedstream.data.SettingsStore
import app.floodedstream.data.SourceSettings
import app.floodedstream.data.WatchProgress
import kotlinx.coroutines.CancellationException
import app.floodedstream.core.LogoDirectory
import java.io.File
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import java.io.IOException
import java.time.Duration
import java.time.Instant

/** What's being watched: the list it was picked from (for channel up / down) and the position in it. */
data class Playing(val channels: List<Channel>, val index: Int) {
    val channel: Channel get() = channels[index]
}

/**
 * Up to four channels on screen at once. [tiles] always has [SLOTS] entries; null is an empty slot.
 * Only the [audio] slot is heard. [expanded] fills the screen with one slot while the others keep playing, muted.
 * [picking] is the slot whose channel is being chosen. [returnTo] is the player multiview was opened from.
 */
data class Multiview(
    val tiles: List<Channel?> = List(SLOTS) { null },
    val audio: Int = 0,
    val expanded: Int? = null,
    val picking: Int? = null,
    val returnTo: Playing? = null,
) {
    val count: Int get() = tiles.count { it != null }

    fun withTile(slot: Int, channel: Channel?): Multiview {
        val t = tiles.toMutableList().also { it[slot] = channel }
        // Sound moves to a channel just added; when the heard one is removed, to the first left.
        val audio = when {
            channel != null -> slot
            slot == audio -> t.indexOfFirst { it != null }.coerceAtLeast(0)
            else -> audio
        }
        return copy(tiles = t, audio = audio, expanded = expanded?.takeIf { t[it] != null }, picking = null)
    }

    companion object {
        const val SLOTS = 4
    }
}

data class LiveState(
    val loading: Boolean = false,
    val error: String? = null,
    val guideError: String? = null,
    val catalog: ChannelCatalog = ChannelCatalog(emptyList()),
    val epg: EpgIndex = EpgIndex.Empty,
    val favorites: Set<String> = emptySet(),
    /** TV: the category shown. */
    val category: String? = null,
    val query: String = "",
    val playing: Playing? = null,
    val showSetup: Boolean = false,
    val recentChannelUrls: List<String> = emptyList(),
    val multiview: Multiview? = null,
) {
    /** Channels watched recently, newest first, for Continue Watching. */
    fun recentChannels(): List<Channel> = recentChannelUrls.mapNotNull { catalog.byUrl(it) }

    fun lastChannel(): Channel? = recentChannels().firstOrNull()

    fun favoriteChannels(): List<Channel> = catalog.channelsIn(ChannelCategory.FAVORITES, favorites)

    /** All channels, Favorites, then sections and groups A–Z. */
    fun categories() = catalog.categories(favorites)

    /** The same with each section's groups after it, for pickers. */
    fun categoriesWithGroups() = catalog.categories(favorites, subcategories = true)

    fun categoryName(id: String? = category): String? = id?.let { i -> categoriesWithGroups().firstOrNull { it.id == i }?.name }

    fun visibleChannels(now: Instant): List<Channel> =
        if (query.isNotBlank()) catalog.search(query, epg, now)
        else catalog.channelsIn(category ?: ChannelCategory.ALL, favorites)
}

/**
 * One of Movies / Series, loaded when first shown. [provided] is the catalog as the provider sent it; [catalog] is
 * what the screens show: look-alike categories merged, A–Z, hidden ones left out, newest first.
 */
data class VodSection(
    val loading: Boolean = false,
    val provided: VodCatalog? = null,
    val hidden: Set<String> = emptySet(),
    val error: String? = null,
) {
    val catalog: VodCatalog? = provided?.tidied(hidden)

    /** Titles containing [query], the list's order kept. */
    fun search(query: String, limit: Int = 40): List<VodItem> =
        catalog?.items.orEmpty().asSequence().filter { it.name.contains(query, ignoreCase = true) }.take(limit).toList()

    fun categoryName(id: String?): String? = id?.let { i -> catalog?.categories?.firstOrNull { it.id == i }?.name }

    /** Newest first; items without a date keep the provider's order after them. */
    fun recentlyAdded(limit: Int = 20): List<VodItem> =
        catalog?.items.orEmpty().filter { it.added != null }.sortedByDescending { it.added }.take(limit)
}

data class DetailsState(
    val item: VodItem,
    val loading: Boolean = true,
    val details: VodDetails = VodDetails.None,
    val error: String? = null,
    /** Why TMDB couldn't fill in the blanks (a rejected key, no connection), shown under the details. */
    val notice: String? = null,
)

/** A movie or episode being played. [record] is saved as the position moves. */
data class VodPlayback(
    val record: WatchProgress,
    val startMs: Long,
    val next: (() -> Unit)? = null,
    /** Other versions of the movie or episode, tried in order if [record]'s stream fails. */
    val alternates: List<String> = emptyList(),
) {
    val streamUrls: List<String> get() = listOf(record.streamUrl) + alternates
}

/** Movies and series by category; a merged item listed in several categories appears in each. */
fun List<VodItem>.byCategory(): Map<String?, List<VodItem>> {
    val map = LinkedHashMap<String?, MutableList<VodItem>>()
    for (item in this) for (id in listOf(item.categoryId) + item.moreCategoryIds) map.getOrPut(id) { ArrayList() } += item
    return map
}

data class VodState(
    /** Movies / Series exist for this source (an Xtream login, or VOD entries in the playlist). */
    val available: Boolean = false,
    val movies: VodSection = VodSection(),
    val series: VodSection = VodSection(),
    val details: DetailsState? = null,
    val progress: List<WatchProgress> = emptyList(),
    val favorites: Set<String> = emptySet(),
    val playback: VodPlayback? = null,
    /** Hidden movie and series categories: "Movie:<id>" / "Series:<id>". */
    val hiddenCategories: Set<String> = emptySet(),
) {
    fun section(kind: VodKind) = if (kind == VodKind.Movie) movies else series

    /** The hidden category ids of one kind, as VodCatalog.tidied takes them. */
    fun hiddenIds(kind: VodKind): Set<String> =
        hiddenCategories.filter { it.startsWith(kind.name + ":") }.mapTo(HashSet()) { it.substringAfter(':') }

    fun progressFor(streamUrl: String?): WatchProgress? = streamUrl?.let { u -> progress.firstOrNull { it.streamUrl == u } }

    /** In-progress movies and series (one entry per series: its latest episode), newest first. */
    fun continueWatching(kind: VodKind? = null): List<WatchProgress> =
        progress.filter { it.resumable && (kind == null || it.kind == kind) }.distinctBy { it.kind to it.itemId }

    fun isFavorite(item: VodItem) = favoriteKey(item) in favorites

    companion object {
        fun favoriteKey(item: VodItem) = "${item.kind.name}:${item.id}"
    }
}

/** What the live TV screens can ask for. The view model implements it; screenshot tests pass a no-op. */
interface LiveActions {
    fun openCategory(id: String?)
    fun setQuery(q: String)
    fun toggleFavorite(c: Channel)
    fun play(channels: List<Channel>, index: Int)
    fun step(delta: Int)
    fun stopPlaying()
    fun openSetup(show: Boolean = true)
    fun saveSettings(s: SourceSettings)
    fun reload()
    /** Opens multiview with the channel playing (if any) in the first slot. */
    fun startMultiview()
    fun updateMultiview(f: (Multiview) -> Multiview)
    /** Back to the single player, on the channel that was heard. */
    fun exitMultiview()
    /** Hides a group or section: it and its channels leave every list but Favorites. Settings shows it again. */
    fun hideCategory(id: String)
    fun showCategory(id: String)
    /** Moves a group, or every group of a section, to [section] ("": on its own; null: back to where it was sorted). */
    fun moveCategory(id: String, section: String?)

    object None : LiveActions {
        override fun openCategory(id: String?) = Unit
        override fun setQuery(q: String) = Unit
        override fun toggleFavorite(c: Channel) = Unit
        override fun play(channels: List<Channel>, index: Int) = Unit
        override fun step(delta: Int) = Unit
        override fun stopPlaying() = Unit
        override fun openSetup(show: Boolean) = Unit
        override fun saveSettings(s: SourceSettings) = Unit
        override fun reload() = Unit
        override fun startMultiview() = Unit
        override fun updateMultiview(f: (Multiview) -> Multiview) = Unit
        override fun exitMultiview() = Unit
        override fun hideCategory(id: String) = Unit
        override fun showCategory(id: String) = Unit
        override fun moveCategory(id: String, section: String?) = Unit
    }
}

/** What the Movies / Series screens can ask for. */
interface VodActions {
    fun loadVod(kind: VodKind)
    fun openDetails(item: VodItem)
    fun closeDetails()
    fun playMovie(item: VodItem, fromStart: Boolean = false)
    fun playEpisode(series: VodItem, episode: Episode, fromStart: Boolean = false)
    fun resume(progress: WatchProgress)
    fun saveProgress(positionMs: Long, durationMs: Long)
    fun stopVod()
    fun toggleVodFavorite(item: VodItem)
    fun hideVodCategory(kind: VodKind, id: String)
    fun showVodCategory(kind: VodKind, id: String)

    object None : VodActions {
        override fun loadVod(kind: VodKind) = Unit
        override fun openDetails(item: VodItem) = Unit
        override fun closeDetails() = Unit
        override fun playMovie(item: VodItem, fromStart: Boolean) = Unit
        override fun playEpisode(series: VodItem, episode: Episode, fromStart: Boolean) = Unit
        override fun resume(progress: WatchProgress) = Unit
        override fun saveProgress(positionMs: Long, durationMs: Long) = Unit
        override fun stopVod() = Unit
        override fun toggleVodFavorite(item: VodItem) = Unit
        override fun hideVodCategory(kind: VodKind, id: String) = Unit
        override fun showVodCategory(kind: VodKind, id: String) = Unit
    }
}

/** Shared by the phone and TV interfaces: they differ in layout and input, not in what they show. */
class AppViewModel(app: Application) : AndroidViewModel(app), LiveActions, VodActions {
    private val store = SettingsStore(app)
    private val http = Http()
    private val loader = SourceLoader(http) { uri ->
        app.contentResolver.openInputStream(uri.toUri()) ?: throw IOException("Can't open the chosen file")
    }

    private val channelCache = ChannelCache(File(app.cacheDir, "channels"))
    private val guideCache = GuideCache(File(app.cacheDir, "guide"))

    /** null until read from disk. */
    val settings: StateFlow<SourceSettings?> = store.source.stateIn(viewModelScope, SharingStarted.Eagerly, null)

    private val _state = MutableStateFlow(LiveState())
    val state: StateFlow<LiveState> = _state.asStateFlow()

    private val _vod = MutableStateFlow(VodState())
    val vod: StateFlow<VodState> = _vod.asStateFlow()

    private var vodLibrary: VodLibrary? = null
    private var loadJob: Job? = null
    private val vodJobs = mutableMapOf<VodKind, Job>()
    private var detailsJob: Job? = null

    init {
        viewModelScope.launch { store.favorites.collect { f -> _state.update { it.copy(favorites = f) } } }
        viewModelScope.launch { store.recentChannels.collect { r -> _state.update { it.copy(recentChannelUrls = r) } } }
        viewModelScope.launch { store.vodProgress.collect { p -> _vod.update { it.copy(progress = p) } } }
        viewModelScope.launch { store.vodFavorites.collect { f -> _vod.update { it.copy(favorites = f) } } }
        viewModelScope.launch {
            store.hiddenCategories.collect { h ->
                hidden = h
                _state.update { it.withCatalog(ChannelCatalog(it.catalog.everyChannel, h, moved)) }
            }
        }
        viewModelScope.launch {
            store.movedCategories.collect { m ->
                moved = m
                _state.update { it.withCatalog(ChannelCatalog(it.catalog.everyChannel, hidden, m)) }
            }
        }
        viewModelScope.launch {
            store.hiddenVodCategories.collect { h ->
                _vod.update { v ->
                    val withKeys = v.copy(hiddenCategories = h)
                    withKeys.copy(movies = v.movies.copy(hidden = withKeys.hiddenIds(VodKind.Movie)),
                        series = v.series.copy(hidden = withKeys.hiddenIds(VodKind.Series)))
                }
            }
        }
        viewModelScope.launch {
            val s = store.source.first()
            if (s.isConfigured) load(s, atLaunch = true) else _state.update { it.copy(showSetup = true) }
        }
    }

    // ---------- source ----------

    override fun reload() {
        settings.value?.takeIf { it.isConfigured }?.let(::load)
    }

    override fun saveSettings(s: SourceSettings) {
        _state.update { it.copy(showSetup = false) }
        viewModelScope.launch {
            store.saveSource(s)
            load(s)
        }
    }

    override fun openSetup(show: Boolean) = _state.update { it.copy(showSetup = show) }

    /**
     * Loads the channels and guide for [s]. At launch a guide saved in the last few hours is used without downloading
     * it again; a reload asked for by the user always downloads it.
     */
    private fun load(s: SourceSettings, atLaunch: Boolean = false) {
        loadJob?.cancel()
        vodJobs.values.forEach { it.cancel() }
        vodJobs.clear()
        loadJob = viewModelScope.launch {
            _state.update { it.copy(error = null, guideError = null, epg = EpgIndex.Empty) }
            logoDirectory = null
            _vod.update { it.copy(movies = VodSection(), series = VodSection()) }

            // The list saved at the last launch shows at once; the fresh one replaces it when it differs.
            val saved = withContext(Dispatchers.IO) { channelCache.load(s.playlistSource) }
            if (saved != null) {
                show(saved, s.account?.let { XtreamLibrary(http, it) })
            } else {
                vodLibrary = null
                liveChannels = emptyList()
                _vod.update { it.copy(available = false) }
                _state.update { it.copy(loading = true, catalog = ChannelCatalog(emptyList())) }
            }

            // Logos from iptv-org and the guide load alongside the channels; neither is needed to watch, so failures
            // aren't fatal.
            if (s.iptvOrgLogos) launch {
                try {
                    logoDirectory = LogoDirectory.load(File(getApplication<Application>().cacheDir, "iptv-org-logos.tsv")) { http.open(it) }
                    refreshLogos()
                } catch (e: CancellationException) {
                    throw e
                } catch (_: Exception) {
                    // No logos this time; the channels have their initials.
                }
            }
            val guideJob = s.guideSource?.let { guide ->
                launch {
                    // The guide saved last time shows at once; it is downloaded again only when it's a few hours old.
                    val saved = withContext(Dispatchers.IO) { guideCache.load(guide) }
                    if (saved != null) {
                        _state.update { it.copy(epg = saved.guide) }
                        refreshLogos()
                        if (atLaunch && saved.isFresh()) return@launch
                    }
                    try {
                        val now = Instant.now()
                        val epg = loader.loadGuide(guide, now.minus(Duration.ofHours(2)), now.plus(Duration.ofHours(24)))
                        _state.update { it.copy(epg = epg) }
                        refreshLogos()
                        launch(Dispatchers.IO) { guideCache.save(epg, guide) }
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        val what = if (saved != null) "TV guide couldn't be updated" else "TV guide couldn't be loaded"
                        _state.update { it.copy(guideError = "$what: ${e.message ?: e.javaClass.simpleName}") }
                    }
                }
            }

            try {
                val (live, playlistLibrary) = fetchChannels(s)
                val library = s.account?.let { XtreamLibrary(http, it) } ?: playlistLibrary
                if (live != saved) {
                    show(live, library)
                    store.adoptChannelUrls(adopter(live))
                    refreshLogos()
                } else {
                    vodLibrary = library
                    _vod.update { it.copy(available = library != null) }
                }
                _state.update { it.copy(loading = false) }
                launch(Dispatchers.IO) { channelCache.save(live, s.playlistSource) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                failed(saved != null, e.message ?: e.javaClass.simpleName, guideJob)
            } catch (_: OutOfMemoryError) {
                // Not an Exception: without this the app closes. What was loaded so far is garbage once we return.
                failed(saved != null, "This playlist is too large for this device's memory.", guideJob)
            }
        }
    }

    /** Shows [live] as the channel list, with Movies / Series from [library]. */
    private fun show(live: List<Channel>, library: VodLibrary?) {
        vodLibrary = library
        liveChannels = live
        _vod.update { it.copy(available = library != null) }
        _state.update { it.copy(loading = false, catalog = ChannelCatalog(live, hidden, moved)) }
    }

    /** Without a saved list there is nothing to show: say why. With one, it stays and a quiet note says so. */
    private fun failed(haveSaved: Boolean, message: String, guideJob: Job?) {
        if (haveSaved) {
            _state.update { it.copy(loading = false, guideError = "Channel list couldn't be updated: $message") }
        } else {
            guideJob?.cancel()
            _state.update { it.copy(loading = false, error = message) }
        }
    }

    /**
     * The live channels, merged, and the movies and series a plain playlist holds. An Xtream account's channels come
     * from its API, which is far smaller than its M3U (that lists every movie and episode too); its Movies / Series
     * come from the API anyway. If the API doesn't answer, the M3U is read for live TV only, as before.
     */
    private suspend fun fetchChannels(s: SourceSettings): Pair<List<Channel>, VodLibrary?> {
        s.account?.let { account ->
            try {
                val channels = loader.loadXtreamLive(account)
                if (channels.isNotEmpty()) return withContext(Dispatchers.Default) { Duplicates.mergeChannels(channels) } to null
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                // Not every panel offers the API: fall back to the playlist.
            }
        }
        val playlist = loader.loadPlaylist(s.playlistSource, liveOnly = s.account != null)
        val (live, library) = withContext(Dispatchers.Default) { PlaylistLibrary.split(playlist) }
        return live to library.takeUnless { it.isEmpty }
    }

    /**
     * Favorites and recent channels saved under a URL the channel no longer has (the account's M3U writes some as
     * …/user/pass/123, the API as …/live/user/pass/123.ts) move to the channel with the same server and stream id.
     */
    private fun adopter(channels: List<Channel>): (String) -> String {
        val known = HashSet<String>()
        val byStream = HashMap<String, String>()
        for (c in channels) for (url in c.streamUrls) {
            known += url
            streamKey(url)?.let { byStream.putIfAbsent(it, c.streamUrl) }
        }
        return { url -> if (url in known) url else streamKey(url)?.let { byStream[it] } ?: url }
    }

    /** "host:port/123" for a URL whose last path part is a number, with or without an extension. */
    private fun streamKey(url: String): String? {
        val uri = try { java.net.URI(url) } catch (_: Exception) { return null }
        val host = uri.host?.lowercase() ?: return null
        val id = (uri.path ?: return null).substringAfterLast('/').substringBeforeLast('.')
        if (id.isEmpty() || !id.all(Char::isDigit)) return null
        return "$host:${uri.port}/$id"
    }

    private var liveChannels: List<Channel> = emptyList()
    /** Live TV categories hidden by the user, as last read from settings. */
    private var hidden: Set<String> = emptySet()
    /** Live TV groups the user moved to another section, as last read from settings. */
    private var moved: Map<String, String> = emptyMap()

    /** The same channels sorted differently: the category shown may be gone (hidden, or its groups moved away). */
    private fun LiveState.withCatalog(c: ChannelCatalog) = copy(catalog = c, category = category?.takeIf { c.channels.isEmpty() || c.has(it) })

    override fun hideCategory(id: String) {
        if (id == ChannelCategory.ALL || id == ChannelCategory.FAVORITES) return
        viewModelScope.launch { store.setCategoryHidden(id, true) }
    }

    override fun showCategory(id: String) {
        viewModelScope.launch { store.setCategoryHidden(id, false) }
    }

    override fun moveCategory(id: String, section: String?) {
        val catalog = _state.value.catalog
        viewModelScope.launch { store.updateMovedCategories { catalog.afterMoving(id, section, it) } }
    }

    override fun hideVodCategory(kind: VodKind, id: String) {
        viewModelScope.launch { store.setVodCategoryHidden("${kind.name}:$id", true) }
    }

    override fun showVodCategory(kind: VodKind, id: String) {
        viewModelScope.launch { store.setVodCategoryHidden("${kind.name}:$id", false) }
    }
    private var logoDirectory: LogoDirectory? = null
    private val logoLock = Mutex()

    /**
     * Channels the playlist gives no logo get the guide's, else iptv-org's. Runs after each of the two loads; the
     * lock makes the later run see both.
     */
    private suspend fun refreshLogos() = logoLock.withLock {
        val base = liveChannels
        val epg = _state.value.epg
        val directory = logoDirectory
        val filled = withContext(Dispatchers.Default) {
            base.map { c ->
                if (c.logoUrl != null) c
                else (epg.logoFor(c) ?: directory?.logoFor(c))?.let { c.copy(logoUrl = it) } ?: c
            }
        }
        if (base === liveChannels && filled.indices.any { filled[it] !== base[it] }) {
            _state.update { it.copy(catalog = ChannelCatalog(filled, hidden, moved)) }
        }
    }

    // ---------- live TV ----------

    override fun openCategory(id: String?) = _state.update { it.copy(category = id) }

    override fun setQuery(q: String) = _state.update { it.copy(query = q) }

    override fun toggleFavorite(c: Channel) {
        viewModelScope.launch { store.toggleFavorite(c.streamUrls) }
    }

    override fun play(channels: List<Channel>, index: Int) {
        if (index !in channels.indices) return
        _state.update { it.copy(playing = Playing(channels, index)) }
        viewModelScope.launch { store.addRecentChannel(channels[index].streamUrl) }
    }

    /** Channel up / down within the list it was picked from, wrapping around. */
    override fun step(delta: Int) {
        val p = _state.value.playing ?: return
        val n = p.channels.size
        play(p.channels, ((p.index + delta) % n + n) % n)
    }

    override fun stopPlaying() = _state.update { it.copy(playing = null) }

    // ---------- multiview ----------

    override fun startMultiview() = _state.update {
        val first = it.playing?.channel
        it.copy(playing = null, multiview = Multiview(returnTo = it.playing).withTile(0, first).copy(picking = if (first == null) 0 else null))
    }

    override fun updateMultiview(f: (Multiview) -> Multiview) = _state.update { s -> s.multiview?.let { s.copy(multiview = f(it)) } ?: s }

    override fun exitMultiview() = _state.update { s ->
        val m = s.multiview ?: return@update s
        val heard = m.tiles.getOrNull(m.audio)
        val back = m.returnTo
        val playing = when {
            heard == null -> null
            back != null && back.channel == heard -> back
            else -> m.tiles.filterNotNull().let { Playing(it, it.indexOf(heard)) }
        }
        s.copy(multiview = null, playing = playing)
    }

    // ---------- movies and series ----------

    override fun loadVod(kind: VodKind) {
        val library = vodLibrary ?: return
        val section = _vod.value.section(kind)
        if (section.catalog != null || section.loading) return
        vodJobs[kind] = viewModelScope.launch {
            setSection(kind) { VodSection(loading = true) }
            try {
                val catalog = library.load(kind)
                setSection(kind) { VodSection(provided = catalog, hidden = _vod.value.hiddenIds(kind)) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                setSection(kind) { VodSection(error = e.message ?: e.javaClass.simpleName) }
            }
        }
    }

    private fun setSection(kind: VodKind, f: (VodSection) -> VodSection) = _vod.update {
        if (kind == VodKind.Movie) it.copy(movies = f(it.movies)) else it.copy(series = f(it.series))
    }

    override fun openDetails(item: VodItem) {
        val library = vodLibrary
        _vod.update { it.copy(details = DetailsState(item, loading = library != null)) }
        detailsJob?.cancel()
        if (library == null) return
        val tmdb = tmdbClient()
        detailsJob = viewModelScope.launch {
            try {
                var notice: String? = null
                val lookup = async { tmdb.findOrNull(item) { notice = it } }
                val d = TmdbParser.fill(library.details(item), lookup.await())
                // TMDB's poster, year and rating show wherever the item does, when the provider has none.
                val shown = item.copy(posterUrl = item.posterUrl ?: d.posterUrl, year = item.year ?: d.year, rating = item.rating ?: d.rating)
                _vod.update { v -> if (v.details?.item == item) v.copy(details = DetailsState(shown, false, d, notice = notice)) else v }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _vod.update { v -> if (v.details?.item == item) v.copy(details = DetailsState(item, false, error = e.message)) else v }
            }
        }
    }

    private var tmdb: TmdbClient? = null

    /** A client for the key in settings, or null when there is none. Kept while the key stays the same. */
    private fun tmdbClient(): TmdbClient? {
        val key = settings.value?.tmdbKey?.trim().orEmpty()
        if (key.isEmpty()) return null
        if (tmdb?.key != key) tmdb = TmdbClient(http, key, java.util.Locale.getDefault().toLanguageTag())
        return tmdb
    }

    override fun closeDetails() {
        detailsJob?.cancel()
        _vod.update { it.copy(details = null) }
    }

    override fun playMovie(item: VodItem, fromStart: Boolean) {
        val url = item.streamUrl ?: return
        val saved = _vod.value.progressFor(url)
        val record = WatchProgress(
            url, VodKind.Movie, item.id, item.name, item.year?.toString(), item.posterUrl,
            saved?.positionMs ?: 0, saved?.durationMs ?: 0, System.currentTimeMillis(),
        )
        start(record, fromStart, alternates = item.alternates)
    }

    override fun playEpisode(series: VodItem, episode: Episode, fromStart: Boolean) {
        val saved = _vod.value.progressFor(episode.streamUrl)
        val record = WatchProgress(
            episode.streamUrl, VodKind.Series, series.id, series.name, "${episode.label} · ${episode.title}", series.posterUrl,
            saved?.positionMs ?: 0, saved?.durationMs ?: 0, System.currentTimeMillis(), episode.id,
        )
        // The next episode starts by itself, as on Roku.
        val seasons = _vod.value.details?.takeIf { it.item.id == series.id }?.details?.seasons.orEmpty()
        val all = seasons.flatMap { it.episodes }
        val next = all.getOrNull(all.indexOfFirst { it.streamUrl == episode.streamUrl } + 1)
        start(record, fromStart, next?.let { { playEpisode(series, it, fromStart = true) } }, episode.alternates)
    }

    override fun resume(progress: WatchProgress) = start(progress.copy(updatedAt = System.currentTimeMillis()), fromStart = false)

    private fun start(record: WatchProgress, fromStart: Boolean, next: (() -> Unit)? = null, alternates: List<String> = emptyList()) {
        val startMs = if (!fromStart && record.resumable) record.positionMs else 0
        _vod.update { it.copy(playback = VodPlayback(record, startMs, next, alternates)) }
    }

    override fun saveProgress(positionMs: Long, durationMs: Long) {
        val playback = _vod.value.playback ?: return
        val record = playback.record.copy(positionMs = positionMs, durationMs = durationMs, updatedAt = System.currentTimeMillis())
        _vod.update { it.copy(playback = playback.copy(record = record)) }
        viewModelScope.launch { store.saveProgress(record) }
    }

    override fun stopVod() = _vod.update { it.copy(playback = null) }

    override fun toggleVodFavorite(item: VodItem) {
        viewModelScope.launch { store.toggleVodFavorite(VodState.favoriteKey(item)) }
    }
}
