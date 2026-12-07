' Layout (1920x1080): programme area from x=430 to 1860, 7 rows of 88 px from y=370.
' Focus is a channel row plus a point in time; the programme airing at that time is the focused one.

sub init()
    m.gridLeft = 430
    m.gridWidth = 1430
    m.gridTop = 370
    m.rowHeight = 88
    m.rowGap = 6
    m.visibleRows = 7
    m.span = 7200 ' seconds on screen
    m.pxPerMinute = m.gridWidth / (m.span / 60)

    m.rows = m.top.FindNode("rows")
    m.ticks = m.top.FindNode("ticks")
    m.nowLine = m.top.FindNode("nowLine")
    m.nowDot = m.top.FindNode("nowDot")
    m.empty = m.top.FindNode("empty")
    m.titleLabel = m.top.FindNode("title")
    m.whenLabel = m.top.FindNode("when")
    m.descriptionLabel = m.top.FindNode("description")
    m.categoryLabel = m.top.FindNode("category")
    m.redrawSoon = m.top.FindNode("redrawSoon")
    m.redrawSoon.ObserveField("fire", "render")

    m.offset = fsLocalOffset()
    m.watched = [] ' info nodes observed for guide data arriving
    m.topRow = 0
    m.focusRow = 0
    resetTime()

    m.global.ObserveFieldScoped("clock", "onClock")
    m.top.ObserveField("visible", "onVisibleChange")
end sub

sub resetTime()
    now = fsNow()
    m.windowStart = fsHalfHourBefore(now, m.offset)
    m.focusTime = now
end sub

sub onContentChange()
    m.topRow = 0
    m.focusRow = 0
    resetTime()
    list = m.top.content
    m.categoryLabel.text = ""
    if list <> invalid then m.categoryLabel.text = list.title
    render()
end sub

sub onVisibleChange()
    if m.top.visible then render()
end sub

sub onClock()
    if not m.top.visible then return
    ' Keep "now" on screen as time passes, unless the user has scrolled ahead.
    minStart = fsHalfHourBefore(fsNow(), m.offset)
    if m.windowStart < minStart then m.windowStart = minStart
    if m.focusTime < fsNow() then m.focusTime = fsNow()
    render()
end sub

function channelCount() as Integer
    if m.top.content = invalid then return 0
    return m.top.content.GetChildCount()
end function

function programmesOf(channel as Object) as Object
    info = channel.info
    if info = invalid or info.epgState <> "done" then return []
    return info.programmes
end function

' ---------- drawing ----------

