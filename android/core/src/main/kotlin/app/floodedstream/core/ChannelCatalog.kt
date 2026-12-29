package app.floodedstream.core

import java.time.Instant

/**
 * A category entry: All channels, Favorites, a section (several playlist groups under one heading), or one group.
 * [parent] is the section a group is listed under.
 */
data class ChannelCategory(
    val id: String,
    val name: String,
    val count: Int,
    val parent: String? = null,
    val isSection: Boolean = false,
) {
    /** All channels and Favorites, which can't be hidden. */
    val isBuiltIn: Boolean get() = id == ALL || id == FAVORITES

    companion object {
        const val ALL = "__all"
        const val FAVORITES = "__favorites"
        internal const val SECTION_PREFIX = "__section:"
    }
}

/**
 * Groups live channels the way every Flooded Stream app shows them: groups are folded into sections (see
 * [CategoryRules]), and sections and groups are listed A–Z, with channels in the provider's order. Categories in
 * [hidden] (group names or section ids) are left out, and so are their channels, except from Favorites.
 */
class ChannelCatalog(val everyChannel: List<Channel>, val hidden: Set<String> = emptySet()) {
    private val byGroup: Map<String, List<Channel>> = everyChannel.groupBy { it.group ?: OTHER } // keeps first-seen order
    private val topLevel: List<ChannelCategory>
    private val children: Map<String, List<ChannelCategory>>

    private val byUrl: Map<String, Channel> by lazy {
        HashMap<String, Channel>(everyChannel.size * 2).apply { for (c in everyChannel) for (url in c.streamUrls) put(url, c) }
    }

    /** The favorites last asked for: screens ask on every redraw, and finding them means going through every channel. */
    @Volatile private var lastFavorites: Pair<Set<String>, List<Channel>>? = null

    /** Hidden categories this playlist has, A–Z, for the settings screen. */
    val hiddenCategories: List<ChannelCategory>

    /** The channels shown: those in hidden categories are left out. */
    val channels: List<Channel>

    init {
        // Sections with at least two groups; a lone group stands on its own.
        val sectionGroups = LinkedHashMap<String, MutableList<String>>()
        for (g in byGroup.keys) CategoryRules.section(g)?.let { sectionGroups.getOrPut(it) { ArrayList() } += g }
        sectionGroups.entries.removeAll { it.value.size < 2 }
        val sectionOf = HashMap<String, String>()
        for ((s, list) in sectionGroups) for (g in list) sectionOf[g] = ChannelCategory.SECTION_PREFIX + s

        fun entry(g: String, parent: String?) = ChannelCategory(g, g, byGroup[g]?.size ?: 0, parent)

        val top = ArrayList<ChannelCategory>()
        val kids = HashMap<String, List<ChannelCategory>>()
        val hiddenList = ArrayList<ChannelCategory>()
        for (g in byGroup.keys) if (g !in sectionOf) (if (g in hidden) hiddenList else top) += entry(g, null)
        for ((s, list) in sectionGroups) {
            val id = ChannelCategory.SECTION_PREFIX + s
            val visible = CategoryRules.sortedAZ(list.filter { it !in hidden }) { it }.map { entry(it, id) }
            val section = ChannelCategory(id, s, visible.sumOf { it.count }, isSection = true)
            hiddenList += list.filter { it in hidden }.map { entry(it, id) }
            if (id in hidden) {
                hiddenList += section
            } else if (visible.isNotEmpty()) {
                top += section
                kids[id] = visible
            }
        }
        topLevel = CategoryRules.sortedAZ(top) { it.name }
        children = kids
        hiddenCategories = CategoryRules.sortedAZ(hiddenList) { it.name }
        channels = if (hidden.isEmpty()) everyChannel else everyChannel.filter { c ->
            val g = c.group ?: OTHER
            g !in hidden && sectionOf[g]?.let { it in hidden } != true
        }
    }

    /** The channel with this stream address, as its preferred version or a backup. */
    fun byUrl(url: String): Channel? = byUrl[url]

    private fun favoriteChannels(favorites: Set<String>): List<Channel> {
        lastFavorites?.let { (set, list) -> if (set == favorites) return list }
        return everyChannel.filter { it.isIn(favorites) }.also { lastFavorites = favorites to it }
    }

    /**
     * All channels, Favorites, then the sections and groups A–Z. With [subcategories], each section is followed by its
     * groups (their parent is set).
     */
    fun categories(favorites: Set<String>, subcategories: Boolean = false): List<ChannelCategory> = buildList {
        add(ChannelCategory(ChannelCategory.ALL, "All channels", channels.size))
        add(ChannelCategory(ChannelCategory.FAVORITES, "Favorites", favoriteChannels(favorites).size))
        for (c in topLevel) {
            add(c)
            if (subcategories && c.isSection) addAll(children[c.id].orEmpty())
        }
    }

    /** The groups in a section, A–Z (empty for anything else). */
    fun subcategories(id: String): List<ChannelCategory> = children[id].orEmpty()

    /** The section a group is listed under, if any. */
    fun parentOf(id: String): ChannelCategory? = topLevel.firstOrNull { it.isSection && children[it.id]?.any { c -> c.id == id } == true }

    fun channelsIn(categoryId: String, favorites: Set<String>): List<Channel> = when (categoryId) {
        ChannelCategory.ALL -> channels
        ChannelCategory.FAVORITES -> favoriteChannels(favorites)
        else -> children[categoryId]?.flatMap { byGroup[it.id].orEmpty() }
            ?: if (categoryId in hidden) emptyList() else byGroup[categoryId].orEmpty()
    }

    /** Channels whose name, or whose programme on now, contains [query]. */
    fun search(query: String, epg: EpgIndex, now: Instant): List<Channel> {
        val q = query.trim()
        if (q.isEmpty()) return channels
        return channels.filter { c ->
            c.name.contains(q, ignoreCase = true) || epg.now(c, now)?.title?.contains(q, ignoreCase = true) == true
        }
    }

    companion object {
        const val OTHER = "Other"
    }
}
