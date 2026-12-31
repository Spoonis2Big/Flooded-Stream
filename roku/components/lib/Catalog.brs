' Builds the ContentNode tree the Live TV screen shows:
'   root
'     All channels      (id "all")        -> channel nodes
'     Favorites         (id "favorites")  -> copies of the favorite channels
'     then A-Z, each one of:
'     <group>           (id "group")      -> copies of its channels, in playlist order
'     <section>         (id "section")    -> copies of the channels of its groups, followed in root by
'       <group>         (id "group", parent = the section's title), each of those groups
' Groups are folded into sections by keyword (see fsCatSection in Categories.brs) when a section gets two or more.
' Groups the user moved (moved: group name -> section, "" = on its own) go there instead, even if they are the only one.
' Every category node has a "key" field: the group's name, or "section:<title>", as kept in the hidden list.
' Hidden categories (a set of keys) are left out, with their channels, except from Favorites.
'
' A node can only have one parent, so groups and favorites hold copies of the channel nodes. Each channel's
' changing state (favorite, guide data) lives in one shared "info" node that every copy points to.
'
' Channel nodes are ContentNodes ready for the Video node (title, url, streamFormat, HDPosterUrl, live) plus:
'   number    position in All channels, from 1
'   streamId  Xtream stream id ("" for plain M3U playlists), used for guide data
'   group     its playlist group
'   alternates other versions' URLs, tried in order when url fails (see Duplicates.brs)
'   info      ContentNode with isFavorite, epgState ("" | "queued" | "loading" | "done" | "failed"),
'             programmes (see Epg.brs) and streamId

function fsBuildCatalog(channels as Object, favoriteUrls as Object, hidden = invalid as Dynamic, moved = invalid as Dynamic) as Object
    if hidden = invalid then hidden = {}
    if moved = invalid then moved = {}
    favorites = {}
    favorites.SetModeCaseSensitive()
    for each url in favoriteUrls
        favorites[url] = true
    end for

    ' The groups, in playlist order, and the sections with two or more of them.
    groupNames = []
    seen = {}
    seen.SetModeCaseSensitive()
    for each c in channels
        group = fsCatalogGroup(c)
        if not seen.DoesExist(group) then
            seen[group] = true
            groupNames.Push(group)
        end if
    end for
    layout = fsCatalogLayout(groupNames, hidden, moved)
    sectionOf = layout.sectionOf

    root = CreateObject("roSGNode", "ContentNode")
    all = fsCatalogCategory(root, "all", "All channels", "")
    fav = fsCatalogCategory(root, "favorites", "Favorites", "")

    groups = {} ' visible group name -> its node (not yet in root)
    groups.SetModeCaseSensitive()
    number = 0
    for each c in channels
        info = CreateObject("roSGNode", "ContentNode")
        alternates = c.alternates
        if alternates = invalid then alternates = []
        isFavorite = favorites.DoesExist(c.url)
        for each url in alternates ' saved under another version of the channel
            if favorites.DoesExist(url) then isFavorite = true
        end for
        info.AddFields({ isFavorite: isFavorite, epgState: "", programmes: [], streamId: c.streamId })

        group = fsCatalogGroup(c)
        section = sectionOf[group]
        isHidden = hidden.DoesExist(group) or (section <> invalid and hidden.DoesExist("section:" + section))
        node = CreateObject("roSGNode", "ContentNode")
        node.SetFields({ title: c.name, url: c.url, streamFormat: fsStreamFormat(c.url), HDPosterUrl: c.logo, SDPosterUrl: c.logo, live: true })
        node.AddFields({ number: 0, streamId: c.streamId, tvgId: c.tvgId, group: group, info: info, alternates: alternates })
        if not isHidden then
            number = number + 1
            node.number = number
            all.AppendChild(node)
            groupNode = groups[group]
            if groupNode = invalid then
                groupNode = CreateObject("roSGNode", "ContentNode")
                groupNode.SetFields({ id: "group", title: group })
                parent = ""
                if section <> invalid then parent = section
                groupNode.AddFields({ key: group, parent: parent })
                groups[group] = groupNode
            end if
            groupNode.AppendChild(node.Clone(false))
        end if
        if info.isFavorite then fav.AppendChild(node.Clone(false))
    end for

    root.AddFields({ groupNames: groupNames })
    fsCatalogArrange(root, groups, layout)
    return root
