package app.floodedstream.data

import android.content.Context
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.core.stringSetPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import app.floodedstream.core.XtreamAccount
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map

/** Where channels come from: an Xtream Codes login, or an M3U playlist URL (plus an optional XMLTV guide URL). */
data class SourceSettings(
    val mode: Mode = Mode.Xtream,
    val server: String = "",
    val username: String = "",
    val password: String = "",
    val playlistUrl: String = "",
    val guideUrl: String = "",
    /** The user's own TMDB API key or read access token, for movie and series details. Empty: not used. */
    val tmdbKey: String = "",
    /** Fill missing channel logos from the iptv-org channel database (downloaded weekly, about 14 MB). */
    val iptvOrgLogos: Boolean = false,
) {
    enum class Mode { Xtream, Playlist }

    val isConfigured: Boolean
        get() = when (mode) {
            Mode.Xtream -> server.isNotBlank() && username.isNotBlank() && password.isNotBlank()
            Mode.Playlist -> playlistUrl.isNotBlank()
        }

    /** The Xtream account, also when a get.php playlist URL was entered (that unlocks guide data and Movies / Series). */
    val account: XtreamAccount?
        get() = when (mode) {
            Mode.Xtream -> XtreamAccount(server.trim(), username.trim(), password).takeIf { isConfigured }
            Mode.Playlist -> XtreamAccount.tryParse(playlistUrl)
        }

    val playlistSource: String
        get() = if (mode == Mode.Xtream) account?.playlistUrl.orEmpty() else playlistUrl.trim()

    val guideSource: String?
        get() = guideUrl.trim().ifBlank { null } ?: account?.guideUrl

    override fun toString() = "SourceSettings(mode=$mode, configured=$isConfigured)" // keep credentials out of logs
}

private val Context.dataStore by preferencesDataStore(name = "settings")

/**
 * App settings in a DataStore file private to the app.
 * TODO: encrypt the credentials with an Android Keystore key, as the Windows app does with DPAPI.
 */
class SettingsStore(private val context: Context) {
    private object Keys {
        val mode = stringPreferencesKey("mode")
        val server = stringPreferencesKey("server")
        val username = stringPreferencesKey("username")
        val password = stringPreferencesKey("password")
        val playlistUrl = stringPreferencesKey("playlist_url")
        val guideUrl = stringPreferencesKey("guide_url")
        val tmdbKey = stringPreferencesKey("tmdb_key")
        val iptvOrgLogos = booleanPreferencesKey("iptv_org_logos")
        val favorites = stringSetPreferencesKey("favorites")
        val lastChannel = stringPreferencesKey("last_channel")
        val recentChannels = stringPreferencesKey("recent_channels") // stream URLs, newest first, one per line
        val vodProgress = stringPreferencesKey("vod_progress")       // WatchProgress records, newest first
        val vodFavorites = stringSetPreferencesKey("vod_favorites")  // "Movie:<id>" / "Series:<id>"
        val hiddenCategories = stringSetPreferencesKey("hidden_categories")         // group names and section ids
        val movedCategories = stringSetPreferencesKey("moved_categories")           // "<group>\t<section>", see ChannelCatalog.moved
        val hiddenVodCategories = stringSetPreferencesKey("hidden_vod_categories")  // "Movie:<category id>" / "Series:<category id>"
    }

    val source: Flow<SourceSettings> = context.dataStore.data.map { it.toSource() }
    val favorites: Flow<Set<String>> = context.dataStore.data.map { it[Keys.favorites].orEmpty() }
    /** Channels watched recently, newest first (the older single "last channel" counts as one). */
    val recentChannels: Flow<List<String>> = context.dataStore.data.map { p ->
        p[Keys.recentChannels]?.split('\n')?.filter { it.isNotBlank() } ?: listOfNotNull(p[Keys.lastChannel])
    }
    val vodProgress: Flow<List<WatchProgress>> = context.dataStore.data.map { p ->
        p[Keys.vodProgress]?.split('\n')?.mapNotNull(WatchProgress::decode).orEmpty()
    }
    val vodFavorites: Flow<Set<String>> = context.dataStore.data.map { it[Keys.vodFavorites].orEmpty() }
    /** Live TV categories the user hid (see ChannelCatalog). */
    val hiddenCategories: Flow<Set<String>> = context.dataStore.data.map { it[Keys.hiddenCategories].orEmpty() }
    /** Live TV groups the user moved to another section (see ChannelCatalog.moved). */
    val movedCategories: Flow<Map<String, String>> = context.dataStore.data.map { it.moved() }
    /** Movie and series categories the user hid. */
    val hiddenVodCategories: Flow<Set<String>> = context.dataStore.data.map { it[Keys.hiddenVodCategories].orEmpty() }

