' Rows: 0 is the search box, then Channels, Movies and Series. m.found holds, for each of those three (by row),
' { title, content: the results or invalid, status: why there are none (yet) }.

sub init()
    m.rows = m.top.FindNode("rows")
    m.channelList = m.top.FindNode("channelList")
    m.grid = m.top.FindNode("grid")
    m.empty = m.top.FindNode("empty")
    m.heading = m.top.FindNode("heading")

    m.rows.ObserveField("itemFocused", "onRowFocused")
    m.rows.ObserveField("itemSelected", "onRowSelected")
    m.channelList.ObserveField("itemFocused", "requestVisibleEpg")
    m.channelList.ObserveField("itemSelected", "onChannelSelected")
    m.grid.ObserveField("itemSelected", "onItemSelected")
    m.top.ObserveField("focusedChild", "onFocusChanged")

    m.requestNumber = 0
    m.returnToResults = false
    clear()
end sub

sub clear()
    m.query = ""
    m.requestNumber = m.requestNumber + 1 ' answers still on their way are for an old search
    m.found = [invalid, { title: "Channels", content: invalid, status: "" }, { title: "Movies", content: invalid, status: "" }, { title: "Series", content: invalid, status: "" }]
    content = CreateObject("roSGNode", "ContentNode")
    for i = 0 to 3
        content.CreateChild("ContentNode").title = rowTitle(i)
    end for
    m.rows.content = content
    m.row = 0
    showRow(0)
end sub

sub onSettingsChange()
    clear()
end sub

' The channels were loaded again: find them in the new list.
sub onChannelsChange()
    if m.query = "" then return
    searchChannels()
    showRow(m.row)
end sub

function rowTitle(row as Integer) as String
    if row = 0 then
        if m.query = "" then return "Search everything..."
        return "Search: " + Chr(34) + m.query + Chr(34)
    end if
    kind = m.found[row]
    if m.query = "" then return kind.title
    if kind.content <> invalid then return kind.title + "  (" + kind.content.GetChildCount().ToStr() + ")"
    return kind.title + "  ..."
end function

sub updateTitles()
    for i = 0 to 3
        m.rows.content.GetChild(i).title = rowTitle(i)
    end for
end sub

' ---------- searching ----------

sub openSearch()
    dialog = CreateObject("roSGNode", "StandardKeyboardDialog")
    dialog.title = "Search everything"
    dialog.message = ["A channel, what's on now, a movie or a series."]
    dialog.text = m.query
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
    m.rows.SetFocus(true)
    if dialog.buttonSelected <> 0 or query = "" then return

    clear()
    m.query = query
    searchChannels()
    for row = 2 to 3
        m.found[row].status = "Searching..."
    end for
    updateTitles()
    ' Movies, then series: a whole library at a time is enough for a Roku's memory.
    searchLibrary("movie")
    m.rows.jumpToItem = 1
    showRow(1)
end sub

sub searchChannels()
    kind = m.found[1]
    if m.top.channels = invalid then
        kind.content = CreateObject("roSGNode", "ContentNode")
    else
        kind.content = fsSearchChannels(m.top.channels, m.query, 300)
    end if
    kind.status = "No channels match."
    updateTitles()
end sub

sub searchLibrary(kind as String)
    task = CreateObject("roSGNode", "VodTask")
    task.AddFields({ requestNumber: m.requestNumber })
    task.settings = m.top.settings
    task.kind = kind
    task.mode = "search"
    task.param = m.query
    task.ObserveField("finished", "onLibrarySearched")
    task.control = "RUN"
    m.task = task
end sub

sub onLibrarySearched(event as Object)
    task = event.GetRoSGNode()
    if task.requestNumber <> m.requestNumber then return
    m.task = invalid
    row = 2
    if task.kind = "series" then row = 3
    kind = m.found[row]
    if task.error <> "" then
        kind.content = CreateObject("roSGNode", "ContentNode")
        kind.status = task.error
    else
        kind.content = task.content
        kind.status = "No " + LCase(kind.title) + " match."
    end if
    updateTitles()
    if task.kind = "movie" then searchLibrary("series")

    ' Nothing found so far, and the user hasn't gone elsewhere: go on to what was found now.
    if m.row > 0 and m.row < row and resultCount(m.row) = 0 and resultCount(row) > 0 and m.rows.HasFocus() then
        m.rows.jumpToItem = row
        showRow(row)
    else if m.row = row then
        showRow(row)
    end if
end sub

function resultCount(row as Integer) as Integer
    if row < 1 or m.found[row].content = invalid then return 0
    return m.found[row].content.GetChildCount()
end function

' ---------- showing ----------

sub onRowFocused()
    if m.rows.itemFocused >= 0 then showRow(m.rows.itemFocused)
end sub

sub showRow(row as Integer)
    m.row = row
    count = resultCount(row)
    m.channelList.visible = row = 1 and count > 0
    m.grid.visible = row > 1 and count > 0
    m.empty.visible = count = 0
    if count = 0 and (m.channelList.HasFocus() or m.grid.HasFocus()) then m.rows.SetFocus(true)
    if row = 0 or m.query = "" then
        m.heading.text = "Search"
        m.empty.text = "Press OK to search live channels, what's on now, movies and series."
        if m.query <> "" then m.empty.text = "Press OK to search again."
        return
    end if

    kind = m.found[row]
    m.heading.text = kind.title + " matching " + Chr(34) + m.query + Chr(34)
    m.empty.text = kind.status
    if count = 0 then return
    list = resultList()
    if list.content = invalid or not list.content.IsSameNode(kind.content) then list.content = kind.content
    requestVisibleEpg()
end sub

' The list on the right that shows this row's results.
function resultList() as Object
    if m.row = 1 then return m.channelList
    return m.grid
end function

sub onRowSelected()
    if m.rows.itemSelected = 0 then
        openSearch()
    else if resultCount(m.row) > 0 then
        resultList().SetFocus(true)
    end if
end sub

sub onChannelSelected()
    m.top.playRequest = { list: m.channelList.content, index: m.channelList.itemSelected }
end sub

sub onItemSelected()
    m.returnToResults = true
    m.top.openItem = m.grid.content.GetChild(m.grid.itemSelected)
end sub

' Guide data for the channels on screen, and a few below.
sub requestVisibleEpg()
    if m.row <> 1 or not m.channelList.visible then return
    focus = m.channelList.itemFocused
    if focus < 0 then focus = 0
    fsRequestEpg(m.channelList.content, focus - 3, focus + 9)
end sub

' ---------- focus ----------

sub onFocusChanged()
    if not m.top.HasFocus() then return
    ' Coming back from a movie or series: back to the poster that was opened.
    if m.returnToResults and resultCount(m.row) > 0 then
        resultList().SetFocus(true)
    else
        m.rows.SetFocus(true)
    end if
    m.returnToResults = false
end sub

sub reveal(params as Object)
    if m.row = 1 and resultCount(1) > 0 then
        if m.channelList.content.IsSameNode(params.list) then m.channelList.jumpToItem = params.index
        m.channelList.SetFocus(true)
    else
        m.rows.SetFocus(true)
    end if
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if m.channelList.HasFocus() or m.grid.HasFocus() then
        if key = "back" or key = "left" then
            m.rows.SetFocus(true)
            return true
        end if
    else if m.rows.HasFocus() then
        if key = "right" and resultCount(m.row) > 0 then
            resultList().SetFocus(true)
            return true
        end if
    end if
    return false
end function
