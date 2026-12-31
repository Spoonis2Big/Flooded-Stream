sub init()
    m.top.functionName = "load"
end sub

' Shows the channels saved from the last launch at once (finished, fromCache), then downloads the fresh list. When
' that differs it is posted as refreshed; when it can't be loaded the saved list stays and refreshError says why.
' Without a saved list, the first download is the result (finished), as before.
sub load()
    settings = m.top.settings
    key = fsChannelCacheKey(settings)
    cached = fsReadChannelCache(key)
    if cached <> invalid then
        m.top.content = fsBuildCatalog(cached.channels, m.top.favorites, fsLoadHiddenCategories(), fsLoadMovedCategories())
        m.top.summary = cached.channels.Count().ToStr() + " channels"
        m.top.fromCache = true
        cached.channels = invalid
        m.top.finished = true
    end if

    result = fsLoadChannels(settings)
    if not result.ok then
        if cached <> invalid then m.top.refreshError = result.error else m.top.error = result.error
        if cached = invalid then m.top.finished = true
        return
    end if

    json = FormatJson(result.channels)
    if cached <> invalid and cached.json = json then return ' nothing changed
    cached = invalid
    fsWriteChannelCache(key, json)
    json = invalid

    summary = result.channels.Count().ToStr() + " channels"
    if result.skippedVod > 0 then summary = summary + " (movies and series aren't on Roku yet)"
    ' Favorites may have changed while the list downloaded: read them again.
    content = fsBuildCatalog(result.channels, fsLoadFavorites().Keys(), fsLoadHiddenCategories(), fsLoadMovedCategories())
    m.top.summary = summary
    if m.top.fromCache then
        m.top.refreshed = content
    else
        m.top.content = content
        m.top.finished = true
    end if
end sub
