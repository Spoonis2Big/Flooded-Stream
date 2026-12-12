' Xtream Codes accounts and API responses. A BrightScript port of XtreamAccount.cs and the live-TV part
' of XtreamLibrary.cs. Panels differ a lot (numbers as strings, "" instead of null, arrays instead of
' objects), so every read is defensive.

' An account: { base, username, password }. A server without a scheme gets http://.
function fsXtreamAccount(server as String, username as String, password as String) as Object
    base = server.Trim()
    while Right(base, 1) = "/"
        base = Left(base, Len(base) - 1)
    end while
    if base <> "" and not fsIsHttpUrl(base) then base = "http://" + base
    return { base: base, username: username.Trim(), password: password }
end function

function fsXtreamAuth(account as Object) as String
    return "username=" + fsUrlEncode(account.username) + "&password=" + fsUrlEncode(account.password)
end function

function fsXtreamPathAuth(account as Object) as String
    return fsUrlEncode(account.username) + "/" + fsUrlEncode(account.password)
end function

function fsXtreamApiUrl(account as Object, action = "" as String, extra = "" as String) as String
    url = account.base + "/player_api.php?" + fsXtreamAuth(account)
    if action <> "" then url = url + "&action=" + action
    return url + extra
end function

function fsXtreamGuideUrl(account as Object) as String
    return account.base + "/xmltv.php?" + fsXtreamAuth(account)
end function

' Now-and-next guide data for one live channel.
function fsXtreamEpgUrl(account as Object, streamId as String, limit = 12 as Integer) as String
    return fsXtreamApiUrl(account, "get_short_epg", "&stream_id=" + fsUrlEncode(streamId) + "&limit=" + limit.ToStr())
end function

' Live channels are played as HLS: Roku can't play the default continuous .ts streams.
function fsXtreamLiveUrl(account as Object, streamId as String) as String
    return account.base + "/live/" + fsXtreamPathAuth(account) + "/" + streamId + ".m3u8"
end function

function fsXtreamMovieUrl(account as Object, streamId as String, extension = "mp4" as String) as String
    if extension = "" then extension = "mp4"
    return account.base + "/movie/" + fsXtreamPathAuth(account) + "/" + streamId + "." + extension
end function

function fsXtreamEpisodeUrl(account as Object, episodeId as String, extension = "mp4" as String) as String
    if extension = "" then extension = "mp4"
    return account.base + "/series/" + fsXtreamPathAuth(account) + "/" + episodeId + "." + extension
end function

' Recognises an Xtream playlist, guide or API URL (.../get.php?username=...&password=...), so that a pasted
' playlist URL can use the account's API. Returns an account, or invalid.
function fsXtreamTryParse(url as String) as Dynamic
    url = url.Trim()
    if not fsIsHttpUrl(url) then return invalid

    q = Instr(1, url, "?")
    if q = 0 then return invalid
    address = Left(url, q - 1)
    query = Mid(url, q + 1)
    h = Instr(1, query, "#")
    if h > 0 then query = Left(query, h - 1)

    slash = 0
    for i = Len(address) to 1 step -1
        if Mid(address, i, 1) = "/" then
            slash = i
            exit for
        end if
    end for
    if slash <= Instr(1, address, "://") + 2 then return invalid

    file = LCase(Mid(address, slash + 1))
    if file <> "get.php" and file <> "xmltv.php" and file <> "player_api.php" then return invalid

    user = ""
    pass = ""
    for each pair in query.Split("&")
        eq = Instr(1, pair, "=")
        if eq > 0 then
            key = LCase(fsUrlDecode(Left(pair, eq - 1)))
            value = fsUrlDecode(Mid(pair, eq + 1))
            if key = "username" then
                user = value
            else if key = "password" then
                pass = value
            end if
        end if
    end for
    if user = "" or pass = "" then return invalid

    return fsXtreamAccount(Left(address, slash - 1), user, pass)
end function

' "" if the player_api.php answer (no action) says the login is good, otherwise a message for the user.
function fsXtreamLoginProblem(info as Dynamic) as String
    if type(info) <> "roAssociativeArray" then return "The server didn't answer like an Xtream Codes server. Check the server address."
    userInfo = info["user_info"]
    if type(userInfo) <> "roAssociativeArray" then return "The server didn't answer like an Xtream Codes server. Check the server address."
    if fsStr(userInfo["auth"]) = "0" then return "Login failed: check the username and password."
    status = LCase(fsStr(userInfo["status"]))
    if status <> "" and status <> "active" then return "The account is " + status + "."
    return ""
end function

' [{ id, name }] from get_live_categories / get_vod_categories / get_series_categories, names tidied (TitleCleaner.brs).
function fsXtreamCategories(json as Dynamic) as Object
    categories = []
    if type(json) <> "roArray" then return categories
    names = []
    for each c in json
        id = fsFirst(c, ["category_id"])
        if id <> "" then
            name = fsFirst(c, ["category_name"])
            if name = "" then name = "Other"
            categories.Push({ id: id, name: name })
            names.Push(name)
        end if
    end for
    clean = fsCleanGroups(names)
    for each c in categories
        c.name = clean[c.name]
    end for
    return categories
end function

' Channels from get_live_streams, in the same shape as fsParseM3u's, grouped by category name.
' Channels keep the order of their categories, as the provider lists them.
function fsXtreamLiveChannels(streams as Dynamic, categoriesJson as Dynamic, account as Object) as Object
    categories = fsXtreamCategories(categoriesJson)
    names = {}
    for each c in categories
        names[c.id] = c.name
    end for

    byCategory = {}
    loose = []
    if type(streams) = "roArray" then
        for each s in streams
            id = fsFirst(s, ["stream_id"])
            if id <> "" then
                rawName = fsFirst(s, ["name"])
                name = fsFixCaps(fsCleanName(rawName).display)
                if name = "" then name = "Untitled"
                if rawName = name then rawName = ""
                categoryId = fsFirst(s, ["category_id"])
                group = ""
                if names.DoesExist(categoryId) then group = names[categoryId]
                channel = {
                    name: name,
                    url: fsXtreamLiveUrl(account, id),
                    group: group,
                    logo: fsUrlOrEmpty(fsFirst(s, ["stream_icon"])),
                    tvgId: fsFirst(s, ["epg_channel_id"]),
                    tvgName: "",
                    streamId: id,
                    rawName: rawName
                }
                if names.DoesExist(categoryId) then
                    if not byCategory.DoesExist(categoryId) then byCategory[categoryId] = []
                    byCategory[categoryId].Push(channel)
                else
                    loose.Push(channel)
                end if
            end if
        end for
    end if

    channels = []
    for each c in categories
        if byCategory.DoesExist(c.id) then channels.Append(byCategory[c.id])
    end for
    channels.Append(loose)
    return channels
end function
