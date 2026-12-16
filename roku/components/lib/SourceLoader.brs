' Loads live channels from the saved settings (Task thread only: it downloads).
' Returns { ok, channels, error, skippedVod }. Channels listed twice are merged (see Duplicates.brs).

function fsLoadChannels(settings as Object) as Object
    if settings.mode = "m3u" then
        ' An Xtream playlist URL (.../get.php?username=...&password=...) is loaded through the account's API instead:
        ' it is much smaller than the M3U, and gives HLS URLs Roku can play.
        account = fsXtreamTryParse(settings.playlistUrl)
        if account <> invalid then return fsLoadXtreamLive(account)
        return fsLoadM3uLive(settings.playlistUrl.Trim())
    end if
    return fsLoadXtreamLive(fsXtreamAccount(settings.server, settings.username, settings.password))
end function

function fsLoadM3uLive(url as String) as Object
    response = fsHttpGet(url, 120000)
    if not response.ok then return fsLoadFailed("Couldn't download the playlist. " + response.error)

    live = []
    skipped = 0
    for each channel in fsParseM3u(response.body)
        if fsClassifyUrl(channel.url) = "live" then
            channel.url = fsPreferHls(channel.url)
            live.Push(channel)
        else
            skipped = skipped + 1 ' movies and series: not shown yet on Roku
        end if
    end for

    if live.Count() = 0 then return fsLoadFailed("The playlist has no live channels.")
    return { ok: true, channels: fsMergeChannels(live), error: "", skippedVod: skipped }
end function

function fsLoadXtreamLive(account as Object) as Object
    ' The login check, the categories and the channels are downloaded side by side: most of the time is the
    ' server's, and the login check only matters when the other two fail or look wrong.
    answers = fsHttpGetAll([fsXtreamApiUrl(account), fsXtreamApiUrl(account, "get_live_categories"), fsXtreamApiUrl(account, "get_live_streams")], 120000)
    login = fsHttpJson(answers[0])
    if not login.ok then return fsLoadFailed("Couldn't reach the server. " + login.error)
    problem = fsXtreamLoginProblem(login.json)
    if problem <> "" then return fsLoadFailed(problem)

    categories = fsHttpJson(answers[1])
    if not categories.ok then return fsLoadFailed("Couldn't load the channel categories. " + categories.error)
    answers[1] = invalid
    streams = fsHttpJson(answers[2])
    if not streams.ok then return fsLoadFailed("Couldn't load the channels. " + streams.error)
    answers = invalid ' the raw text can be several MB: let it go before building the list

    channels = fsXtreamLiveChannels(streams.json, categories.json, account)
    if channels.Count() = 0 then return fsLoadFailed("The account has no live channels.")
    return { ok: true, channels: fsMergeChannels(channels), error: "", skippedVod: 0 }
end function

function fsLoadFailed(message as String) as Object
    return { ok: false, channels: [], error: message, skippedVod: 0 }
end function

' ---------- the channel list kept between launches ----------
' The last list loaded (already tidied and merged) is kept in cachefs:, so the app can show it at once on the next
' launch while the fresh one downloads. One file: the source's key, a line break, then the channels as JSON.

function fsChannelCachePath() as String
    return "cachefs:/channels.json"
end function

' Identifies the source the channels came from, so that another login or playlist never shows old channels.
function fsChannelCacheKey(settings as Object) as String
    text = FormatJson([settings.mode, settings.server.Trim(), settings.username.Trim(), settings.password, settings.playlistUrl.Trim()])
    bytes = CreateObject("roByteArray")
    bytes.FromAsciiString(text)
    digest = CreateObject("roEVPDigest")
    digest.Setup("sha256")
    return digest.Process(bytes)
end function

' { json, channels } saved for this source, or invalid.
function fsReadChannelCache(key as String) as Dynamic
    text = ReadAsciiFile(fsChannelCachePath())
    if text = "" then return invalid
    newline = Instr(1, text, Chr(10))
    if newline = 0 or Left(text, newline - 1) <> key then return invalid
    json = Mid(text, newline + 1)
    channels = ParseJson(json)
    if type(channels) <> "roArray" or channels.Count() = 0 then return invalid
    return { json: json, channels: channels }
end function

sub fsWriteChannelCache(key as String, json as String)
    if not WriteAsciiFile(fsChannelCachePath(), key + Chr(10) + json) then DeleteFile(fsChannelCachePath())
end sub
