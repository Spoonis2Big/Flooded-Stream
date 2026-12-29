package app.floodedstream

import androidx.compose.ui.test.junit4.createComposeRule
import app.floodedstream.ui.LivePlayerState
import app.floodedstream.ui.rememberLivePlayer
import com.sun.net.httpserver.HttpServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.net.InetSocketAddress
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicInteger

/** Plays half a second of silence that the server then closes, as a dropped live stream does. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class ReconnectTests {
    @get:Rule val compose = createComposeRule()

    private val requests = AtomicInteger()
    private val server = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0).apply {
        createContext("/") { x ->
            requests.incrementAndGet()
            val body = silence()
            x.sendResponseHeaders(200, body.size.toLong())
            x.responseBody.use { it.write(body) }
        }
        start()
    }
    private val url = "http://127.0.0.1:${server.address.port}/a.wav"

    @After fun stop() = server.stop(0)

    private fun silence(): ByteArray {
        val data = 8_000 // 8 kHz, mono, 16 bit: half a second
        return ByteBuffer.allocate(44 + data).order(ByteOrder.LITTLE_ENDIAN).apply {
            put("RIFF".toByteArray()); putInt(36 + data); put("WAVEfmt ".toByteArray()); putInt(16)
            putShort(1); putShort(1); putInt(8_000); putInt(16_000); putShort(2); putShort(16)
            put("data".toByteArray()); putInt(data)
        }.array()
    }

    private fun play(live: Boolean): LivePlayerState {
        lateinit var state: LivePlayerState
        compose.setContent { state = rememberLivePlayer(listOf(url), live = live) }
        compose.waitForIdle()
        return state
    }

    /** Lets the player's own threads run in real time while the test's clock moves along. */
    private fun until(what: () -> Boolean) {
        val end = System.currentTimeMillis() + 30_000
        while (!what() && System.currentTimeMillis() < end) {
            Thread.sleep(10)
            org.robolectric.shadows.ShadowLooper.idleMainLooper(20, java.util.concurrent.TimeUnit.MILLISECONDS)
            compose.mainClock.advanceTimeBy(20)
        }
        assertTrue("timed out after ${requests.get()} requests", what())
    }

    @Test
    fun `a live stream the server closes is opened again, up to three times in a row`() {
        val state = play(live = true)
        until { state.failure != null }
        assertEquals(4, requests.get())
    }

    @Test
    fun `a movie that ends is not opened again`() {
        val state = play(live = false)
        until { state.ended }
        assertEquals(1, requests.get())
        assertNull(state.failure)
    }
}
