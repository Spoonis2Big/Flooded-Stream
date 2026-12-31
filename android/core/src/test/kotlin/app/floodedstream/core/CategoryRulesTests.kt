package app.floodedstream.core

import java.io.File
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** Uses samples/category-cases.tsv, which the iPhone and Roku tests read too. */
class CategoryRulesTests {
    @Test
    fun `shared cases`() {
        var checked = 0
        for (line in File("../../samples/category-cases.tsv").readLines()) {
            if (line.isEmpty() || line.startsWith("#")) continue
            val f = line.split('\t')
            val (rule, input) = f
            val expected = f.getOrElse(2) { "" }
            val list = input.split('|')
            when (rule) {
                "plain" -> assertEquals(expected, CategoryRules.plain(input), line)
                "section" -> assertEquals(expected, CategoryRules.section(input).orEmpty(), line)
                "families" -> {
                    val names = CategoryRules.families(list)
                    assertEquals(expected, list.joinToString("|") { names.getValue(it) }, line)
                }
                "order" -> assertEquals(expected, CategoryRules.sortedAZ(list) { it }.joinToString("|"), line)
                "moved" -> assertEquals(expected, layout(movedCatalog(list)), line)
                "targets" -> assertEquals(expected, movedCatalog(list).moveTargets(list[0]).joinToString("|"), line)
                else -> error("unknown rule $rule")
            }
            checked++
        }
        assertTrue(checked > 10)
    }

    /** A catalog with one channel per group; "Group>Section" was moved there by hand. */
    private fun movedCatalog(list: List<String>): ChannelCatalog {
        val groups = list.map { it.substringBefore('>') }
        val moved = list.filter { '>' in it }.associate { it.substringBefore('>') to it.substringAfter('>') }
        return ChannelCatalog(groups.map { Channel(it, "u:$it", it) }, moved = moved)
    }

    private fun layout(c: ChannelCatalog) = c.categories(emptySet()).drop(2).joinToString("|") { e ->
        if (e.isSection) e.name + ": " + c.subcategories(e.id).joinToString(", ") { it.name } else e.name
    }

    @Test
    fun `categories move to another section and back`() {
        val channels = listOf("UK · Sky Sports", "UK · NFL", "UK · Boxing", "UK · News").map { Channel(it, "u:$it", it) }
        fun with(moved: Map<String, String>, hidden: Set<String> = emptySet()) = ChannelCatalog(channels, hidden, moved)
        val catalog = with(emptyMap())
        val section = "__section:UK · Sports"
        assertEquals("UK · News|UK · Sports: UK · Boxing, UK · NFL, UK · Sky Sports", layout(catalog))
        assertTrue(catalog.canStandAlone("UK · NFL") && !catalog.canStandAlone("UK · News") && !catalog.canStandAlone(section))

        // One group: its channels are listed under the new section and no longer under the old one.
        val one = with(catalog.afterMoving("UK · Sky Sports", "Movies"))
        assertEquals("Movies: UK · Sky Sports|UK · News|UK · Sports: UK · Boxing, UK · NFL", layout(one))
        assertEquals(listOf("UK · Sky Sports"), one.channelsIn("__section:Movies", emptySet()).map { it.name })
        assertTrue("UK · Sky Sports" !in one.channelsIn(section, emptySet()).map { it.name })
        assertEquals(4, one.channels.size)
        assertTrue(one.isMoved("UK · Sky Sports") && !one.isMoved("UK · NFL"))
        assertEquals(emptyMap(), one.afterMoving("UK · Sky Sports", null))

        // A whole section: every group in it. Its old id is gone.
        val all = with(catalog.afterMoving(section, "Sports"))
        assertEquals("Sports: UK · Boxing, UK · NFL, UK · Sky Sports|UK · News", layout(all))
        assertTrue(!all.has(section) && all.has("__section:Sports") && all.has("UK · NFL"))
        assertEquals(emptyMap(), all.afterMoving("__section:Sports", null))

        // Hidden sections aren't offered: the group would disappear.
        assertTrue("Movies" !in with(emptyMap(), setOf("__section:Movies")).moveTargets("UK · NFL"))
    }

    @Test
    fun `catalog folds groups into sections and hides`() {
        fun ch(name: String, group: String) = Channel(name, "u:$name", group)
        val channels = listOf(ch("NBC", "US Locals"), ch("ESPN", "NFL"), ch("NBA TV", "NBA"), ch("CNN", "News"), ch("Calm", "Relax"))
        val catalog = ChannelCatalog(channels)
        val top = catalog.categories(setOf("u:CNN"))
        // Lone groups keep their own names ("US Locals" is the only Local group); NFL and NBA make a Sports section.
        assertEquals(listOf("All channels", "Favorites", "News", "Relax", "Sports", "US Locals"), top.map { it.name })
        val sports = top.first { it.name == "Sports" }
        assertTrue(sports.isSection)
        assertEquals(2, sports.count)
        assertEquals(listOf("NBA", "NFL"), catalog.subcategories(sports.id).map { it.name })
        assertEquals(listOf("NBA TV", "ESPN"), catalog.channelsIn(sports.id, emptySet()).map { it.name })
        assertEquals(sports.id, catalog.parentOf("NFL")?.id)

        // Hiding a section hides its groups' channels everywhere but Favorites.
        val hidden = ChannelCatalog(channels, setOf(sports.id, "News"))
        assertEquals(listOf("NBC", "Calm"), hidden.channels.map { it.name })
        assertEquals(listOf("All channels", "Favorites", "Relax", "US Locals"), hidden.categories(setOf("u:CNN")).map { it.name })
        assertEquals(listOf("CNN"), hidden.channelsIn(ChannelCategory.FAVORITES, setOf("u:CNN")).map { it.name })
        assertEquals(listOf("News", "Sports"), hidden.hiddenCategories.map { it.name })
    }

    @Test
    fun `vod catalog merges sorts hides and shows newest first`() {
        fun d(s: Long) = Instant.ofEpochSecond(s)
        val catalog = VodCatalog(
            listOf(VodCategory("1", "Action"), VodCategory("2", "Action 4K"), VodCategory("3", "Comedy"), VodCategory("4", "Adventure")),
            listOf(
                VodItem(VodKind.Movie, "a", "Old", categoryId = "2", added = d(1)),
                VodItem(VodKind.Movie, "b", "Undated", categoryId = "1"),
                VodItem(VodKind.Movie, "c", "New", categoryId = "1", added = d(9), moreCategoryIds = listOf("2")),
                VodItem(VodKind.Movie, "d", "Funny", categoryId = "3", added = d(5)),
            ),
        )
        val t = catalog.tidied(setOf("3"))
        assertEquals(listOf("Action", "Adventure"), t.categories.map { it.name })
        assertEquals(listOf("New", "Old", "Undated"), t.items.map { it.name })
        assertEquals("1", t.items[0].categoryId)
        assertEquals(emptyList(), t.items[0].moreCategoryIds)
        assertEquals("1", t.items[1].categoryId)
        assertEquals(listOf("Comedy"), catalog.hiddenCategories(setOf("3")).map { it.name })
    }
}
