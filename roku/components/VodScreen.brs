' Category rows: 0 is Search, then Recently added, then the provider's categories A-Z (see fsVodCategoryList).

sub init()
    m.categories = m.top.FindNode("categories")
    m.grid = m.top.FindNode("grid")
    m.empty = m.top.FindNode("empty")
    m.heading = m.top.FindNode("heading")
    m.loadSoon = m.top.FindNode("loadSoon")

    m.categories.ObserveField("itemFocused", "onCategoryFocused")
    m.categories.ObserveField("itemSelected", "onCategorySelected")
    m.grid.ObserveField("itemSelected", "onItemSelected")
    m.loadSoon.ObserveField("fire", "loadFocusedCategory")
    m.top.ObserveField("focusedChild", "onFocusChanged")
    m.top.ObserveField("visible", "onVisibleChange")

    m.loaded = false
    m.cache = {}
    m.searchQuery = ""
    m.searchResults = invalid
    m.requestNumber = 0
    m.row = -1 ' the category row shown (itemFocused is -1 until the list has drawn)
end sub

sub onSettingsChange()
    m.row = -1
    m.loaded = false
    m.cache = {}
    m.categoryNodes = invalid
    m.searchQuery = ""
    m.searchResults = invalid
    m.grid.content = invalid
    if m.top.visible then onVisibleChange()
end sub

sub onVisibleChange()
    if m.top.visible and not m.loaded then
        m.loaded = true
        showStatus("Loading...")
        runTask("categories", "", "onCategoriesLoaded")
    end if
end sub

sub onFocusChanged()
    if not m.top.HasFocus() then return
    ' Coming back from a movie or series: back to the poster that was opened.
    if m.returnToGrid = true and m.grid.content <> invalid and m.grid.content.GetChildCount() > 0 then
        m.grid.SetFocus(true)
    else
        m.categories.SetFocus(true)
    end if
    m.returnToGrid = false
end sub

function noun() as String
    if m.top.kind = "series" then return "series"
    return "movies"
end function

' ---------- tasks ----------

' Starts a VodTask; only the newest request's answer is used.
sub runTask(mode as String, param as String, callback as String)
    m.requestNumber = m.requestNumber + 1
    task = CreateObject("roSGNode", "VodTask")
    task.AddFields({ requestNumber: m.requestNumber })
    task.settings = m.top.settings
    task.kind = m.top.kind
    task.mode = mode
    task.param = param
    task.ObserveField("finished", callback)
    task.control = "RUN"
    m.task = task
end sub

function currentAnswer(event as Object) as Dynamic
    task = event.GetRoSGNode()
    if task.requestNumber <> m.requestNumber then return invalid
    m.task = invalid
    return task
end function

sub onCategoriesLoaded(event as Object)
    task = currentAnswer(event)
    if task = invalid then return
    if task.error <> "" then
        m.loaded = false ' try again next time the tab is opened
        showStatus(task.error)
        return
    end if
    m.categoryNodes = task.content
    rows = CreateObject("roSGNode", "ContentNode")
    rows.CreateChild("ContentNode").title = searchTitle()
    for each category in m.categoryNodes.GetChildren(-1, 0)
        rows.CreateChild("ContentNode").title = category.title
    end for
    m.categories.content = rows
    ' Open on the provider's first category: Recently added downloads the whole library, so it waits until chosen.
    row = 1
    if m.categoryNodes.GetChildCount() > 1 then row = 2
    m.categories.jumpToItem = row
    showRow(row)
end sub

sub onItemsLoaded(event as Object)
    task = currentAnswer(event)
    if task = invalid then return
    if task.error <> "" then
        showStatus(task.error)
        return
    end if
    if task.mode = "search" then
        m.searchResults = task.content
        m.categories.content.GetChild(0).title = searchTitle()
        showItems(task.content, "Results for " + Chr(34) + m.searchQuery + Chr(34))
        if task.content.GetChildCount() > 0 then m.grid.SetFocus(true)
    else
        m.cache[task.param] = task.content
        ' Only show it if that category is still the one selected.
        if m.row >= 1 and m.categoryNodes.GetChild(m.row - 1).id = task.param then showItems(task.content, categoryTitle(m.row))
    end if
end sub

' ---------- showing ----------

function searchTitle() as String
    if m.searchQuery = "" then return "Search " + noun() + "..."
    return "Search: " + Chr(34) + m.searchQuery + Chr(34)
end function

function categoryTitle(row as Integer) as String
    if m.categoryNodes = invalid or row < 1 or row > m.categoryNodes.GetChildCount() then return ""
    return m.categoryNodes.GetChild(row - 1).title
end function

sub showStatus(text as String)
    m.grid.content = invalid
    m.heading.text = ""
    m.empty.text = text
    m.empty.visible = true
end sub

