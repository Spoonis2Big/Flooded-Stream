package app.floodedstream

import android.app.Application
import androidx.core.net.toUri
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import app.floodedstream.core.Channel
import app.floodedstream.core.ChannelCatalog
import app.floodedstream.core.ChannelCategory
import app.floodedstream.core.EpgIndex
import app.floodedstream.core.Http
import app.floodedstream.core.PlaylistLibrary
import app.floodedstream.core.SourceLoader
import app.floodedstream.core.VodLibrary
import app.floodedstream.core.XtreamLibrary
import app.floodedstream.data.SettingsStore
import app.floodedstream.data.SourceSettings
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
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

data class LiveState(
    val loading: Boolean = false,
    val error: String? = null,
    val guideError: String? = null,
    val catalog: ChannelCatalog = ChannelCatalog(emptyList()),
    val epg: EpgIndex = EpgIndex.Empty,
    val favorites: Set<String> = emptySet(),
    /** null: the category list is showing (phone). TV always shows a category, All channels by default. */
    val category: String? = null,
    val query: String = "",
    val playing: Playing? = null,
    val showSetup: Boolean = false,
    val lastChannelUrl: String? = null,
) {
    /** The channel watched last, for the Continue Watching card. */
    fun lastChannel(): Channel? = lastChannelUrl?.let { url -> catalog.channels.firstOrNull { it.streamUrl == url } }

    fun favoriteChannels(): List<Channel> = catalog.channelsIn(ChannelCategory.FAVORITES, favorites)

    fun categories() = catalog.categories(favorites)

    fun categoryName(): String? = category?.let { id -> categories().firstOrNull { it.id == id }?.name }

    fun visibleChannels(now: Instant): List<Channel> =
        if (query.isNotBlank()) catalog.search(query, epg, now)
        else catalog.channelsIn(category ?: ChannelCategory.ALL, favorites)
}

/** What the screens can ask for. The view model implements it; screenshot tests pass a no-op. */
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
    }
}

/** Shared by the phone and TV interfaces: they differ in layout and input, not in what they show. */
class AppViewModel(app: Application) : AndroidViewModel(app), LiveActions {
    private val store = SettingsStore(app)
    private val http = Http()
    private val loader = SourceLoader(http) { uri ->
        app.contentResolver.openInputStream(uri.toUri()) ?: throw IOException("Can't open the chosen file")
    }

    /** null until read from disk. */
    val settings: StateFlow<SourceSettings?> = store.source.stateIn(viewModelScope, SharingStarted.Eagerly, null)

    private val _state = MutableStateFlow(LiveState())
    val state: StateFlow<LiveState> = _state.asStateFlow()

    /** Movies and Series: from the Xtream API, or from on-demand entries in the playlist. Not shown yet. */
    var vodLibrary: VodLibrary? = null
        private set

    private var loadJob: Job? = null

    init {
        viewModelScope.launch { store.favorites.collect { f -> _state.update { it.copy(favorites = f) } } }
        viewModelScope.launch { store.lastChannel.collect { url -> _state.update { it.copy(lastChannelUrl = url) } } }
        viewModelScope.launch {
            val s = store.source.first()
            if (s.isConfigured) load(s) else _state.update { it.copy(showSetup = true) }
        }
    }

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

    private fun load(s: SourceSettings) {
        loadJob?.cancel()
        loadJob = viewModelScope.launch {
            _state.update { it.copy(loading = true, error = null, guideError = null) }
            try {
                val (live, playlistLibrary) = PlaylistLibrary.split(loader.loadPlaylist(s.playlistSource))
                vodLibrary = s.account?.let { XtreamLibrary(http, it) } ?: playlistLibrary.takeUnless { it.isEmpty }
                _state.update { it.copy(loading = false, catalog = ChannelCatalog(live), epg = EpgIndex.Empty) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _state.update { it.copy(loading = false, error = e.message ?: e.javaClass.simpleName) }
                return@launch
            }

            // The guide comes second: channels are usable while it loads, and a guide failure isn't fatal.
            val guide = s.guideSource ?: return@launch
            try {
                val now = Instant.now()
                val epg = loader.loadGuide(guide, now.minus(Duration.ofHours(2)), now.plus(Duration.ofHours(24)))
                _state.update { it.copy(epg = epg) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _state.update { it.copy(guideError = "TV guide couldn't be loaded: ${e.message ?: e.javaClass.simpleName}") }
            }
        }
    }

    override fun openCategory(id: String?) = _state.update { it.copy(category = id) }

    override fun setQuery(q: String) = _state.update { it.copy(query = q) }

    override fun toggleFavorite(c: Channel) {
        viewModelScope.launch { store.toggleFavorite(c.streamUrl) }
    }

    override fun play(channels: List<Channel>, index: Int) {
        if (index !in channels.indices) return
        _state.update { it.copy(playing = Playing(channels, index)) }
        viewModelScope.launch { store.setLastChannel(channels[index].streamUrl) }
    }

    /** Channel up / down within the list it was picked from, wrapping around. */
    override fun step(delta: Int) {
        val p = _state.value.playing ?: return
        val n = p.channels.size
        play(p.channels, ((p.index + delta) % n + n) % n)
    }

    override fun stopPlaying() = _state.update { it.copy(playing = null) }
}
