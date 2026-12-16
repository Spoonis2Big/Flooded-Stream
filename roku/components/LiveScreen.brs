' Category rows: 0 is Search, then the children of content (All channels, Favorites, groups).

sub init()
    m.categories = m.top.FindNode("categories")
    m.channels = m.top.FindNode("channels")
    m.empty = m.top.FindNode("empty")
    m.heading = m.top.FindNode("heading")

    m.categories.ObserveField("itemFocused", "onCategoryFocused")
    m.categories.ObserveField("itemSelected", "onCategorySelected")
    m.channels.ObserveField("itemFocused", "onChannelFocused")
    m.channels.ObserveField("itemSelected", "onChannelSelected")
    m.top.ObserveField("focusedChild", "onFocusChanged")
    m.top.ObserveField("visible", "onVisibleChange")

    m.refresh = m.top.FindNode("refresh")
    m.refresh.ObserveField("fire", "requestVisibleEpg")

    m.favorites = fsLoadFavorites()
    m.searchNode = CreateObject("roSGNode", "ContentNode")
    m.searchQuery = ""
end sub

sub onContentChange()
    root = m.top.content
    m.favoritesNode = invalid
    m.allNode = invalid
    m.searchNode = CreateObject("roSGNode", "ContentNode")
    m.searchQuery = ""
    m.openSection = ""
    if root = invalid then return

    for i = 0 to root.GetChildCount() - 1
        category = root.GetChild(i)
        if category.id = "favorites" then m.favoritesNode = category
        if category.id = "all" then m.allNode = category
    end for
    buildRows()

    ' Open on Favorites when there are some, otherwise All channels.
    row = 1
    if m.favoritesNode <> invalid and m.favoritesNode.GetChildCount() > 0 then row = 2
    m.categories.jumpToItem = row
    showCategory(row)
end sub

' The category rows: Search, then the top-level categories, with the groups of the open section under it.
sub buildRows()
    root = m.top.content
    m.rowNodes = [m.searchNode]
    m.categoryRows = CreateObject("roSGNode", "ContentNode")
    m.categoryRows.CreateChild("ContentNode").title = searchTitle()
    if root <> invalid then
        for each category in root.GetChildren(-1, 0)
            if category.parent = "" or category.parent = m.openSection then
                m.rowNodes.Push(category)
                m.categoryRows.CreateChild("ContentNode").title = categoryTitle(category)
            end if
        end for
    end if
    m.categories.content = m.categoryRows
end sub

function categoryTitle(category as Object) as String
    title = category.title + "  (" + category.GetChildCount().ToStr() + ")"
    if category.id = "section" then
        if category.title = m.openSection then return "-  " + title
        return "+  " + title
    end if
    if category.parent <> "" then return "      " + title
    return title
end function

function searchTitle() as String
    if m.searchQuery = "" then return "Search..."
    return "Search: " + Chr(34) + m.searchQuery + Chr(34) + "  (" + m.searchNode.GetChildCount().ToStr() + ")"
end function

function categoryAt(row as Integer) as Dynamic
    if m.rowNodes = invalid or row < 0 or row >= m.rowNodes.Count() then return invalid
    if row = 0 then return m.searchNode
    return m.rowNodes[row]
end function

' The row showing list, opening its section when it is a group inside one. -1 when it isn't listed.
function rowOf(list as Object) as Integer
    if list.IsSameNode(m.searchNode) then return 0
    if m.rowNodes = invalid then return -1
    for i = 1 to m.rowNodes.Count() - 1
        if m.rowNodes[i].IsSameNode(list) then return i
    end for
    if list.parent <> invalid and list.parent <> "" and list.parent <> m.openSection then
        m.openSection = list.parent
        buildRows()
        return rowOf(list)
    end if
    return -1
end function

' OK on a section shows or hides its groups.
sub toggleSection(row as Integer)
    section = categoryAt(row)
    if m.openSection = section.title then
        m.openSection = ""
    else
        m.openSection = section.title
    end if
    buildRows()
    m.categories.jumpToItem = rowOf(section)
end sub

