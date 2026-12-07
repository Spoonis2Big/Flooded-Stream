sub init()
    m.back = m.top.FindNode("back")
    m.focus = m.top.FindNode("focus")
    m.label = m.top.FindNode("label")
    m.isButton = false
    m.content = invalid
end sub

sub onContentChange()
    ' Rows are renamed in place ("Search: ...", favorite counts), so follow the title too.
    if m.content <> invalid then m.content.UnobserveFieldScoped("title")
    content = m.top.itemContent
    m.content = content
    if content = invalid then return
    content.ObserveFieldScoped("title", "onTitleChange")
    m.label.text = content.title
    m.isButton = content.ShortDescriptionLine2 = "button"
    layout()
    onFocusChange()
end sub

sub onTitleChange()
    if m.content <> invalid then m.label.text = m.content.title
end sub

sub layout()
    w = m.top.width
    h = m.top.height
    if w <= 0 or h <= 0 then return
    m.back.width = w
    m.back.height = h
    m.focus.width = w
    m.focus.height = h
    if m.isButton then
        m.label.translation = [24, 0]
        m.label.width = w - 48
        m.label.horizAlign = "center"
        m.label.font = "font:MediumBoldSystemFont"
    else
        m.label.translation = [30, 0]
        m.label.width = w - 50
        m.label.horizAlign = "left"
    end if
    m.label.height = h
end sub

sub onFocusChange()
    hasFocus = m.top.listHasFocus or m.top.gridHasFocus
    p = m.top.focusPercent
    ' Focused: white capsule, dark text. Focused in a list that isn't: a grey capsule keeps the place.
    if hasFocus then
        m.focus.opacity = p
        m.back.opacity = 0
        if m.isButton then m.back.opacity = 1 - p
    else
        m.focus.opacity = 0
        m.back.opacity = p
        if m.isButton then m.back.opacity = 1
    end if
    if hasFocus and p > 0.5 then
        m.label.color = "0x000000FF"
    else
        m.label.color = "0xFFFFFFFF"
    end if
end sub
