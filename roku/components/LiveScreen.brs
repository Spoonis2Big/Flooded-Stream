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
    if root = invalid then return

    m.categoryRows = CreateObject("roSGNode", "ContentNode")
    m.categoryRows.CreateChild("ContentNode").title = searchTitle()
    for i = 0 to root.GetChildCount() - 1
        category = root.GetChild(i)
        if category.id = "favorites" then m.favoritesNode = category
        if category.id = "all" then m.allNode = category
        m.categoryRows.CreateChild("ContentNode").title = categoryTitle(category)
    end for
    m.categories.content = m.categoryRows

    ' Open on Favorites when there are some, otherwise All channels.
    row = 1
    if m.favoritesNode <> invalid and m.favoritesNode.GetChildCount() > 0 then row = 2
    m.categories.jumpToItem = row
    showCategory(row)
end sub

function categoryTitle(category as Object) as String
    return category.title + "  (" + category.GetChildCount().ToStr() + ")"
end function

function searchTitle() as String
    if m.searchQuery = "" then return "Search..."
    return "Search: " + Chr(34) + m.searchQuery + Chr(34) + "  (" + m.searchNode.GetChildCount().ToStr() + ")"
end function

function categoryAt(row as Integer) as Dynamic
    if row = 0 then return m.searchNode
    root = m.top.content
    if root = invalid or row < 1 or row > root.GetChildCount() then return invalid
    return root.GetChild(row - 1)
end function

function rowOf(list as Object) as Integer
    if list.IsSameNode(m.searchNode) then return 0
    root = m.top.content
    for i = 0 to root.GetChildCount() - 1
        if root.GetChild(i).IsSameNode(list) then return i + 1
    end for
    return -1
end function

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
        end if
    end if
    return false
end function
