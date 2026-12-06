sub init()
    m.highlight = m.top.FindNode("highlight")
    m.back = m.top.FindNode("back")
    m.image = m.top.FindNode("image")
    m.title = m.top.FindNode("title")
    m.plot = m.top.FindNode("plot")
    m.duration = m.top.FindNode("duration")
    m.barBack = m.top.FindNode("barBack")
    m.barFill = m.top.FindNode("barFill")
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
        m.barFill.width = Int(150 * fraction)
    end if
end sub

sub onFocusChange()
    strength = 0.35
    if m.top.listHasFocus then strength = 1.0
    m.highlight.opacity = m.top.focusPercent * strength
    m.back.visible = m.top.focusPercent < 0.5
end sub