end function

' Lists the groups and sections in root, after All channels and Favorites, as layout has them. groups: name -> node.
' Section nodes already in root are used again when their groups are the same: copying channels takes time.
sub fsCatalogArrange(root as Object, groups as Object, layout as Object)
    old = {}
    old.SetModeCaseSensitive()
    for each node in root.GetChildren(-1, 0)
        if node.id = "section" then old[node.title] = node
    end for
    builtIn = 0
    while builtIn < root.GetChildCount() and root.GetChild(builtIn).key = ""
        builtIn = builtIn + 1
    end while
    root.RemoveChildrenIndex(root.GetChildCount() - builtIn, builtIn)

    for each entry in layout.top
        if entry.isSection then
            names = FormatJson(entry.groups)
            node = old[entry.name]
            if node = invalid or node.groupsInside <> names then
                node = CreateObject("roSGNode", "ContentNode")
                node.SetFields({ id: "section", title: entry.name })
                node.AddFields({ key: "section:" + entry.name, parent: "", groupsInside: names })
                for each group in entry.groups
                    if groups[group] <> invalid then
                        for each channel in groups[group].GetChildren(-1, 0)
                            node.AppendChild(channel.Clone(false))
                        end for
                    end if
                end for
            end if
            root.AppendChild(node)
            for each group in entry.groups
                if groups[group] <> invalid then
                    groups[group].parent = entry.name
                    root.AppendChild(groups[group])
                end if
            end for
        else if groups[entry.name] <> invalid then
            groups[entry.name].parent = ""
            root.AppendChild(groups[entry.name])
        end if
    end for
end sub

' Where the groups go: { sectionOf: group -> section (sections of two or more groups, or with one moved there), top: the entries A-Z, each
' { name, isSection, groups: the section's shown groups A-Z } }. Hidden groups and sections are left out.
function fsCatalogLayout(groupNames as Object, hidden as Object, moved as Object) as Object
    chosen = {} ' sections the user moved a group to
    chosen.SetModeCaseSensitive()
    sectionGroups = {}
    sectionGroups.SetModeCaseSensitive()
    for each group in groupNames
        if moved.DoesExist(group) then
            section = moved[group]
            chosen[section] = true
        else
            section = fsCatSection(group)
        end if
        if section <> "" then
            if sectionGroups[section] = invalid then sectionGroups[section] = []
            sectionGroups[section].Push(group)
        end if
    end for
    sectionOf = {}
    sectionOf.SetModeCaseSensitive()
    top = []
    for each section in sectionGroups
        list = sectionGroups[section]
        if list.Count() > 1 or chosen.DoesExist(section) then
            shown = []
            for each group in fsCatSortNames(list)
                sectionOf[group] = section
                if not hidden.DoesExist(group) then shown.Push(group)
            end for
            if shown.Count() > 0 and not hidden.DoesExist("section:" + section) then top.Push({ name: section, isSection: true, groups: shown })
        end if
    end for
    for each group in groupNames
        if sectionOf[group] = invalid and not hidden.DoesExist(group) then top.Push({ name: group, isSection: false, groups: [] })
    end for
    fsCatSortAZ(top, "name")
    return { sectionOf: sectionOf, top: top }
end function

function fsCatalogGroup(c as Object) as String
    if c.group = "" then return "Other"
    return c.group
end function

function fsCatalogCategory(root as Object, id as String, title as String, parent as String) as Object
    node = root.CreateChild("ContentNode")
    node.SetFields({ id: id, title: title })
    node.AddFields({ key: "", parent: parent })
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
