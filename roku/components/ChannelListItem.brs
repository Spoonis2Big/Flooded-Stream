sub init()
    m.highlight = m.top.FindNode("highlight")
    m.number = m.top.FindNode("number")
    m.logo = m.top.FindNode("logo")
    m.name = m.top.FindNode("name")
    m.nowLabel = m.top.FindNode("now")
    m.leftLabel = m.top.FindNode("left")
    m.barBack = m.top.FindNode("barBack")
    m.barFill = m.top.FindNode("barFill")
    m.playing = m.top.FindNode("playing")
    m.star = m.top.FindNode("star")
    m.info = invalid

    ' Re-check the "playing" mark and the programme progress when these change.
    m.global.ObserveFieldScoped("playingUrl", "onPlayingChange")
    m.global.ObserveFieldScoped("clock", "onInfoChange")
end sub

sub onContentChange()
    if m.info <> invalid then
        m.info.UnobserveFieldScoped("isFavorite")
        m.info.UnobserveFieldScoped("epgState")
    end if
    content = m.top.itemContent
    m.info = invalid
    if content = invalid then return

    m.name.text = content.title
    m.logo.uri = content.HDPosterUrl
    m.number.text = ""
    if content.number <> invalid then m.number.text = content.number.ToStr()

    m.info = content.info
    if m.info <> invalid then
        m.info.ObserveFieldScoped("isFavorite", "onInfoChange")
        m.info.ObserveFieldScoped("epgState", "onInfoChange")
    end if
    onInfoChange()
    onPlayingChange()
end sub

sub onInfoChange()
    info = m.info
    m.star.visible = info <> invalid and info.isFavorite = true
    m.nowLabel.text = ""
    m.leftLabel.text = ""
    m.barBack.visible = false
    m.barFill.visible = false
    if info = invalid then return
    if info.epgState = "loading" or info.epgState = "queued" then
        m.nowLabel.text = "..."
        return
    end if
    if info.epgState <> "done" then return

    programmes = info.programmes
    now = fsNow()
    i = fsProgrammeAt(programmes, now)
    if i < 0 then
        nextIndex = fsProgrammeAfter(programmes, now)
        if nextIndex >= 0 then m.nowLabel.text = "Next  " + fsClock(programmes[nextIndex].start) + "  " + programmes[nextIndex].title
        return
    end if
    p = programmes[i]
    m.nowLabel.text = p.title
    m.leftLabel.text = fsTimeLeftText(p.endAt, now)
    m.barBack.visible = true
    m.barFill.visible = true
    m.barFill.width = Int(794 * fsProgress(p, now))
end sub

sub onPlayingChange()
    content = m.top.itemContent
    m.playing.visible = content <> invalid and content.url = m.global.playingUrl
end sub

sub onFocusChange()
    strength = 0.35
    if m.top.listHasFocus then strength = 1.0
    m.highlight.opacity = m.top.focusPercent * strength
end sub
