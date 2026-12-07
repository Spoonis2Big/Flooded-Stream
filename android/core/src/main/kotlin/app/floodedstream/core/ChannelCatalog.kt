package app.floodedstream.core

import java.time.Instant

/** A sidebar entry: All channels, Favorites, or one playlist group. */
data class ChannelCategory(val id: String, val name: String, val count: Int) {
    companion object {
        const val ALL = "__all"
        const val FAVORITES = "__favorites"
    }
}

/** Groups live channels the way every Flooded Stream app shows them: categories first, in the provider's order. */
class ChannelCatalog(val channels: List<Channel>) {
    private val byGroup: Map<String, List<Channel>> = channels.groupBy { it.group ?: OTHER } // groupBy keeps first-seen order

    fun categories(favorites: Set<String>): List<ChannelCategory> = buildList {
        add(ChannelCategory(ChannelCategory.ALL, "All channels", channels.size))
        add(ChannelCategory(ChannelCategory.FAVORITES, "Favorites", channels.count { it.streamUrl in favorites }))
        byGroup.forEach { (name, list) -> add(ChannelCategory(name, name, list.size)) }
    }

    fun channelsIn(categoryId: String, favorites: Set<String>): List<Channel> = when (categoryId) {
        ChannelCategory.ALL -> channels
        ChannelCategory.FAVORITES -> channels.filter { it.streamUrl in favorites }
        else -> byGroup[categoryId].orEmpty()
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
