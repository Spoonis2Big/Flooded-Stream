package app.floodedstream

import app.floodedstream.core.Channel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class MultiviewTests {
    private val a = Channel("A", "ua")
    private val b = Channel("B", "ub")
    private val c = Channel("C", "uc")

    @Test
    fun `a channel added is heard`() {
        val m = Multiview().withTile(0, a).withTile(2, b)
        assertEquals(listOf(a, null, b, null), m.tiles)
        assertEquals(2, m.audio)
        assertEquals(2, m.count)
    }

    @Test
    fun `removing the heard channel moves the sound to the first left`() {
        val m = Multiview().withTile(1, a).withTile(3, b).withTile(3, null)
        assertEquals(1, m.audio)
        assertEquals(1, m.count)
    }

    @Test
    fun `removing another channel keeps the sound`() {
        val m = Multiview().withTile(0, a).withTile(1, b).copy(audio = 0).withTile(1, null)
        assertEquals(0, m.audio)
    }

    @Test
    fun `full screen ends when its channel is removed, and picking closes`() {
        val m = Multiview().withTile(0, a).withTile(1, b).copy(expanded = 1, picking = 1).withTile(1, null)
        assertNull(m.expanded)
        assertNull(m.picking)
    }

    @Test
    fun `changing a channel keeps full screen on it`() {
        val m = Multiview().withTile(0, a).copy(expanded = 0).withTile(0, c)
        assertEquals(0, m.expanded)
        assertEquals(c, m.tiles[0])
    }
}
