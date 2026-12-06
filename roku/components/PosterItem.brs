sub init()
    m.frame = m.top.FindNode("frame")
    m.poster = m.top.FindNode("poster")
    m.placeholder = m.top.FindNode("placeholder")
    m.title = m.top.FindNode("title")
    m.subtitle = m.top.FindNode("subtitle")
end sub

sub onContentChange()
    content = m.top.itemContent
    if content = invalid then return
    m.title.text = content.title
    m.subtitle.text = content.ShortDescriptionLine1
    m.placeholder.text = content.title
    m.poster.uri = content.HDPosterUrl
end sub

sub onFocusChange()
    ' Dimmer while the category list has focus.
    strength = 0.4
    if m.top.gridHasFocus then strength = 1.0
    m.frame.opacity = m.top.focusPercent * strength
end sub
