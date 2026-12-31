sub init()
    m.form = m.top.FindNode("form")
    m.error = m.top.FindNode("error")
    m.form.ObserveField("itemSelected", "onRowSelected")
    m.top.ObserveField("focusedChild", "onFocusChanged")
    m.top.ObserveField("visible", "onVisibleChange")
    m.values = fsNewSettings()
    m.saved = fsNewSettings()
    m.rows = []
    render()
end sub

sub onSettingsChange()
    m.values = fsNewSettings()
    m.values.Append(m.top.settings)
    m.saved = fsNewSettings()
    m.saved.Append(m.top.settings)
    render()
end sub

sub onMessageChange()
    m.error.text = m.top.message
end sub

' Categories may have been hidden or moved since the form was drawn.
sub onVisibleChange()
    if m.top.visible then render()
end sub

sub onFocusChanged()
    if m.top.HasFocus() then m.form.SetFocus(true)
end sub

' Rebuilds the form rows for the current mode, keeping the focused row.
sub render()
    if m.values.mode = "m3u" then
        m.rows = [
            { key: "mode", label: "Source:  M3U playlist URL   (OK to change)" },
            { key: "playlistUrl", label: "Playlist URL:  " + orDash(m.values.playlistUrl) }
        ]
    else
        m.rows = [
            { key: "mode", label: "Source:  Xtream Codes login   (OK to change)" },
            { key: "server", label: "Server:  " + orDash(m.values.server) },
            { key: "username", label: "Username:  " + orDash(m.values.username) },
            { key: "password", label: "Password:  " + mask(m.values.password) }
        ]
    end if
    m.rows.Push({ key: "connect", label: "Connect" })
    startLabel = "When the app opens:  play the last channel"
    if m.values.autoplay = "no" then startLabel = "When the app opens:  show the channel list"
    m.rows.Push({ key: "autoplay", label: startLabel })
    tmdbLabel = "Movie details from TMDB:  off   (OK to add your free API key)"
    if m.values.tmdbKey <> "" then tmdbLabel = "Movie details from TMDB:  on   (key " + Left(m.values.tmdbKey, 4) + "...)"
    m.rows.Push({ key: "tmdbKey", label: tmdbLabel })
    hidden = fsHiddenCategoryCount()
    if hidden > 0 then
        noun = " categories"
        if hidden = 1 then noun = " category"
        m.rows.Push({ key: "hidden", label: "Hidden:  " + hidden.ToStr() + noun + "   (OK to show them all again)" })
    end if
    moved = fsLoadMovedCategories().Count()
    if moved > 0 then
        noun = " categories"
        if moved = 1 then noun = " category"
        m.rows.Push({ key: "moved", label: "Moved:  " + moved.ToStr() + noun + "   (OK to put them back where they were)" })
    end if

    focused = m.form.itemFocused
    content = CreateObject("roSGNode", "ContentNode")
    for each row in m.rows
        content.CreateChild("ContentNode").title = row.label
    end for
    m.form.content = content
    if focused > 0 and focused < m.rows.Count() then m.form.jumpToItem = focused
end sub

function orDash(s as String) as String
    if s = "" then return "(not set)"
    return s
end function

function mask(s as String) as String
    if s = "" then return "(not set)"
    return String(Len(s), "*")
end function

sub onRowSelected()
    key = m.rows[m.form.itemSelected].key
    if key = "mode" then
        if m.values.mode = "m3u" then
            m.values.mode = "xtream"
        else
            m.values.mode = "m3u"
        end if
        m.form.jumpToItem = 0
        render()
    else if key = "connect" then
        connect()
    else if key = "hidden" or key = "moved" then
        if key = "hidden" then
            fsShowAllCategories()
        else
            fsResetMovedCategories()
        end if
        m.form.jumpToItem = 0
        render()
        ' The channel list and the libraries are built again with them.
        m.top.done = { settings: m.saved, reload: true }
    else if key = "autoplay" then
        if m.values.autoplay = "no" then
            m.values.autoplay = "yes"
        else
            m.values.autoplay = "no"
        end if
        render()
        ' Saved straight away; it doesn't need the channels loaded again.
        m.saved.autoplay = m.values.autoplay
        m.top.done = { settings: m.saved, reload: false }
    else
        titles = { server: "Server address (e.g. http://example.com:8080)", username: "Username", password: "Password", playlistUrl: "M3U playlist URL", tmdbKey: "TMDB API key (themoviedb.org > Settings > API). Leave empty to turn off." }
        editField(key, titles[key])
    end if
end sub

sub editField(key as String, title as String)
    m.editing = key
    dialog = CreateObject("roSGNode", "StandardKeyboardDialog")
    dialog.title = title
    dialog.text = m.values[key]
    dialog.buttons = ["OK", "Cancel"]
    if key = "password" then dialog.keyboardDomain = "password"
    dialog.ObserveField("buttonSelected", "onDialogButton")
    dialog.ObserveField("wasClosed", "onDialogClosed")
    m.top.GetScene().dialog = dialog
    m.dialog = dialog
end sub

sub onDialogButton()
    if m.dialog.buttonSelected = 0 then
        value = m.dialog.text
        if m.editing <> "password" then value = value.Trim()
        m.values[m.editing] = value
        render()
        if m.editing = "tmdbKey" then
            ' Saved straight away; it doesn't need the channels loaded again.
            m.saved.tmdbKey = value
            m.top.done = { settings: m.saved, reload: false }
        end if
    end if
    m.dialog.close = true
end sub

sub onDialogClosed()
    m.dialog = invalid
    m.form.SetFocus(true)
end sub

sub connect()
    problem = fsSettingsProblem(m.values)
    m.error.text = problem
    if problem <> "" then return
    m.saved = fsNewSettings()
    m.saved.Append(m.values)
    m.top.done = { settings: m.values, reload: true }
end sub
