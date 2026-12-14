' Movie and series details from The Movie Database (themoviedb.org), with the user's own free API key.
' Fills in what the provider leaves blank. A BrightScript port of Tmdb.cs. fsTmdbFind downloads: Task threads only.
'
' Info: { id, plot, genre, cast, director, duration, releaseDate, poster, backdrop, rating ("6.2 / 10"), year }

' The best match for a title from the provider, or invalid when TMDB has no convincing one.
' kind is "movie" or "series"; year is "" when unknown. Returns { ok, info, error }: a lookup that found nothing
' is ok with info invalid.
function fsTmdbFind(kind as String, name as String, year as String, key as String, language as String) as Object
    query = fsTmdbQuery(name)
    if query = "" or key.Trim() = "" then return { ok: true, info: invalid, error: "" }
    kindPath = "movie"
    yearParam = "primary_release_year"
    if kind = "series" then
        kindPath = "tv"
        yearParam = "first_air_date_year"
    end if

    id = ""
    if year <> "" then
        search = fsTmdbGet("/search/" + kindPath + "?query=" + fsUrlEncode(query) + "&" + yearParam + "=" + year, key, language)
        if not search.ok then return search
        id = fsTmdbBestMatch(search.json, query, year)
    end if
    if id = "" then
        search = fsTmdbGet("/search/" + kindPath + "?query=" + fsUrlEncode(query), key, language)
        if not search.ok then return search
        id = fsTmdbBestMatch(search.json, query, year)
    end if
    if id = "" then return { ok: true, info: invalid, error: "" }

    details = fsTmdbGet("/" + kindPath + "/" + id + "?append_to_response=credits", key, language)
    if not details.ok then return details
    return { ok: true, info: fsTmdbDetails(details.json, kind), error: "" }
end function

' Returns { ok, json, error, info: invalid }.
function fsTmdbGet(path as String, key as String, language as String) as Object
    key = key.Trim()
    separator = "?"
    if Instr(1, path, "?") > 0 then separator = "&"
    url = "https://api.themoviedb.org/3" + path + separator + "language=" + fsUrlEncode(language)
    headers = {}
    if fsTmdbIsReadToken(key) then
        headers["Authorization"] = "Bearer " + key
    else
        url = url + "&api_key=" + fsUrlEncode(key)
    end if
    response = fsHttpGet(url, 20000, headers)
    if response.code = 401 then return { ok: false, json: invalid, info: invalid, error: "TMDB didn't accept the API key. Check it in Settings." }
    if not response.ok then return { ok: false, json: invalid, info: invalid, error: "Couldn't reach TMDB. " + response.error }
    json = ParseJson(response.body)
    if json = invalid then return { ok: false, json: invalid, info: invalid, error: "TMDB's answer wasn't valid JSON." }
    return { ok: true, json: json, info: invalid, error: "" }
end function

' The "API read access token" is a long JWT ("eyJ..."); the "API key" is 32 hex characters.
function fsTmdbIsReadToken(key as String) as Boolean
    return Len(key) > 40 and Left(key, 3) = "eyJ"
end function

' What to search for: the cleaned title without quality, year or country ("The Office (US) HD" -> "The Office").
function fsTmdbQuery(name as String) as String
    country = CreateObject("roRegex", "\s*[\(\[][A-Za-z]{2,3}[\)\]]\s*$", "")
    return country.Replace(fsCleanName(name).title, "").Trim()
end function

' Picks a search result's id: the first whose title (or original title) is the same as the query, preferring the
' right year. With no title match, a result of the right year in the top three will do. Otherwise "".
function fsTmdbBestMatch(search as Dynamic, query as String, year as String) as String
    if type(search) <> "roAssociativeArray" or type(search.results) <> "roArray" then return ""
    key = fsDupKey(query)
    best = ""
    bestScore = 0
    index = 0
    for each r in search.results
        id = fsFirst(r, ["id"])
        if id <> "" then
            same = false
            for each field in ["title", "name", "original_title", "original_name"]
                t = fsFirst(r, [field])
                if t <> "" and fsDupKey(t) = key then same = true
            end for
            resultYear = fsTmdbYear(fsFirst(r, ["release_date", "first_air_date"]))
            yearScore = 0
            if year <> "" and resultYear <> "" then
                diff = Abs(year.ToInt() - resultYear.ToInt())
                if diff = 0 then
                    yearScore = 2
                else if diff = 1 then
                    yearScore = 1
                else
                    yearScore = -10
                end if
            end if
            score = 0
            if same then
                score = 3 + yearScore
            else if yearScore = 2 and index < 3 then
                score = 1
            end if
            if score > bestScore then
                best = id
                bestScore = score
                if score >= 5 then exit for
            end if
            index = index + 1
        end if
    end for
    return best
