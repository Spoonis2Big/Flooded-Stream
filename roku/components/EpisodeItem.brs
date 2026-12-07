sub init()
    m.highlight = m.top.FindNode("highlight")
    m.back = m.top.FindNode("back")
    m.image = m.top.FindNode("image")
    m.title = m.top.FindNode("title")
    m.plot = m.top.FindNode("plot")
    m.duration = m.top.FindNode("duration")
    m.barBack = m.top.FindNode("barBack")
    m.barFill = m.top.FindNode("barFill")
    m.mask = m.top.FindNode("mask")
    m.dark = false
    m.content = invalid
end sub

sub onContentChange()
    if m.content <> invalid then m.content.UnobserveFieldScoped("resume")
    m.content = m.top.itemContent
    if m.content = invalid then return
    m.title.text = m.content.label + "   " + m.content.title
    m.plot.text = m.content.Description
    m.duration.text = m.content.duration
    m.image.uri = m.content.HDPosterUrl
    m.content.ObserveFieldScoped("resume", "onResumeChange")
    onResumeChange()
end sub

' "00:45:00" or "45 min" -> seconds (0 if unknown).
function durationSeconds(text as String) as Integer
    parts = text.Split(":")
    if parts.Count() = 3 then return parts[0].ToInt() * 3600 + parts[1].ToInt() * 60 + parts[2].ToInt()
    if parts.Count() = 2 then return parts[0].ToInt() * 60 + parts[1].ToInt()
    return text.ToInt() * 60
end function

sub onResumeChange()
    position = m.content.resume
    total = durationSeconds(m.content.duration)
    m.barBack.visible = position > 0
    m.barFill.visible = position > 0
    if position > 0 then
        fraction = 0.5
        if total > 0 then fraction = position / total
        if fraction > 1 then fraction = 1
        m.barFill.width = Int(130 * fraction)
    end if
end sub

sub onFocusChange()
    p = m.top.focusPercent
    if not m.top.listHasFocus then p = 0
    m.highlight.opacity = p
    ' The thumbnail's corner mask matches whatever card is behind it.
    dark = p > 0.5
    if not m.top.listHasFocus and m.top.focusPercent > 0.5 then
        m.back.blendColor = "0x3A3A3CFF"
        m.mask.blendColor = "0x3A3A3CFF"
    else
        m.back.blendColor = "0x1C1C1EE6"
        m.mask.blendColor = "0x1C1C1EFF"
    end if
    if dark then m.mask.blendColor = "0xFFFFFFFF"
    if dark = m.dark then return
    m.dark = dark
    if dark then
        m.title.color = "0x000000FF"
        m.plot.color = "0x3A3A3CFF"
        m.duration.color = "0x3A3A3CFF"
    else
        m.title.color = "0xFFFFFFFF"
        m.plot.color = "0xEBEBF599"
        m.duration.color = "0x8E8E93FF"
    end if
end sub