sub render()
    m.rows.RemoveChildrenIndex(m.rows.GetChildCount(), 0)
    m.ticks.RemoveChildrenIndex(m.ticks.GetChildCount(), 0)
    for each info in m.watched
        info.UnobserveFieldScoped("epgState")
    end for
    m.watched = []

    count = channelCount()
    m.empty.visible = count = 0
    m.nowLine.visible = false
    m.nowDot.visible = false
    if count = 0 then
        m.empty.text = "No channels here. Pick a category in Live TV first."
        showDetails(invalid, invalid)
        return
    end if

    now = fsNow()
    windowEnd = m.windowStart + m.span
    list = m.top.content
    fsRequestEpg(list, m.topRow - 2, m.topRow + m.visibleRows + 7)

    ' Time ruler, every half hour.
    t = m.windowStart
    while t < windowEnd
        x = m.gridLeft + Int((t - m.windowStart) / 60 * m.pxPerMinute)
        label = m.ticks.CreateChild("Label")
        label.SetFields({ text: fsClock(t), translation: [x + 8, 324], width: 300, height: 36, font: "font:SmallBoldSystemFont", color: "0x8E8E93FF" })
        t = t + 1800
    end while

    shownProgramme = invalid
    focusedChannel = invalid
    last = m.topRow + m.visibleRows - 1
    if last > count - 1 then last = count - 1
    for index = m.topRow to last
        channel = list.GetChild(index)
        y = m.gridTop + (index - m.topRow) * (m.rowHeight + m.rowGap)
        isFocusedRow = index = m.focusRow
        if isFocusedRow then focusedChannel = channel

        ' Channel cell: logo on a light tile (or the name on the channel's colour), white ring on the focused row.
        colors = fsGuideColors(channel.title)
        if isFocusedRow then
            ring = m.rows.CreateChild("Poster")
            ring.SetFields({ uri: "pkg:/images/ui/round12.9.png", translation: [56, y - 4], width: 368, height: m.rowHeight + 8, blendColor: "0xFFFFFFFF" })
        end if
        cell = m.rows.CreateChild("Poster")
        cell.SetFields({ uri: "pkg:/images/ui/round12.9.png", translation: [60, y], width: 360, height: m.rowHeight, blendColor: colors[0] })
        tile = m.rows.CreateChild("Poster")
        tile.SetFields({ uri: "pkg:/images/ui/round12.9.png", translation: [68, y + 8], width: 128, height: m.rowHeight - 16, blendColor: fsTileColor(channel.title) })
        initials = m.rows.CreateChild("Label")
        initials.SetFields({ text: fsInitials(channel.title), translation: [68, y + 8], width: 128, height: m.rowHeight - 16, horizAlign: "center", vertAlign: "center", font: "font:MediumBoldSystemFont", color: "0xFFFFFFFF" })
        if channel.HDPosterUrl <> invalid and channel.HDPosterUrl <> "" then
            tile.blendColor = "0xB8B8BDFF"
            initials.visible = false
            logo = m.rows.CreateChild("Poster")
            logo.SetFields({ translation: [76, y + 14], width: 112, height: m.rowHeight - 28, loadDisplayMode: "scaleToFit", uri: channel.HDPosterUrl })
        end if
        name = m.rows.CreateChild("Label")
        name.SetFields({ text: channel.title, translation: [208, y], width: 204, height: m.rowHeight, vertAlign: "center", wrap: true, maxLines: 2, font: "font:SmallBoldSystemFont", color: "0xFFFFFFFF" })

        info = channel.info
        if info <> invalid then
            info.ObserveFieldScoped("epgState", "onEpgArrived")
            m.watched.Push(info)
        end if

        programmes = programmesOf(channel)
        blocks = fsGuideBlocks(programmes, m.windowStart, windowEnd, m.pxPerMinute, now)
        focusIndex = -1
        if isFocusedRow then focusIndex = fsProgrammeAt(programmes, m.focusTime)
        if isFocusedRow and focusIndex >= 0 then shownProgramme = programmes[focusIndex]

        if blocks.Count() = 0 then
            text = "No guide information"
            if info <> invalid and (info.epgState = "loading" or info.epgState = "queued" or info.epgState = "") and info.streamId <> "" then text = "Loading..."
            fillerColor = colors[1]
            if isFocusedRow then fillerColor = "0xFFFFFFFF"
            filler = m.rows.CreateChild("Poster")
            filler.SetFields({ uri: "pkg:/images/ui/round12.9.png", translation: [m.gridLeft, y], width: m.gridWidth, height: m.rowHeight, blendColor: fillerColor })
            label = m.rows.CreateChild("Label")
            label.SetFields({ text: text, translation: [m.gridLeft + 20, y], width: m.gridWidth - 40, height: m.rowHeight, vertAlign: "center", font: "font:SmallSystemFont", color: "0xEBEBF599" })
            if isFocusedRow then label.color = "0x3A3A3CFF"
        end if

        ' Programmes, tinted with the channel's colour; the one on now is lighter and shaded as far as it has aired.
        for each b in blocks
            p = programmes[b.index]
            isFocused = b.index = focusIndex
            color = colors[1]
            if b.isNow then color = colors[0]
            if isFocused then color = "0xFFFFFFFF"
            x = m.gridLeft + b.x
            w = fsMaxInt(b.width - 6, 1)
            block = m.rows.CreateChild("Poster")
            block.SetFields({ uri: "pkg:/images/ui/round12.9.png", translation: [x, y], width: w, height: m.rowHeight, blendColor: color })
            if b.isNow and not isFocused then
                aired = Int(w * fsProgress(p, now))
                if aired > 24 then
                    shade = m.rows.CreateChild("Poster")
                    shade.SetFields({ uri: "pkg:/images/ui/round12.9.png", translation: [x, y], width: aired, height: m.rowHeight, blendColor: "0xFFFFFF14" })
                end if
            end if
            if b.width > 40 then
                textColor = "0xFFFFFFFF"
                if isFocused then textColor = "0x000000FF"
                title = m.rows.CreateChild("Label")
                title.SetFields({ text: p.title, translation: [x + 16, y + 8], width: w - 28, height: 40, font: "font:SmallBoldSystemFont", color: textColor })
                if b.width > 160 then
                    timeColor = "0xFFFFFF8C"
                    if isFocused then timeColor = "0x3A3A3CFF"
                    time = m.rows.CreateChild("Label")
                    time.SetFields({ text: fsTimeRange(p), translation: [x + 16, y + 46], width: w - 28, height: 32, font: "font:SmallestSystemFont", color: timeColor })
                end if
            end if
        end for
    end for

    if now >= m.windowStart and now < windowEnd then
        nowX = m.gridLeft + Int((now - m.windowStart) / 60 * m.pxPerMinute)
        m.nowLine.translation = [nowX - 1, 362]
        m.nowLine.height = m.visibleRows * (m.rowHeight + m.rowGap)
        m.nowLine.visible = true
        m.nowDot.translation = [nowX - 8, 354]
        m.nowDot.visible = true
    end if

    showDetails(focusedChannel, shownProgramme)
