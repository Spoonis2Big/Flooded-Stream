sub init()
    m.card = m.top.FindNode("card")
    m.focusCard = m.top.FindNode("focusCard")
    m.tile = m.top.FindNode("tile")
    m.initials = m.top.FindNode("initials")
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
    m.dark = false
    m.tileColor = invalid
    m.logo.ObserveField("loadStatus", "onLogoStatus")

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
    m.initials.text = fsInitials(content.title)
    m.tileColor = fsTileColor(content.title)
    m.logo.uri = content.HDPosterUrl
    onLogoStatus()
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
    m.barFill.width = Int(764 * fsProgress(p, now))
end sub

sub onPlayingChange()
    content = m.top.itemContent
    m.playing.visible = content <> invalid and content.url = m.global.playingUrl
end sub

' A light tile once the logo has loaded (most logos are dark on transparent), the channel's colour and its
' initials until then or when it has none.
sub onLogoStatus()
    loaded = m.logo.loadStatus = "ready" and m.logo.uri <> ""
    m.initials.visible = not loaded
    if loaded then
        m.tile.blendColor = "0xB8B8BDFF"
    else if m.tileColor <> invalid then
        m.tile.blendColor = m.tileColor
    end if
end sub

sub onFocusChange()
    p = m.top.focusPercent
    if m.top.listHasFocus then
        m.focusCard.opacity = p
        m.card.blendColor = "0x1C1C1EFF"
    else
        ' The list isn't focused: a lighter card keeps the place.
        m.focusCard.opacity = 0
        m.card.blendColor = "0x1C1C1EFF"
        if p > 0.5 then m.card.blendColor = "0x3A3A3CFF"
    end if
    dark = m.top.listHasFocus and p > 0.5
    if dark = m.dark then return
    m.dark = dark
    if dark then
        m.name.color = "0x000000FF"
        m.nowLabel.color = "0x3A3A3CFF"
        m.leftLabel.color = "0x3A3A3CFF"
        m.number.color = "0x3A3A3CFF"
        m.barBack.color = "0xD1D1D6FF"
        m.barFill.color = "0x000000FF"
    else
        m.name.color = "0xFFFFFFFF"
        m.nowLabel.color = "0xEBEBF599"
        m.leftLabel.color = "0x8E8E93FF"
        m.number.color = "0x8E8E93FF"
        m.barBack.color = "0x3A3A3CFF"
        m.barFill.color = "0xFFFFFFFF"
    end if
end sub
