package app.floodedstream.core

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import okhttp3.Call
import okhttp3.Callback
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import java.io.IOException
import java.io.InputStream
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/** Thin coroutine wrapper over OkHttp. Cancelling the coroutine cancels the request. */
class Http(
    val client: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(20, TimeUnit.SECONDS)
        .readTimeout(60, TimeUnit.SECONDS)
        .build(),
    private val userAgent: String = "FloodedStream/1.0",
) {
    /** Opens a response body as a stream. The caller closes it. */
    suspend fun open(url: String): InputStream {
        val request = Request.Builder().url(url).header("User-Agent", userAgent).build()
        val response = client.newCall(request).await()
        if (!response.isSuccessful) {
            response.close()
            throw IOException("HTTP ${response.code} from ${redact(url)}")
        }
        return response.body!!.byteStream()
    }

    suspend fun getText(url: String): String = withContext(Dispatchers.IO) { open(url).use { it.readBytes().toString(Charsets.UTF_8) } }

    private suspend fun Call.await(): Response = suspendCancellableCoroutine { cont ->
        enqueue(object : Callback {
            override fun onResponse(call: Call, response: Response) = cont.resume(response)
            override fun onFailure(call: Call, e: IOException) {
                if (!cont.isCancelled) cont.resumeWithException(e)
            }
        })
        cont.invokeOnCancellation { cancel() }
    }

    companion object {
        /** Playlist URLs usually carry the password: never put one in an error message as-is. */
        fun redact(url: String): String = url.replace(Regex("""(password=)[^&]*""", RegexOption.IGNORE_CASE), "$1***")
            .replace(Regex("""(/(?:live|movie|series)/[^/]+/)[^/]+/"""), "$1***/")
    }
}
