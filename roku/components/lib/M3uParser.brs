' Parses extended M3U / M3U8 IPTV playlists. A BrightScript port of src/FadedStreamz.Core/M3uParser.cs.
'
' Returns an array of channels: { name, url, group, logo, tvgId, tvgName, streamId, rawName } (missing values are "";
' streamId is only known for channels from the Xtream API). Names and groups are tidied by fsCleanName (TitleCleaner.brs);
' rawName is the provider's name when it differs.

function fsParseM3u(text as String) as Object
    channels = []
    pendingInfo = ""
    pendingGroup = ""

    if Left(text, 1) = Chr(65279) then text = Mid(text, 2) ' byte order mark

    for each raw in text.Split(Chr(10))
        line = raw.Replace(Chr(13), "").Trim()
        if line = "" then
            ' blank line
        else if Left(line, 1) = "#" then
            if fsStartsWith(line, "#EXTINF") then
                pendingInfo = line
                pendingGroup = ""
            else if fsStartsWith(line, "#EXTGRP:") then
                pendingGroup = Mid(line, 9).Trim()
            end if
            ' #EXTM3U header, #EXTVLCOPT etc. are ignored.
        else
            channels.Push(fsM3uChannel(pendingInfo, pendingGroup, line))
            pendingInfo = ""
            pendingGroup = ""
        end if
    end for

    fsTidyChannels(channels)
    return channels
end function

' Cleans channel and group names in place (see TitleCleaner.brs), keeping the provider's name in rawName.
' Live TV, movies and series are tidied separately, so that "|EN|" movie groups lose their prefix even when live TV
' mixes US and UK groups. Live channel names in capitals are tidied too ("FOX NEWS" -> "FOX News").
sub fsTidyChannels(channels as Object)
    groupsByKind = { live: [], movie: [], series: [] }
    kinds = []
    for each c in channels
        kind = fsClassifyUrl(c.url)
        kinds.Push(kind)
        groupsByKind[kind].Push(c.group)
    end for
    names = {}
    for each kind in groupsByKind
        names[kind] = fsCleanGroups(groupsByKind[kind])
    end for
    for i = 0 to channels.Count() - 1
        c = channels[i]
        kind = kinds[i]
        clean = fsCleanName(c.name).display
        if kind = "live" then clean = fsFixCaps(clean)
        if clean <> "" and clean <> c.name then
            c.rawName = c.name
            c.name = clean
        end if
        if c.group <> "" then c.group = names[kind][c.group]
    end for
end sub

function fsM3uChannel(info as String, extGroup as String, url as String) as Object
    if info = "" then return { name: url, url: url, group: extGroup, logo: "", tvgId: "", tvgName: "", streamId: "", rawName: "" }

    comma = fsM3uTitleComma(info)
    header = info
    name = ""
    if comma > 0 then
        header = Left(info, comma - 1)
        name = Mid(info, comma + 1)
    end if

    attrs = fsM3uAttributes(header)
    tvgName = fsStr(attrs["tvg-name"])
    name = name.Trim()
    if name = "" then name = tvgName
    if name = "" then name = url

    group = fsStr(attrs["group-title"])
    if group = "" then group = extGroup

    return {
        name: name,
        url: url,
        group: group,
        logo: fsStr(attrs["tvg-logo"]),
        tvgId: fsStr(attrs["tvg-id"]),
        tvgName: tvgName,
        streamId: "",
        rawName: ""
    }
end function

' Position (1-based) of the first comma outside quotes: the display title follows it. 0 if there is none.
function fsM3uTitleComma(info as String) as Integer
    inQuotes = false
    for i = 1 to Len(info)
        c = Mid(info, i, 1)
        if c = Chr(34) then
            inQuotes = not inQuotes
        else if c = "," and not inQuotes then
            return i
        end if
    end for
    return 0
end function

' key="value" pairs from an #EXTINF header. Keys are case-insensitive (BrightScript AAs are by default).
' Equivalent to the desktop regex ([\w-]+)\s*=\s*"([^"]*)".
function fsM3uAttributes(header as String) as Object
    attrs = {}
    q = Chr(34)
    start = 1
    n = Len(header)
    while start <= n
        eq = Instr(start, header, "=")
        if eq = 0 then exit while

        ' The key: word characters and dashes right before "=", optionally followed by spaces.
        k = eq - 1
        while k >= start and Mid(header, k, 1) = " "
            k = k - 1
        end while
        keyEnd = k
        while k >= start and fsM3uKeyChar(Mid(header, k, 1))
            k = k - 1
        end while
        key = Mid(header, k + 1, keyEnd - k)

        ' The value: spaces, then a quoted string.
        v = eq + 1
        while v <= n and Mid(header, v, 1) = " "
            v = v + 1
        end while
        if key <> "" and Mid(header, v, 1) = q then
            closeAt = Instr(v + 1, header, q)
            if closeAt = 0 then exit while
            attrs[key] = Mid(header, v + 1, closeAt - v - 1)
            start = closeAt + 1
        else
            start = eq + 1
        end if
    end while
    return attrs
end function

function fsM3uKeyChar(c as String) as Boolean
    a = Asc(c)
    return (a >= 48 and a <= 57) or (a >= 65 and a <= 90) or (a >= 97 and a <= 122) or a = 95 or a = 45
end function

' "movie", "series" or "live", from where an Xtream-style playlist puts each entry (.../movie/..., .../series/...).
function fsClassifyUrl(url as String) as String
    path = LCase(fsUrlPath(url))
    if Instr(1, path, "/movie/") > 0 then return "movie"
    if Instr(1, path, "/series/") > 0 then return "series"
    return "live"
end function
