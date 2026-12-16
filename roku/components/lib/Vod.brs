' Movies and series from an Xtream Codes account. A BrightScript port of XtreamParser in XtreamLibrary.cs.
'
' Item: { kind: "movie" | "series", id, title, poster, categoryId, rating, year, added, url (movies only) }
' Details: { plot, genre, cast, director, duration, releaseDate, backdrop, seasons }
' Season: { number, name, episodes: [ { id, season, number, title, url, plot, duration, image } ] }

function fsVodActions(kind as String) as Object
    if kind = "series" then return { categories: "get_series_categories", items: "get_series", info: "get_series_info", idParam: "series_id" }
    return { categories: "get_vod_categories", items: "get_vod_streams", info: "get_vod_info", idParam: "vod_id" }
end function

function fsXtreamVodItems(json as Dynamic, kind as String, account as Object) as Object
    items = []
    if type(json) <> "roArray" then return items
    for each e in json
        if kind = "series" then
            id = fsFirst(e, ["series_id"])
        else
            id = fsFirst(e, ["stream_id"])
        end if
        if id <> "" then
            rawTitle = fsFirst(e, ["name", "title"])
            clean = fsCleanName(rawTitle)
            title = clean.display
            if title = "" then title = "Untitled"
            item = {
                kind: kind,
                id: id,
                title: title,
                categoryId: fsFirst(e, ["category_id"]),
                rating: fsRating(fsFirst(e, ["rating"])),
                url: ""
            }
            if kind = "series" then
                item.poster = fsUrlOrEmpty(fsFirst(e, ["cover", "stream_icon"]))
                item.year = fsVodYear(rawTitle, fsFirst(e, ["releaseDate", "release_date", "year"]))
                item.added = fsToInt(fsFirst(e, ["last_modified", "added"]))
            else
                item.poster = fsUrlOrEmpty(fsFirst(e, ["stream_icon", "cover"]))
                item.year = fsVodYear(rawTitle, fsFirst(e, ["year", "releaseDate", "releasedate"]))
                item.added = fsToInt(fsFirst(e, ["added"]))
                item.url = fsXtreamMovieUrl(account, id, fsFirst(e, ["container_extension"]))
            end if
            if item.year = "" then item.year = clean.year
            items.Push(item)
        end if
    end for
    return items
end function

' "7.5" -> "7.5 / 10"; "" when there is no rating.
function fsRating(s as String) as String
    if s = "" then return ""
    v = Val(s)
    if v <= 0 then return ""
    tenths = Int(v * 10 + 0.5)
    return (tenths \ 10).ToStr() + "." + (tenths mod 10).ToStr() + " / 10"
end function

' "7.5 / 10" -> "7.5" (for the badge on a poster).
function fsRatingNumber(rating as String) as String
    i = Instr(1, rating, " /")
    if i > 0 then return Left(rating, i - 1)
    return rating
end function

' Year from a release date ("2019-05-01") or, failing that, from the title ("Movie (2019)"). "" if none.
function fsVodYear(title as String, releaseDate as String) as String
    if Len(releaseDate) >= 4 then
        y = Left(releaseDate, 4)
        if fsIsYear(y) then return y
    end if
    for i = 1 to Len(title) - 5
        c = Mid(title, i, 1)
        if c = "(" or c = "[" then
            y = Mid(title, i + 1, 4)
            closing = Mid(title, i + 5, 1)
            if fsIsYear(y) and (closing = ")" or closing = "]") then return y
        end if
    end for
    return ""
end function

function fsIsYear(s as String) as Boolean
    if Len(s) <> 4 then return false
    for i = 1 to 4
        if Instr(1, "0123456789", Mid(s, i, 1)) = 0 then return false
    end for
    n = s.ToInt()
    return n > 1900 and n < 2100
end function

' "2019  |  ★ 7.5"
function fsVodSubtitle(item as Object) as String
    parts = []
    if item.year <> "" then parts.Push(item.year)
    if item.rating <> "" then parts.Push(item.rating)
    return parts.Join("  |  ")
end function

' The newest items first (by "added"), at most max of them.
function fsVodRecent(items as Object, max as Integer) as Object
    sorted = []
    for each item in items
        if item.added > 0 then sorted.Push(item)
    end for
    sorted.SortBy("added", "r")
    result = []
    for i = 0 to sorted.Count() - 1
        if i >= max then exit for
        result.Push(sorted[i])
    end for
    return result
end function

' Items whose title contains every word of the query (case-insensitive), at most max of them.
function fsVodSearch(items as Object, query as String, max as Integer) as Object
    words = []
    for each w in LCase(query).Split(" ")
        if w <> "" then words.Push(w)
    end for
    result = []
    if words.Count() = 0 then return result
    for each item in items
        title = LCase(item.title)
        found = true
        for each w in words
            if Instr(1, title, w) = 0 then
                found = false
                exit for
            end if
        end for
        if found then
            result.Push(item)
            if result.Count() >= max then exit for
        end if
    end for
    return result
end function

function fsXtreamMovieDetails(json as Dynamic) as Object
    details = fsEmptyVodDetails()
    if type(json) <> "roAssociativeArray" then return details
    info = json["info"]
    if type(info) <> "roAssociativeArray" then return details ' some panels send "info": []
    details.plot = fsFirst(info, ["plot", "description"])
    details.genre = fsFirst(info, ["genre"])
    details.cast = fsFirst(info, ["cast", "actors"])
    details.director = fsFirst(info, ["director"])
    details.duration = fsFirst(info, ["duration"])
    details.releaseDate = fsFirst(info, ["releasedate", "release_date", "releaseDate"])
    backdrop = fsFirstUrlOf(info["backdrop_path"])
    if backdrop = "" then backdrop = fsUrlOrEmpty(fsFirst(info, ["movie_image", "cover_big"]))
    details.backdrop = backdrop
    return details