    suspend fun setCategoryHidden(id: String, hidden: Boolean) = context.dataStore.edit {
        val current = it[Keys.hiddenCategories].orEmpty()
        it[Keys.hiddenCategories] = if (hidden) current + id else current - id
    }

    suspend fun updateMovedCategories(change: (Map<String, String>) -> Map<String, String>) = context.dataStore.edit {
        it[Keys.movedCategories] = change(it.moved()).map { (group, section) -> "$group\t$section" }.toSet()
    }

    private fun Preferences.moved(): Map<String, String> =
        this[Keys.movedCategories].orEmpty().filter { '\t' in it }.associate { it.substringBeforeLast('\t') to it.substringAfterLast('\t') }

    suspend fun setVodCategoryHidden(key: String, hidden: Boolean) = context.dataStore.edit {
        val current = it[Keys.hiddenVodCategories].orEmpty()
        it[Keys.hiddenVodCategories] = if (hidden) current + key else current - key
    }

    suspend fun saveSource(s: SourceSettings) {
        context.dataStore.edit {
            it[Keys.mode] = s.mode.name
            it[Keys.server] = s.server.trim()
            it[Keys.username] = s.username.trim()
            it[Keys.password] = s.password
            it[Keys.playlistUrl] = s.playlistUrl.trim()
            it[Keys.guideUrl] = s.guideUrl.trim()
            it[Keys.tmdbKey] = s.tmdbKey.trim()
            it[Keys.iptvOrgLogos] = s.iptvOrgLogos
        }
    }

    /**
     * Favorites are keyed by stream URL, like the other apps. [streamUrls] are every version of the channel, the
     * preferred one first: a favorite saved under any of them is removed; otherwise the first is added.
     */
    suspend fun toggleFavorite(streamUrls: List<String>) {
        context.dataStore.edit {
            val current = it[Keys.favorites].orEmpty()
            it[Keys.favorites] = if (streamUrls.any { u -> u in current }) current - streamUrls.toSet() else current + streamUrls.first()
        }
    }

    /**
     * Moves favorites and recent channels to the URL [adopt] gives for them (a channel's link can change form, see
     * AppViewModel.adoptSavedUrls). Nothing is written when nothing changes.
     */
    suspend fun adoptChannelUrls(adopt: (String) -> String) {
        context.dataStore.edit {
            val favorites = it[Keys.favorites].orEmpty()
            val newFavorites = favorites.map(adopt).toSet()
            if (newFavorites != favorites) it[Keys.favorites] = newFavorites
            val recents = it[Keys.recentChannels]?.split('\n')?.filter { u -> u.isNotBlank() }
            if (recents != null) {
                val newRecents = recents.map(adopt).distinct()
                if (newRecents != recents) it[Keys.recentChannels] = newRecents.joinToString("\n")
            }
            it[Keys.lastChannel]?.let { last -> adopt(last).takeIf { u -> u != last }?.let { u -> it[Keys.lastChannel] = u } }
        }
    }

    suspend fun addRecentChannel(streamUrl: String) {
        context.dataStore.edit {
            val current = it[Keys.recentChannels]?.split('\n') ?: listOfNotNull(it[Keys.lastChannel])
            it[Keys.recentChannels] = (listOf(streamUrl) + current.filter { u -> u.isNotBlank() && u != streamUrl }).take(12).joinToString("\n")
            it[Keys.lastChannel] = streamUrl
        }
    }

    /** Keeps the 60 most recent records (Roku keeps 50; there is no 16 KB limit here, but no need for more). */
    suspend fun saveProgress(record: WatchProgress) {
        context.dataStore.edit {
            val others = it[Keys.vodProgress]?.split('\n')?.mapNotNull(WatchProgress::decode).orEmpty()
                .filter { p -> p.streamUrl != record.streamUrl }
            it[Keys.vodProgress] = (listOf(record) + others).take(60).joinToString("\n") { p -> p.encode() }
        }
    }

    suspend fun toggleVodFavorite(key: String) {
        context.dataStore.edit {
            val current = it[Keys.vodFavorites].orEmpty()
            it[Keys.vodFavorites] = if (key in current) current - key else current + key
        }
    }

    private fun Preferences.toSource() = SourceSettings(
        mode = SourceSettings.Mode.entries.firstOrNull { it.name == this[Keys.mode] } ?: SourceSettings.Mode.Xtream,
        server = this[Keys.server].orEmpty(),
        username = this[Keys.username].orEmpty(),
        password = this[Keys.password].orEmpty(),
        playlistUrl = this[Keys.playlistUrl].orEmpty(),
        guideUrl = this[Keys.guideUrl].orEmpty(),
        tmdbKey = this[Keys.tmdbKey].orEmpty(),
        iptvOrgLogos = this[Keys.iptvOrgLogos] ?: false,
    )
}
