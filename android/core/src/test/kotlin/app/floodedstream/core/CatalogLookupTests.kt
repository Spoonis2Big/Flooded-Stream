package app.floodedstream.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class CatalogLookupTests {
    private val a = Channel("A", "ua", group = "Sports", alternates = listOf("ua2"))
    private val b = Channel("B", "ub", group = "News")
    private val catalog = ChannelCatalog(listOf(a, b))

    @Test
    fun `a channel is found by any of its addresses`() {
        assertEquals(a, catalog.byUrl("ua"))
        assertEquals(a, catalog.byUrl("ua2"))
        assertEquals(b, catalog.byUrl("ub"))
        assertNull(catalog.byUrl("gone"))
    }

    @Test
    fun `favorites follow the set they are asked for`() {
        fun count(favorites: Set<String>) = catalog.categories(favorites).first { it.id == ChannelCategory.FAVORITES }.count
        assertEquals(listOf(a), catalog.channelsIn(ChannelCategory.FAVORITES, setOf("ua2")))
        assertEquals(1, count(setOf("ua2")))
        assertEquals(listOf(a, b), catalog.channelsIn(ChannelCategory.FAVORITES, setOf("ua", "ub")))
        assertEquals(2, count(setOf("ua", "ub")))
        assertEquals(emptyList(), catalog.channelsIn(ChannelCategory.FAVORITES, emptySet()))
    }
}