sub showItems(content as Object, heading as String)
    m.grid.content = content
    m.heading.text = heading + "  (" + content.GetChildCount().ToStr() + ")"
    m.empty.visible = content.GetChildCount() = 0
    m.empty.text = "Nothing here."
end sub

sub onCategoryFocused()
    showRow(m.categories.itemFocused)
end sub

sub showRow(row as Integer)
    if row < 0 or m.categoryNodes = invalid or row > m.categoryNodes.GetChildCount() then return
    m.row = row
    if row = 0 then
        m.loadSoon.control = "stop"
        if m.searchResults <> invalid then
            showItems(m.searchResults, "Results for " + Chr(34) + m.searchQuery + Chr(34))
        else
            showStatus("Press OK to search " + noun() + " by title.")
        end if
        return
    end if
    id = m.categoryNodes.GetChild(row - 1).id
    if m.cache.DoesExist(id) then
        m.loadSoon.control = "stop"
        showItems(m.cache[id], categoryTitle(row))
    else
        ' Wait a moment so scrolling through categories doesn't download each one.
        showStatus("Loading...")
        m.loadSoon.control = "start"
    end if
end sub

sub loadFocusedCategory()
    row = m.row
    if row < 1 or m.categoryNodes = invalid or row > m.categoryNodes.GetChildCount() then return
    runTask("items", m.categoryNodes.GetChild(row - 1).id, "onItemsLoaded")
end sub

sub onCategorySelected()
    if m.categories.itemSelected = 0 then
        openSearch()
    else if m.grid.content <> invalid and m.grid.content.GetChildCount() > 0 then
        m.grid.SetFocus(true)
    end if
end sub

sub onItemSelected()
    m.returnToGrid = true
    m.top.openItem = m.grid.content.GetChild(m.grid.itemSelected)
end sub

' ---------- search ----------

sub openSearch()
    dialog = CreateObject("roSGNode", "StandardKeyboardDialog")
    dialog.title = "Search " + noun()
    dialog.text = m.searchQuery
    dialog.buttons = ["Search", "Cancel"]
    dialog.ObserveField("buttonSelected", "onSearchButton")
    m.searchDialog = dialog
    m.top.GetScene().dialog = dialog
end sub

sub onSearchButton()
    dialog = m.searchDialog
    query = dialog.text.Trim()
    dialog.close = true
    m.searchDialog = invalid
    m.categories.SetFocus(true)
    if dialog.buttonSelected <> 0 or query = "" then return
    m.searchQuery = query
    m.categories.content.GetChild(0).title = searchTitle()
    showStatus("Searching...")
    runTask("search", query, "onItemsLoaded")
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if m.grid.HasFocus() then
        if key = "back" then
            m.categories.SetFocus(true)
            return true
        end if
        ' The grid handles ◀ itself except in the first column: from there, back to the categories.
        if key = "left" then
            m.categories.SetFocus(true)
            return true
        end if
    else if m.categories.HasFocus() then
        if key = "right" and m.grid.content <> invalid and m.grid.content.GetChildCount() > 0 then
            m.grid.SetFocus(true)
            return true
        else if key = "options" then
            askToHide(m.categories.itemFocused)
            return true
        end if
    end if
    return false
end function

' ---------- hiding categories ----------

sub askToHide(row as Integer)
    if m.categoryNodes = invalid or row < 1 or row > m.categoryNodes.GetChildCount() then return
    category = m.categoryNodes.GetChild(row - 1)
    if category.id = "recent" then return
    dialog = CreateObject("roSGNode", "StandardMessageDialog")
    dialog.title = "Hide " + Chr(34) + category.title + Chr(34) + "?"
    dialog.message = ["Its " + noun() + " leave the list, Recently added and search. Show it again in Settings."]
    dialog.buttons = ["Hide this category", "Cancel"]
    dialog.ObserveField("buttonSelected", "onHideButton")
    m.hideDialog = dialog
    m.hideRow = row
    m.top.GetScene().dialog = dialog
end sub

sub onHideButton()
    dialog = m.hideDialog
    row = m.hideRow
    dialog.close = true
    m.hideDialog = invalid
    m.categories.SetFocus(true)
    if dialog.buttonSelected <> 0 then return
    category = m.categoryNodes.GetChild(row - 1)
    fsHideCategory(m.top.kind + ":" + category.id, true)
    m.categoryNodes.RemoveChildIndex(row - 1)
    m.categories.content.RemoveChildIndex(row)
    ' Recently added and search results may hold its items.
    m.cache.Delete("recent")
    m.searchResults = invalid
    m.searchQuery = ""
    m.categories.content.GetChild(0).title = searchTitle()
    if row >= m.categories.content.GetChildCount() then row = m.categories.content.GetChildCount() - 1
    m.categories.jumpToItem = row
    showRow(row)
end sub
