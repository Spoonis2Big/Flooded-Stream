' Guide data (EPG) from Xtream's get_short_epg, and the time arithmetic for the guide grid.
' A programme is { title, description, start, endAt }, with start/endAt in Unix seconds (UTC).

' Programmes from a get_short_epg (or get_simple_data_table) answer, sorted by start time.
function fsParseShortEpg(json as Dynamic) as Object
    programmes = []
    if type(json) <> "roAssociativeArray" then return programmes
    listings = json["epg_listings"]
    if type(listings) <> "roArray" then return programmes

    for each e in listings
        start = fsToInt(fsFirst(e, ["start_timestamp"]))
        endAt = fsToInt(fsFirst(e, ["stop_timestamp", "end_timestamp"]))
        if start > 0 and endAt > start then
            title = fsBase64Text(fsFirst(e, ["title"]))
            if title = "" then title = "No title"
            programmes.Push({ title: title, description: fsBase64Text(fsFirst(e, ["description"])), start: start, endAt: endAt })
        end if
    end for

    ' Insertion sort: the lists are short, and panels usually send them in order already.
    for i = 1 to programmes.Count() - 1
        p = programmes[i]
        j = i - 1
        while j >= 0 and programmes[j].start > p.start
            programmes[j + 1] = programmes[j]
            j = j - 1
        end while
        programmes[j + 1] = p
    end for
    return programmes
end function

' Xtream sends EPG titles and descriptions base64-encoded; a few panels send plain text.
function fsBase64Text(s as String) as String
    if s = "" or Len(s) mod 4 <> 0 then return s
    for i = 1 to Len(s)
        if Instr(1, "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=", Mid(s, i, 1)) = 0 then return s
    end for
    bytes = CreateObject("roByteArray")
    bytes.FromBase64String(s)
    if bytes.Count() = 0 then return s
    for i = 0 to bytes.Count() - 1
        b = bytes[i]
        if b < 32 and b <> 9 and b <> 10 and b <> 13 then return s ' not text: it wasn't base64 after all
    end for
    return bytes.ToAsciiString().Trim()
end function

' Index of the programme airing at time t, or -1.
function fsProgrammeAt(programmes as Object, t as Integer) as Integer
    for i = 0 to programmes.Count() - 1
        p = programmes[i]
        if p.start <= t and t < p.endAt then return i
    end for
    return -1
end function

' Index of the first programme starting after time t, or -1.
function fsProgrammeAfter(programmes as Object, t as Integer) as Integer
    for i = 0 to programmes.Count() - 1
        if programmes[i].start > t then return i
    end for
    return -1
end function

' Index of the last programme ending at or before time t, or -1.
function fsProgrammeBefore(programmes as Object, t as Integer) as Integer
    found = -1
    for i = 0 to programmes.Count() - 1
        if programmes[i].endAt <= t then found = i
    end for
    return found
end function

' True when the programmes no longer cover "now" (time to download them again).
function fsEpgStale(programmes as Object, now as Integer) as Boolean
    if programmes.Count() = 0 then return false
    return programmes[programmes.Count() - 1].endAt <= now
end function

' The programmes inside [windowStart, windowEnd) laid out at pxPerMinute, clipped to the window:
' [{ index, x, width, isNow }]. Blocks narrower than a pixel are left out.
function fsGuideBlocks(programmes as Object, windowStart as Integer, windowEnd as Integer, pxPerMinute as Float, now as Integer) as Object
    blocks = []
    for i = 0 to programmes.Count() - 1
        p = programmes[i]
        if p.endAt > windowStart and p.start < windowEnd and p.endAt > p.start then
            left = p.start
            if left < windowStart then left = windowStart
            right = p.endAt
            if right > windowEnd then right = windowEnd
            x = (left - windowStart) / 60 * pxPerMinute
            width = (right - left) / 60 * pxPerMinute
            if width >= 1 then blocks.Push({ index: i, x: Int(x), width: Int(width), isNow: p.start <= now and now < p.endAt })
        end if
    end for
    return blocks
end function

' The half hour (local time) at or before t, so the guide starts on :00 or :30 like the desktop app.
function fsHalfHourBefore(t as Integer, localOffset as Integer) as Integer
    local = t + localOffset
    return (local - (local mod 1800)) - localOffset
end function

' Seconds to add to UTC to get local time.
function fsLocalOffset() as Integer
    dt = CreateObject("roDateTime")
    utc = dt.AsSeconds()
    dt.ToLocalTime()
    return dt.AsSeconds() - utc
end function

' "8:30 PM" for a Unix time, in local time.
function fsClock(t as Integer) as String
    dt = CreateObject("roDateTime")
    dt.FromSeconds(t)
    dt.ToLocalTime()
    return fsClockText(dt.GetHours(), dt.GetMinutes())
end function

function fsClockText(hours as Integer, minutes as Integer) as String
    suffix = " AM"
    if hours >= 12 then suffix = " PM"
    h = hours mod 12
    if h = 0 then h = 12
    mins = minutes.ToStr()
    if minutes < 10 then mins = "0" + mins
    return h.ToStr() + ":" + mins + suffix
end function

function fsTimeRange(p as Object) as String
    return fsClock(p.start) + " - " + fsClock(p.endAt)
end function

' "1:02:03" or "12:34".
function fsDurationText(seconds as Integer) as String
    if seconds < 0 then seconds = 0
    h = seconds \ 3600
    mins = (seconds mod 3600) \ 60
    s = seconds mod 60
    ss = s.ToStr()
    if s < 10 then ss = "0" + ss
    if h > 0 then
        mm = mins.ToStr()
        if mins < 10 then mm = "0" + mm
        return h.ToStr() + ":" + mm + ":" + ss
    end if
    return mins.ToStr() + ":" + ss
end function

' "12 min left", "1 h 5 min left".
function fsTimeLeftText(endAt as Integer, now as Integer) as String
    minutes = (endAt - now + 59) \ 60
    if minutes < 1 then minutes = 1
    if minutes < 60 then return minutes.ToStr() + " min left"
    return (minutes \ 60).ToStr() + " h " + (minutes mod 60).ToStr() + " min left"
end function

' 0..1: how far through the programme "now" is.
function fsProgress(p as Object, now as Integer) as Float
    if p.endAt <= p.start then return 0
    f = (now - p.start) / (p.endAt - p.start)
    if f < 0 then return 0
    if f > 1 then return 1
    return f
end function
