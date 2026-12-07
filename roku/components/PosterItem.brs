sub init()
    m.art = m.top.FindNode("art")
    m.ring = m.top.FindNode("ring")
    m.tile = m.top.FindNode("tile")
    m.poster = m.top.FindNode("poster")
    m.placeholder = m.top.FindNode("placeholder")
    m.badge = m.top.FindNode("badge")
    m.rating = m.top.FindNode("rating")
    m.title = m.top.FindNode("title")
    m.subtitle = m.top.FindNode("subtitle")
end sub

sub onContentChange()
    content = m.top.itemContent
    if content = invalid then return
    m.title.text = content.title
    m.subtitle.text = content.ReleaseDate ' the year
    m.placeholder.text = content.title
    m.tile.blendColor = fsTileColor(content.title)
    m.poster.uri = content.HDPosterUrl
    m.rating.text = content.ShortDescriptionLine2
    m.badge.visible = m.rating.text <> ""
end sub

sub onFocusChange()
    p = m.top.focusPercent
    if not m.top.gridHasFocus then p = p * 0.4 ' dimmer while the category list has focus
    m.ring.opacity = p
    s = 1 + 0.06 * p
    m.art.scale = [s, s]
end sub