end sub

sub showDetails(channel as Dynamic, p as Dynamic)
    if channel = invalid then
        m.titleLabel.text = ""
        m.whenLabel.text = ""
        m.descriptionLabel.text = ""
        return
    end if
    if p = invalid then
        m.titleLabel.text = channel.title
        m.whenLabel.text = "No guide information for this time"
        m.descriptionLabel.text = ""
        return
    end if
    m.titleLabel.text = p.title
    when = fsTimeRange(p) + "   |   " + channel.title
    now = fsNow()
    if p.start <= now and now < p.endAt then when = when + "   |   " + fsTimeLeftText(p.endAt, now)
    m.whenLabel.text = when
    m.descriptionLabel.text = p.description
end sub

sub onEpgArrived()
    ' Several channels usually arrive together: draw once.
    m.redrawSoon.control = "start"
end sub

function fsMaxInt(a as Integer, b as Integer) as Integer
    if a > b then return a
    return b
end function

' ---------- moving around ----------

' The programme at the focus, or invalid.
function focusedProgramme() as Dynamic
    if channelCount() = 0 then return invalid
    programmes = programmesOf(m.top.content.GetChild(m.focusRow))
    i = fsProgrammeAt(programmes, m.focusTime)
    if i < 0 then return invalid
    return programmes[i]
end function

sub moveTime(delta as Integer)
    p = focusedProgramme()
    minStart = fsHalfHourBefore(fsNow(), m.offset)
    if delta > 0 then
        if p <> invalid then
            m.focusTime = p.endAt
        else
            m.focusTime = m.focusTime + 1800
        end if
        while m.focusTime >= m.windowStart + m.span - 600
            m.windowStart = m.windowStart + 1800
        end while
    else
        if p <> invalid then
            m.focusTime = p.start - 1
        else
            m.focusTime = m.focusTime - 1800
        end if
        if m.focusTime < minStart then m.focusTime = minStart
        while m.focusTime < m.windowStart and m.windowStart > minStart
            m.windowStart = m.windowStart - 1800
        end while
    end if
    ' Anchor on the start of the programme now focused, so moving up and down keeps the same column.
    p = focusedProgramme()
    if p <> invalid then
        anchor = p.start
        if anchor < m.windowStart then anchor = m.windowStart
        if anchor < fsNow() and p.endAt > fsNow() then anchor = fsNow()
        m.focusTime = anchor
    end if
    render()
end sub

sub moveRow(delta as Integer)
    count = channelCount()
    if count = 0 then return
    row = m.focusRow + delta
    if row < 0 then row = 0
    if row > count - 1 then row = count - 1
    m.focusRow = row
    if m.focusRow < m.topRow then m.topRow = m.focusRow
    if m.focusRow > m.topRow + m.visibleRows - 1 then m.topRow = m.focusRow - m.visibleRows + 1
    render()
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if key = "up" then
        if m.focusRow = 0 then return false ' to the section tabs
        moveRow(-1)
    else if key = "down" then
        moveRow(1)
    else if key = "right" then
        moveTime(1)
    else if key = "left" then
        moveTime(-1)
    else if key = "fastforward" then
        moveRow(m.visibleRows)
    else if key = "rewind" then
        moveRow(-m.visibleRows)
    else if key = "replay" then
        resetTime()
        render()
    else if key = "OK" then
        if channelCount() > 0 then m.top.playRequest = { list: m.top.content, index: m.focusRow }
    else
        return false
    end if
    return true
end function
