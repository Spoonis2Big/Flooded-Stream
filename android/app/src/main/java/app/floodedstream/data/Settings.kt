package app.floodedstream.data

import android.content.Context
import androidx.datastore.preferences.core.Preferences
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
        val favorites = stringSetPreferencesKey("favorites")
        val lastChannel = stringPreferencesKey("last_channel")
    }

    val source: Flow<SourceSettings> = context.dataStore.data.map { it.toSource() }
    val favorites: Flow<Set<String>> = context.dataStore.data.map { it[Keys.favorites].orEmpty() }
    val lastChannel: Flow<String?> = context.dataStore.data.map { it[Keys.lastChannel] }

    suspend fun saveSource(s: SourceSettings) {
        context.dataStore.edit {
            it[Keys.mode] = s.mode.name
            it[Keys.server] = s.server.trim()
            it[Keys.username] = s.username.trim()
            it[Keys.password] = s.password
            it[Keys.playlistUrl] = s.playlistUrl.trim()
            it[Keys.guideUrl] = s.guideUrl.trim()
        }
    }

    /** Favorites are keyed by stream URL, like the other apps. */
    suspend fun toggleFavorite(streamUrl: String) {
        context.dataStore.edit {
            val current = it[Keys.favorites].orEmpty()
            it[Keys.favorites] = if (streamUrl in current) current - streamUrl else current + streamUrl
        }
    }

    suspend fun setLastChannel(streamUrl: String) {
        context.dataStore.edit { it[Keys.lastChannel] = streamUrl }
    }

    private fun Preferences.toSource() = SourceSettings(
        mode = SourceSettings.Mode.entries.firstOrNull { it.name == this[Keys.mode] } ?: SourceSettings.Mode.Xtream,
        server = this[Keys.server].orEmpty(),
        username = this[Keys.username].orEmpty(),
        password = this[Keys.password].orEmpty(),
        playlistUrl = this[Keys.playlistUrl].orEmpty(),
        guideUrl = this[Keys.guideUrl].orEmpty(),
    )
}