sub showCategory(row as Integer)
    if row < 0 then return ' the list hasn't drawn yet
    category = categoryAt(row)
    if category = invalid then return
    m.channels.content = category
    m.top.currentCategory = category
    count = category.GetChildCount()

    if row = 0 then
        if m.searchQuery = "" then
            m.heading.text = "Search"
        else
            m.heading.text = "Results for " + Chr(34) + m.searchQuery + Chr(34)
        end if
    else
        m.heading.text = category.title
    end if

    m.empty.visible = count = 0
    if row = 0 and m.searchQuery = "" then
        m.empty.text = "Press OK to search channels by name, or by what's on now."
    else if row = 0 then
        m.empty.text = "No channels match. Press OK to search again."
    else if category.id = "favorites" then
        m.empty.text = "No favorites yet. Press * on a channel to add it."
    else if category.id = "section" then
        m.empty.text = "No channels in this section."
    else
        m.empty.text = "No channels in this category."
    end if
    requestVisibleEpg()
end sub

sub onCategoryFocused()
    showCategory(m.categories.itemFocused)
end sub

sub onCategorySelected()
    row = m.categories.itemSelected
    if row = 0 then
        openSearch()
    else if categoryAt(row) <> invalid and categoryAt(row).id = "section" then
        toggleSection(row)
    else if m.channels.content <> invalid and m.channels.content.GetChildCount() > 0 then
        m.channels.SetFocus(true)
    end if
end sub

sub onChannelFocused()
    requestVisibleEpg()
end sub

sub onChannelSelected()
    m.top.playRequest = { list: m.channels.content, index: m.channels.itemSelected }
end sub

sub onFocusChanged()
    ' The scene focuses this screen as a whole: pass focus on to the category list.
    if m.top.HasFocus() then m.categories.SetFocus(true)
end sub

sub onVisibleChange()
    if m.top.visible then
        m.refresh.control = "start"
        requestVisibleEpg()
    else
        m.refresh.control = "stop"
    end if
end sub

' Guide data for the channels on screen, and a few below.
sub requestVisibleEpg()
    list = m.channels.content
    if list = invalid or not m.top.visible then return
    focus = m.channels.itemFocused
    if focus < 0 then focus = 0
    fsRequestEpg(list, focus - 3, focus + 9)
end sub

' ---------- search ----------

sub openSearch()
    dialog = CreateObject("roSGNode", "StandardKeyboardDialog")
    dialog.title = "Search channels"
    dialog.message = ["A channel name, or the name of a programme on now."]
    dialog.text = m.searchQuery
    dialog.buttons = ["Search", "Cancel"]
    dialog.ObserveField("buttonSelected", "onSearchButton")
    dialog.ObserveField("wasClosed", "onSearchClosed")
    m.searchDialog = dialog
    m.top.GetScene().dialog = dialog
end sub

sub onSearchButton()
    dialog = m.searchDialog
    if dialog.buttonSelected = 0 then
        m.searchQuery = dialog.text.Trim()
        if m.allNode <> invalid then
            m.searchNode = fsSearchChannels(m.allNode, m.searchQuery, 300)
        else
            m.searchNode = CreateObject("roSGNode", "ContentNode")
        end if
        m.categoryRows.GetChild(0).title = searchTitle()
        showCategory(0)
    end if
    dialog.close = true
end sub

sub onSearchClosed()
    m.searchDialog = invalid
    if m.searchNode.GetChildCount() > 0 then
        m.channels.SetFocus(true)
    else
        m.categories.SetFocus(true)
    end if
end sub

' ---------- favorites ----------

sub toggleFavorite()
    list = m.channels.content
    index = m.channels.itemFocused
    if list = invalid or index < 0 or index >= list.GetChildCount() then return
    channel = list.GetChild(index)
    url = channel.url
    info = channel.info

    urls = [url]
    if channel.alternates <> invalid then urls.Append(channel.alternates)
    isFavorite = m.favorites.DoesExist(url)
    if info <> invalid then isFavorite = info.isFavorite
    if isFavorite then
        for each u in urls ' it may be saved under another version of the channel
            m.favorites.Delete(u)
        end for
        if info <> invalid then info.isFavorite = false
        if m.favoritesNode <> invalid then
            for i = m.favoritesNode.GetChildCount() - 1 to 0 step -1
                if m.favoritesNode.GetChild(i).url = url then m.favoritesNode.RemoveChildIndex(i)
            end for
        end if
        m.top.message = "Removed " + channel.title + " from Favorites"
    else
        m.favorites[url] = true
        if info <> invalid then info.isFavorite = true
        if m.favoritesNode <> invalid then m.favoritesNode.AppendChild(channel.Clone(false))
        m.top.message = "Added " + channel.title + " to Favorites"
    end if
    fsSaveFavorites(m.favorites)

    if m.favoritesNode <> invalid then
        row = rowOf(m.favoritesNode)
        if row >= 0 then m.categoryRows.GetChild(row).title = categoryTitle(m.favoritesNode)
        if m.channels.content.IsSameNode(m.favoritesNode) then m.empty.visible = m.favoritesNode.GetChildCount() = 0
    end if