end function

function fsTmdbDetails(d as Dynamic, kind as String) as Object
    info = { id: "", plot: "", genre: "", cast: "", director: "", duration: "", releaseDate: "", poster: "", backdrop: "", rating: "", year: "" }
    if type(d) <> "roAssociativeArray" then return info
    info.id = fsFirst(d, ["id"])
    info.plot = fsFirst(d, ["overview"])
    info.genre = fsTmdbNames(d.genres, 99).Join(", ")
    credits = d.credits
    if type(credits) = "roAssociativeArray" then
        info.cast = fsTmdbNames(credits.cast, 6).Join(", ")
        if kind <> "series" and type(credits.crew) = "roArray" then
            directors = []
            seen = {}
            for each c in credits.crew
                name = fsFirst(c, ["name"])
                if fsFirst(c, ["job"]) = "Director" and name <> "" and not seen.DoesExist(name) then
                    seen[name] = true
                    directors.Push(name)
                end if
            end for
            info.director = directors.Join(", ")
        end if
    end if

    minutes = 0
    if kind = "series" then
        if type(d.episode_run_time) = "roArray" and d.episode_run_time.Count() > 0 then minutes = fsToInt(fsStr(d.episode_run_time[0]))
        info.releaseDate = fsFirst(d, ["first_air_date"])
    else
        minutes = fsToInt(fsFirst(d, ["runtime"]))
        info.releaseDate = fsFirst(d, ["release_date"])
    end if
    if minutes > 0 then info.duration = fsTmdbMinutes(minutes)
    info.year = fsTmdbYear(info.releaseDate)
    info.poster = fsTmdbImage(fsFirst(d, ["poster_path"]), "w500")
    info.backdrop = fsTmdbImage(fsFirst(d, ["backdrop_path"]), "w1280")
    if fsToInt(fsFirst(d, ["vote_count"])) > 0 then info.rating = fsRating(fsFirst(d, ["vote_average"]))
    return info
end function

' The provider's details ({ plot, genre, cast, director, duration, releaseDate, backdrop, ... }) with the blanks
' filled in from TMDB. Adds poster, rating and year (from TMDB only, "" when it has none).
function fsTmdbFill(details as Object, info as Dynamic) as Object
    for each field in ["poster", "rating", "year"]
        if not details.DoesExist(field) then details[field] = ""
    end for
    if info = invalid then return details
    for each field in ["plot", "genre", "cast", "director", "duration", "releaseDate", "backdrop", "poster", "rating", "year"]
        if fsStr(details[field]) = "" then details[field] = info[field]
    end for
    return details
end function

' "1h 52m", "45m".
function fsTmdbMinutes(minutes as Integer) as String
    if minutes < 60 then return minutes.ToStr() + "m"
    rest = (minutes mod 60).ToStr()
    if Len(rest) < 2 then rest = "0" + rest
    return (minutes \ 60).ToStr() + "h " + rest + "m"
end function

function fsTmdbYear(date as String) as String
    if Len(date) < 4 then return ""
    y = Left(date, 4)
    if y.ToInt() > 1800 then return y
    return ""
end function

function fsTmdbImage(path as String, size as String) as String
    if path = "" then return ""
    return "https://image.tmdb.org/t/p/" + size + path
end function

function fsTmdbNames(list as Dynamic, max as Integer) as Object
    names = []
    if type(list) <> "roArray" then return names
    for each e in list
        name = fsFirst(e, ["name"])
        if name <> "" then names.Push(name)
        if names.Count() >= max then exit for
    end for
    return names
end function
