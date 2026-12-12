' Settings and favorites, kept in the Roku registry (per-app storage that survives restarts and updates).
' The registry is private to the app but not encrypted: Roku has no equivalent of Windows DPAPI.
'
' settings: { mode: "xtream" | "m3u", server, username, password, playlistUrl, autoplay: "yes" | "no", tmdbKey }
' tmdbKey is the user's own TMDB API key, for movie and series details ("" when not used).

function fsRegistry() as Object
    ' Keeps its section name from when the app was called Faded Streamz, so saved logins and favorites stay.
    return CreateObject("roRegistrySection", "FadedStreamz")
end function

function fsRegistryRead(key as String) as Dynamic
    section = fsRegistry()
    if not section.Exists(key) then return invalid
    return ParseJson(section.Read(key))
end function

sub fsRegistryWrite(key as String, value as Dynamic)
    section = fsRegistry()
    section.Write(key, FormatJson(value))
    section.Flush()
end sub

function fsNewSettings() as Object
    return { mode: "xtream", server: "", username: "", password: "", playlistUrl: "", autoplay: "yes", tmdbKey: "" }
end function

' The saved settings (always a complete AA; see fsSettingsReady).
function fsLoadSettings() as Object
    settings = fsNewSettings()
    saved = fsRegistryRead("settings")
    if type(saved) = "roAssociativeArray" then
        for each key in settings
            if saved.DoesExist(key) then settings[key] = fsStr(saved[key])
        end for
    end if
    if settings.mode <> "m3u" then settings.mode = "xtream"
    if settings.autoplay <> "no" then settings.autoplay = "yes"
    return settings
end function

sub fsSaveSettings(settings as Object)
    fsRegistryWrite("settings", settings)
end sub

' "" when the settings are enough to load channels, otherwise what is missing.
function fsSettingsProblem(settings as Object) as String
    if settings.mode = "m3u" then
        if not fsIsHttpUrl(settings.playlistUrl.Trim()) then return "Enter a playlist URL starting with http:// or https://."
        return ""
    end if
    if settings.server.Trim() = "" then return "Enter the server address."
    if settings.username.Trim() = "" then return "Enter the username."
    if settings.password = "" then return "Enter the password."
    return ""
end function

' Favorite channels as a case-sensitive set of stream URLs.
function fsLoadFavorites() as Object
    favorites = {}
    favorites.SetModeCaseSensitive()
    saved = fsRegistryRead("favorites")
    if type(saved) = "roArray" then
        for each url in saved
            if fsStr(url) <> "" then favorites[fsStr(url)] = true
        end for
    end if
    return favorites
end function

sub fsSaveFavorites(favorites as Object)
    fsRegistryWrite("favorites", favorites.Keys())
end sub

' The account behind the settings when it is an Xtream Codes one (login, or a get.php playlist URL), else invalid.
function fsSettingsAccount(settings as Object) as Dynamic
    if settings.mode = "m3u" then return fsXtreamTryParse(settings.playlistUrl)
    return fsXtreamAccount(settings.server, settings.username, settings.password)
end function

' The last channel watched: { url, category } (category is the title of the list it was played from), or invalid.
function fsLoadLastChannel() as Dynamic
    saved = fsRegistryRead("lastChannel")
    if type(saved) <> "roAssociativeArray" or fsStr(saved["url"]) = "" then return invalid
    return { url: fsStr(saved["url"]), category: fsStr(saved["category"]) }
end function

sub fsSaveLastChannel(url as String, category as String)
    fsRegistryWrite("lastChannel", { url: url, category: category })
end sub

' ---------- resume points for movies and episodes ----------
' Kept as { url: { position, duration, saved } }, the 50 most recent (the registry holds only about 16 KB per app).

function fsLoadResumePoints() as Object
    points = fsRegistryRead("resume")
    if type(points) <> "roAssociativeArray" then points = {}
    points.SetModeCaseSensitive()
    return points
end function

' Seconds to resume from, or 0 (nothing saved, or less than a minute in).
function fsResumePosition(url as String) as Integer
    point = fsLoadResumePoints()[url]
    if type(point) <> "roAssociativeArray" then return 0
    position = fsToInt(fsStr(point["position"]))
    if position < 60 then return 0
    return position
end function

' Saves where playback is; clears it in the last few minutes (the credits), so the item starts over next time.
sub fsSaveResumePosition(url as String, position as Integer, duration as Integer)
    points = fsLoadResumePoints()
    nearEnd = duration > 0 and position > duration - 180
    if position < 60 or nearEnd then
        if not points.DoesExist(url) then return
        points.Delete(url)
    else
        points[url] = { position: position, duration: duration, saved: fsNow() }
    end if

    keys = points.Keys()
    if keys.Count() > 50 then
        oldestKey = keys[0]
        for each key in keys
            if points[key].saved < points[oldestKey].saved then oldestKey = key
        end for
        points.Delete(oldestKey)
    end if
    fsRegistryWrite("resume", points)
end sub
