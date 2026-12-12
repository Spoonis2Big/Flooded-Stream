' Builds the ContentNode tree the Live TV screen shows:
'   root
'     All channels      (id "all")        -> channel nodes
'     Favorites         (id "favorites")  -> copies of the favorite channels
'     <each group>      (id "group")      -> copies of its channels, in playlist order
' A node can only have one parent, so groups and favorites hold copies of the channel nodes. Each channel's
' changing state (favorite, guide data) lives in one shared "info" node that every copy points to.
'
' Channel nodes are ContentNodes ready for the Video node (title, url, streamFormat, HDPosterUrl, live) plus:
'   number    position in All channels, from 1
'   streamId  Xtream stream id ("" for plain M3U playlists), used for guide data
'   alternates other versions' URLs, tried in order when url fails (see Duplicates.brs)
'   info      ContentNode with isFavorite, epgState ("" | "queued" | "loading" | "done" | "failed"),
'             programmes (see Epg.brs) and streamId

function fsBuildCatalog(channels as Object, favoriteUrls as Object) as Object
    favorites = {}
    favorites.SetModeCaseSensitive()
    for each url in favoriteUrls
        favorites[url] = true
    end for

    root = CreateObject("roSGNode", "ContentNode")
    all = fsCatalogCategory(root, "all", "All channels")
    fav = fsCatalogCategory(root, "favorites", "Favorites")

    groups = {}
    groups.SetModeCaseSensitive()
    order = []
    number = 0
    for each c in channels
        number = number + 1
        info = CreateObject("roSGNode", "ContentNode")
        alternates = c.alternates
        if alternates = invalid then alternates = []
        isFavorite = favorites.DoesExist(c.url)
        for each url in alternates ' saved under another version of the channel
            if favorites.DoesExist(url) then isFavorite = true
        end for
        info.AddFields({ isFavorite: isFavorite, epgState: "", programmes: [], streamId: c.streamId })

        node = all.CreateChild("ContentNode")
        node.SetFields({ title: c.name, url: c.url, streamFormat: fsStreamFormat(c.url), HDPosterUrl: c.logo, SDPosterUrl: c.logo, live: true })
        node.AddFields({ number: number, streamId: c.streamId, tvgId: c.tvgId, info: info, alternates: alternates })

        group = c.group
        if group = "" then group = "Uncategorized"
        if not groups.DoesExist(group) then
            groupNode = CreateObject("roSGNode", "ContentNode")
            groupNode.SetFields({ id: "group", title: group })
            groups[group] = groupNode
            order.Push(groupNode)
        end if
        groups[group].AppendChild(node.Clone(false))
        if info.isFavorite then fav.AppendChild(node.Clone(false))
    end for

    for each groupNode in order
        root.AppendChild(groupNode)
    end for
    return root
end function

function fsCatalogCategory(root as Object, id as String, title as String) as Object
    node = root.CreateChild("ContentNode")
    node.SetFields({ id: id, title: title })
    return node
end function

' Copies of the channels in "all" whose name, or current programme, contains every word of the query.
function fsSearchChannels(all as Object, query as String, max as Integer) as Object
    results = CreateObject("roSGNode", "ContentNode")
    results.SetFields({ id: "search", title: "Search" })
    words = []
    for each w in LCase(query).Split(" ")
        if w <> "" then words.Push(w)
    end for
    if words.Count() = 0 then return results

    now = fsNow()
    for each channel in all.GetChildren(-1, 0)
        text = LCase(channel.title)
        info = channel.info
        if info <> invalid and info.epgState = "done" then
            programmes = info.programmes
            i = fsProgrammeAt(programmes, now)
            if i >= 0 then text = text + " " + LCase(programmes[i].title)
        end if
        found = true
        for each w in words
            if Instr(1, text, w) = 0 then
                found = false
                exit for
            end if
        end for
        if found then
            results.AppendChild(channel.Clone(false))
            if results.GetChildCount() >= max then exit for
        end if
    end for
    return results
end function