end sub

' ---------- hiding categories ----------

sub askToHide(row as Integer)
    category = categoryAt(row)
    if row < 1 or category = invalid or category.key = invalid or category.key = "" then return
    kind = "category"
    if category.id = "section" then kind = "section"
    dialog = CreateObject("roSGNode", "StandardMessageDialog")
    dialog.title = "Hide " + Chr(34) + category.title + Chr(34) + "?"
    dialog.message = ["Its channels leave All channels and search (they stay in Favorites). Show it again in Settings."]
    dialog.buttons = ["Hide this " + kind, "Cancel"]
    dialog.ObserveField("buttonSelected", "onHideButton")
    m.hideDialog = dialog
    m.hideCategory = category
    m.top.GetScene().dialog = dialog
end sub

sub onHideButton()
    dialog = m.hideDialog
    category = m.hideCategory
    dialog.close = true
    m.hideDialog = invalid
    m.hideCategory = invalid
    m.categories.SetFocus(true)
    if dialog.buttonSelected <> 0 then return
    row = m.categories.itemFocused
    fsHideCategory(category.key, false)
    hideInTree(category)
    buildRows()
    if row >= m.rowNodes.Count() then row = m.rowNodes.Count() - 1
    m.categories.jumpToItem = row
    showCategory(row)
    m.top.message = "Hid " + category.title + ". Show it again in Settings."
end sub

' Takes a category, and its channels, out of the tree without loading the playlist again.
sub hideInTree(category as Object)
    root = m.top.content
    gone = {} ' group names
    gone.SetModeCaseSensitive()
    remove = [category]
    if category.id = "section" then
        for each node in root.GetChildren(-1, 0)
            if node.parent = category.title then
                remove.Push(node)
                gone[node.key] = true
            end if
        end for
        if m.openSection = category.title then m.openSection = ""
    else
        gone[category.key] = true
    end if

    ' A group inside a section leaves the section too, and an empty section goes.
    if category.parent <> "" then
        for each node in root.GetChildren(-1, 0)
            if node.id = "section" and node.title = category.parent then
                removeChannels(node, gone)
                left = 0
                for each other in root.GetChildren(-1, 0)
                    if other.parent = node.title and not other.IsSameNode(category) then left = left + 1
                end for
                if left = 0 then remove.Push(node)
            end if
        end for
    end if
    for each node in remove
        root.RemoveChild(node)
    end for
    removeChannels(m.allNode, gone)
end sub

sub removeChannels(list as Object, groups as Object)
    if list = invalid then return
    for i = list.GetChildCount() - 1 to 0 step -1
        if groups.DoesExist(list.GetChild(i).group) then list.RemoveChildIndex(i)
    end for
end sub

' ---------- called by the scene ----------

function reveal(params as Object) as Boolean
    list = params.list
    row = rowOf(list)
    if row < 0 then return false
    m.categories.jumpToItem = row
    showCategory(row)
    if params.index >= 0 and params.index < list.GetChildCount() then
        m.channels.jumpToItem = params.index
        m.channels.SetFocus(true)
    end if
    return true
end function

function categoryNamed(params as Object) as Dynamic
    root = m.top.content
    if root = invalid then return invalid
    for i = 0 to root.GetChildCount() - 1
        if root.GetChild(i).title = params.title then return root.GetChild(i)
    end for
    return m.allNode
end function

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if m.channels.HasFocus() then
        if key = "left" or key = "back" then
            m.categories.SetFocus(true)
            return true
        else if key = "options" then
            toggleFavorite()
            return true
        end if
    else if m.categories.HasFocus() then
        if key = "right" and m.channels.content <> invalid and m.channels.content.GetChildCount() > 0 then
            m.channels.SetFocus(true)
            return true
        else if key = "options" then
            askToHide(m.categories.itemFocused)
            return true
        end if
    end if
    return false
end function