end function

function fsXtreamSeriesDetails(json as Dynamic, account as Object) as Object
    details = fsEmptyVodDetails()
    if type(json) <> "roAssociativeArray" then return details

    info = json["info"]
    if type(info) = "roAssociativeArray" then
        details.plot = fsFirst(info, ["plot"])
        details.genre = fsFirst(info, ["genre"])
        details.cast = fsFirst(info, ["cast"])
        details.director = fsFirst(info, ["director"])
        details.releaseDate = fsFirst(info, ["releaseDate", "release_date"])
        backdrop = fsFirstUrlOf(info["backdrop_path"])
        if backdrop = "" then backdrop = fsUrlOrEmpty(fsFirst(info, ["cover"]))
        details.backdrop = backdrop
    end if

    seasonNames = {}
    if type(json["seasons"]) = "roArray" then
        for each s in json["seasons"]
            number = fsFirst(s, ["season_number"])
            name = fsFirst(s, ["name"])
            if number <> "" and name <> "" and not seasonNames.DoesExist(number) then seasonNames[number] = name
        end for
    end if

    ' "episodes" is usually { "1": [...], "2": [...] } but some panels send [[...], [...]].
    lists = []
    episodes = json["episodes"]
    if type(episodes) = "roAssociativeArray" then
        for each key in episodes
            lists.Push(episodes[key])
        end for
    else if type(episodes) = "roArray" then
        lists = episodes
    end if

    bySeason = {}
    seasonNumbers = []
    for each list in lists
        if type(list) = "roArray" then
            for each e in list
                id = fsFirst(e, ["id"])
                if id <> "" then
                    season = fsToInt(fsFirst(e, ["season"]))
                    if season = 0 then season = 1
                    number = fsToInt(fsFirst(e, ["episode_num"]))
                    title = fsCleanEpisodeTitle(fsFirst(e, ["title"]), number)
                    epInfo = e["info"]
                    episode = { id: id, season: season, number: number, title: title, url: fsXtreamEpisodeUrl(account, id, fsFirst(e, ["container_extension"])), plot: "", duration: "", image: "" }
                    if type(epInfo) = "roAssociativeArray" then
                        episode.plot = fsFirst(epInfo, ["plot"])
                        episode.duration = fsFirst(epInfo, ["duration"])
                        episode.image = fsUrlOrEmpty(fsFirst(epInfo, ["movie_image"]))
                    end if
                    key = season.ToStr()
                    if not bySeason.DoesExist(key) then
                        bySeason[key] = []
                        seasonNumbers.Push(season)
                    end if
                    bySeason[key].Push(episode)
                end if
            end for
        end if
    end for

    seasonNumbers.Sort()
    for each number in seasonNumbers
        key = number.ToStr()
        list = bySeason[key]
        list.SortBy("number")
        name = "Season " + key
        if seasonNames.DoesExist(key) then name = seasonNames[key]
        details.seasons.Push({ number: number, name: name, episodes: list })
    end for
    return details
end function

function fsEmptyVodDetails() as Object
    return { plot: "", genre: "", cast: "", director: "", duration: "", releaseDate: "", backdrop: "", seasons: [] }
end function

' backdrop_path is an array of URLs on most panels, a plain string on some.
function fsFirstUrlOf(value as Dynamic) as String
    if type(value) = "roArray" then
        for each v in value
            url = fsUrlOrEmpty(fsStr(v))
            if url <> "" then return url
        end for
        return ""
    end if
    return fsUrlOrEmpty(fsStr(value))
end function

' "S01E02"
function fsEpisodeLabel(season as Integer, number as Integer) as String
    s = season.ToStr()
    if season < 10 then s = "0" + s
    n = number.ToStr()
    if number < 10 then n = "0" + n
    return "S" + s + "E" + n
end function

' The provider's categories ({ id, name }) A-Z, with look-alikes merged ("Action", "Action HD" -> "Action", id
' "12,15") and those in hidden ("movie:<id>" / "series:<id>") left out.
function fsVodCategoryList(categories as Object, kind as String, hidden as Object) as Object
    names = []
    for each c in categories
        names.Push(c.name)
    end for
    families = fsCatFamilies(names)
    byName = {}
    byName.SetModeCaseSensitive()
    merged = []
    for each c in categories
        name = families[c.name]
        entry = byName[name]
        if entry = invalid then
            entry = { name: name, ids: [] }
            byName[name] = entry
            merged.Push(entry)
        end if
        entry.ids.Push(c.id)
    end for
    result = []
    for each entry in merged
        id = entry.ids.Join(",")
        if not hidden.DoesExist(kind + ":" + id) then result.Push({ id: id, name: entry.name })
    end for
    fsCatSortAZ(result, "name")
    return result
end function

' Items without those listed in a hidden category.
function fsVodWithoutHidden(items as Object, kind as String, hidden as Object) as Object
    if hidden.Count() = 0 then return items
    gone = {}
    gone.SetModeCaseSensitive()
    prefix = kind + ":"
    for each key in hidden
        if Left(key, Len(prefix)) = prefix then
            for each id in Mid(key, Len(prefix) + 1).Split(",")
                gone[id] = true
            end for
        end if
    end for
    result = []
    for each item in items
        if not gone.DoesExist(item.categoryId) then result.Push(item)
    end for
    return result
end function
