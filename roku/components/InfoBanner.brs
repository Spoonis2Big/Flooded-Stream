sub init()
    m.logo = m.top.FindNode("logo")
    m.tile = m.top.FindNode("tile")
    m.initials = m.top.FindNode("initials")
    m.name = m.top.FindNode("name")
    m.nowLabel = m.top.FindNode("now")
    m.leftLabel = m.top.FindNode("left")
    m.barBack = m.top.FindNode("barBack")
    m.barFill = m.top.FindNode("barFill")
    m.nextLabel = m.top.FindNode("next")
    m.hint = m.top.FindNode("hint")
    m.info = invalid
    m.global.ObserveFieldScoped("clock", "update")
end sub

sub onChannelChange()
    if m.info <> invalid then m.info.UnobserveFieldScoped("epgState")
    channel = m.top.channel
    m.info = invalid
    if channel = invalid then return
    m.info = channel.info
    if m.info <> invalid then m.info.ObserveFieldScoped("epgState", "update")
    update()
end sub

sub update()
    channel = m.top.channel
    if channel = invalid then return
    title = channel.title
    if channel.number <> invalid then title = channel.number.ToStr() + "   " + title
    m.name.text = title
    m.logo.uri = channel.HDPosterUrl
    hasLogo = channel.HDPosterUrl <> invalid and channel.HDPosterUrl <> ""
    m.initials.text = fsInitials(channel.title)
    m.initials.visible = not hasLogo
    m.tile.blendColor = "0xB8B8BDFF"
    if not hasLogo then m.tile.blendColor = fsTileColor(channel.title)

    m.hint.text = "Up / Down  change channel       *  this banner       Replay  previous channel       Back  channel list"
    if m.top.status <> "" then m.hint.text = m.top.status

    m.nowLabel.text = ""
    m.leftLabel.text = ""
    m.nextLabel.text = ""
    m.barBack.visible = false
    m.barFill.visible = false
    info = m.info
    if info = invalid or info.streamId = "" then return
    if info.epgState <> "done" then
        m.nowLabel.text = "Loading guide..."
        return
    end if

    programmes = info.programmes
    now = fsNow()
    i = fsProgrammeAt(programmes, now)
    if i >= 0 then
        p = programmes[i]
        m.nowLabel.text = fsTimeRange(p) + "    " + p.title
        m.leftLabel.text = fsTimeLeftText(p.endAt, now)
        m.barBack.visible = true
        m.barFill.visible = true
        m.barFill.width = Int(1460 * fsProgress(p, now))
    else if programmes.Count() = 0 then
        m.nowLabel.text = "No guide information"
    end if
    j = fsProgrammeAfter(programmes, now)
    if j >= 0 then m.nextLabel.text = "Next   " + fsClock(programmes[j].start) + "    " + programmes[j].title
end sub
