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
    login = fsHttpGetJson(fsXtreamApiUrl(account), 30000)
    if not login.ok then return fsLoadFailed("Couldn't reach the server. " + login.error)
    problem = fsXtreamLoginProblem(login.json)
    if problem <> "" then return fsLoadFailed(problem)

    categories = fsHttpGetJson(fsXtreamApiUrl(account, "get_live_categories"))
    if not categories.ok then return fsLoadFailed("Couldn't load the channel categories. " + categories.error)
    streams = fsHttpGetJson(fsXtreamApiUrl(account, "get_live_streams"), 120000)
    if not streams.ok then return fsLoadFailed("Couldn't load the channels. " + streams.error)

    channels = fsXtreamLiveChannels(streams.json, categories.json, account)
    if channels.Count() = 0 then return fsLoadFailed("The account has no live channels.")
    return { ok: true, channels: fsMergeChannels(channels), error: "", skippedVod: 0 }
end function

function fsLoadFailed(message as String) as Object
    return { ok: false, channels: [], error: message, skippedVod: 0 }
end function
