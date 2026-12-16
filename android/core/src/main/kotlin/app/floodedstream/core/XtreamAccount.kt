package app.floodedstream.core

import java.net.URI
import java.net.URLDecoder
import java.net.URLEncoder

/** An Xtream Codes login and the URLs derived from it. */
data class XtreamAccount(val server: String, val username: String, val password: String) {
    private val base get() = server.trim().trimEnd('/')
    private val auth get() = "username=${escape(username)}&password=${escape(password)}"
    private val pathAuth get() = "${escape(username)}/${escape(password)}"

    val playlistUrl: String get() = "$base/get.php?$auth&type=m3u_plus&output=ts"
    val guideUrl: String get() = "$base/xmltv.php?$auth"

    fun apiUrl(action: String, extra: String = ""): String = "$base/player_api.php?$auth&action=$action$extra"
    /** A live channel as the account's M3U lists it (…/live/user/pass/123.ts). */
    fun liveUrl(streamId: String): String = "$base/live/$pathAuth/$streamId.ts"
    fun movieUrl(streamId: String, extension: String?): String = "$base/movie/$pathAuth/$streamId.${extension ?: "mp4"}"
    fun episodeUrl(episodeId: String, extension: String?): String = "$base/series/$pathAuth/$episodeId.${extension ?: "mp4"}"

    override fun toString(): String = "XtreamAccount(server=$server, username=$username)" // keep the password out of logs

    companion object {
        /** Like .NET's Uri.EscapeDataString: spaces become %20, not +. */
        internal fun escape(s: String): String = URLEncoder.encode(s, Charsets.UTF_8.name()).replace("+", "%20")

        /**
         * Recognises an Xtream playlist/guide/API URL (…/get.php?username=…&password=…) so that
         * movies and series can be loaded from the same account.
         */
        fun tryParse(url: String?): XtreamAccount? {
            val uri = try {
                URI(url?.trim() ?: return null)
            } catch (_: Exception) {
                return null
            }
            if (uri.scheme != "http" && uri.scheme != "https" || uri.rawAuthority == null) return null

            val path = uri.rawPath ?: return null
            val slash = path.lastIndexOf('/')
            val file = path.substring(slash + 1).lowercase()
            if (file !in setOf("get.php", "xmltv.php", "player_api.php")) return null

            var user: String? = null
            var pass: String? = null
            for (pair in (uri.rawQuery ?: "").split('&')) {
                val eq = pair.indexOf('=')
                if (eq < 0) continue
                val key = URLDecoder.decode(pair.substring(0, eq), Charsets.UTF_8.name())
                val value = URLDecoder.decode(pair.substring(eq + 1), Charsets.UTF_8.name())
                when (key.lowercase()) {
                    "username" -> user = value
                    "password" -> pass = value
                }
            }
            if (user.isNullOrEmpty() || pass.isNullOrEmpty()) return null

            val server = "${uri.scheme}://${uri.rawAuthority}${path.substring(0, slash.coerceAtLeast(0))}"
            return XtreamAccount(server, user, pass)
        }
    }
}
