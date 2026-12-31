' How categories are scaled back and ordered, the same in every Flooded Stream app (a port of CategoryRules.swift,
' tested against samples/category-cases.tsv):
'
' - Look-alikes merge. Groups that differ only by tags like HD, 4K, HEVC, Backup or VIP ("Sports", "Sports HD",
'   "Sports (Backup)") become one, named after the plain one when the playlist has it. A group with no look-alike
'   keeps its name.
' - Sections. Live TV groups are folded by keyword into broad sections (Sports, News, Kids...). With several countries
'   the country stays in front ("US · Sports"). A group that matches no keyword stands on its own.
' - A-Z. Categories sort by name, ignoring case and a leading "The", with numbers in number order.

function fsCategoryData() as Object
    if m.fsCategoryData = invalid then
        noise = {}
        for each w in "8K 4K UHD FHD HD SD HEVC H265 H.265 H264 H.264 RAW BACKUP BACKUPS VIP PREMIUM ALT MULTI HQ LQ 50FPS 60FPS FPS".Split(" ")
            noise[w] = true
        end for
        sections = []
        for each s in [
            ["Kids", "kids kid children childrens cartoon cartoons junior family infantil"],
            ["Sports", "sport sports nfl nba mlb nhl mls wnba ncaa ncaaf ncaab football soccer basketball baseball hockey golf tennis cricket rugby boxing ufc wwe aew mma racing motorsport motorsports f1 nascar ppv epl laliga bundesliga espn bein dazn olympics deportes deporte"],
            ["News", "news weather business politics noticias"],
            ["Movies", "movie movies cinema film films hbo cinemax showtime starz epix mgm peliculas cine"],
            ["Music", "music radio mtv musica"],
            ["Documentaries", "documentary documentaries docs nature history science discovery education educational"],
            ["Local", "local locals regional abc cbs nbc fox pbs cw"],
            ["Religion", "religion religious faith christian islamic gospel"],
            ["Entertainment", "entertainment general variety drama comedy lifestyle reality shows 24/7"]
        ]
            words = {}
            for each w in s[1].Split(" ")
                words[w] = true
            end for
            sections.Push({ name: s[0], words: words })
        end for
        m.fsCategoryData = {
            noise: noise,
            sections: sections,
            spaces: CreateObject("roRegex", "\s+", ""),
            ' ASCII spaces and punctuation; letters of other scripts count as letters.
            separators: CreateObject("roRegex", "[\x00-\x2F\x3A-\x40\x5B-\x60\x7B-\x7F]+", ""),
            digit: CreateObject("roRegex", "[0-9]", "")
        }
    end if
    return m.fsCategoryData
end function

' The name without its tags: "Sports HD (Backup)" -> "Sports". "" when it is all tags.
function fsCatPlain(name as String) as String
    d = fsCategoryData()
    words = []
    for each word in d.spaces.Split(name.Trim())
        if word <> "" and not d.noise.DoesExist(UCase(fsCatTrimBrackets(word))) then words.Push(word)
    end for
    while words.Count() > 0
        last = words[words.Count() - 1]
        if last <> "-" and last <> "|" and last <> "/" and last <> "·" and last <> ":" then exit while
        words.Pop()
    end while
    return words.Join(" ")
end function

function fsCatTrimBrackets(word as String) as String
    brackets = "[](){}"
    while Len(word) > 0 and Instr(1, brackets, Left(word, 1)) > 0
        word = Mid(word, 2)
    end while
    while Len(word) > 0 and Instr(1, brackets, Right(word, 1)) > 0
        word = Left(word, Len(word) - 1)
    end while
    return word
end function

function fsCatFamilyKey(name as String) as String
    p = fsCatPlain(name)
    if p = "" then p = name
    return LCase(p)
end function

' The name each group is shown under once look-alikes are merged, keyed by the group's own name (case-sensitive).
' Groups without a look-alike map to themselves.
function fsCatFamilies(groups as Object) as Object
    members = {}
    members.SetModeCaseSensitive()
    order = []
    for each g in groups
        key = fsCatFamilyKey(g)
        list = members[key]
        if list = invalid then
            list = []
            members[key] = list
            order.Push(key)
        end if
        found = false
        for each other in list
            if other = g then found = true
        end for
        if not found then list.Push(g)
    end for

    result = {}
    result.SetModeCaseSensitive()
    for each key in order
        list = members[key]
        name = ""
        if list.Count() = 1 then
            name = list[0]
        else
            ' The plain one if the playlist has it, else the first one without its tags.
            for each g in list
                if name = "" and fsCatPlain(g) = g then name = g
            end for
            if name = "" then name = fsCatPlain(list[0])
            if name = "" then name = list[0]
        end if
        for each g in list
            result[g] = name
        end for
    end for
    return result
end function

' The section a live TV group belongs in ("Sports", or "US · Sports" when the group has a country in front), or ""
' when no keyword matches.
function fsCatSection(group as String) as String
    d = fsCategoryData()
    country = ""
    body = group
    dot = Instr(1, group, " · ")
    if dot > 0 then
        country = Left(group, dot - 1)
        body = Mid(group, dot + Len(" · "))
    end if
    lower = LCase(body)
    words = {}
    for each w in d.separators.Split(lower)
        if w <> "" then words[w] = true
    end for
    if Instr(1, lower, "24/7") > 0 then words["24/7"] = true
    for each section in d.sections
        for each w in words
            if section.words.DoesExist(w) then
                if country <> "" then return country + " · " + section.name
                return section.name
            end if
        end for
    end for
    return ""
end function

' The country in front of a group's or section's name ("UK" of "UK · Sports"), or "".
function fsCatCountry(name as String) as String
    dot = Instr(1, name, " · ")
    if dot = 0 then return ""
    return Left(name, dot - 1)
end function

' The sections a live TV category can be moved to: the broad ones of its own country, the broad ones without a
' country, then the others the playlist has (others, A-Z). The one it is in (current) and hidden ones are left out.
function fsCatMoveTargets(name as String, current as String, others as Object, hidden as Object) as Object
    all = []
    country = fsCatCountry(name)
    sections = fsCategoryData().sections
    if country <> "" then
        for each section in sections
            all.Push(country + " · " + section.name)
        end for
    end if
    for each section in sections
        all.Push(section.name)
    end for
    all.Append(others)

    seen = {}
    seen.SetModeCaseSensitive()
    result = []
    for each target in all
        if target <> current and not seen.DoesExist(target) and not hidden.DoesExist("section:" + target) then result.Push(target)
        seen[target] = true
    end for
    return result
end function

' Sort key for A-Z: case ignored, a leading "The " ignored, numbers compared as numbers.
function fsCatSortKey(name as String) as String
    d = fsCategoryData()
    s = LCase(name.Trim())
    if Left(s, 4) = "the " then s = Mid(s, 5)
    out = ""
    digits = ""
    for i = 1 to Len(s)
        c = Mid(s, i, 1)
        if d.digit.IsMatch(c) then
            digits = digits + c
        else
            if digits <> "" then out = out + fsCatPadDigits(digits)
            digits = ""
            out = out + c
        end if
    end for
    if digits <> "" then out = out + fsCatPadDigits(digits)
    return out
end function

function fsCatPadDigits(digits as String) as String
    if Len(digits) >= 8 then return digits
    return String(8 - Len(digits), "0") + digits
end function

' Sorts an array of AAs A-Z by their field, in place; ties keep their order.
sub fsCatSortAZ(items as Object, field as String)
    for i = 0 to items.Count() - 1
        items[i].catSort = fsCatSortKey(items[i][field]) + Chr(1) + fsCatPadDigits(i.ToStr())
    end for
    items.SortBy("catSort")
    for each item in items
        item.Delete("catSort")
    end for
end sub

' Names A-Z (a new array).
function fsCatSortNames(names as Object) as Object
    items = []
    for each n in names
        items.Push({ name: n })
    end for
    fsCatSortAZ(items, "name")
    result = []
    for each item in items
        result.Push(item.name)
    end for
    return result
end function

' Movies and series newest first, in place; those without a date ("added" 0) keep their order after the dated ones.
sub fsCatNewestFirst(items as Object)
    for i = 0 to items.Count() - 1
        added = 0
        if items[i].added > 0 then added = items[i].added
        items[i].catSort = added * 100000# + (items.Count() - i) ' ties keep their order
    end for
    items.SortBy("catSort", "r")
    for each item in items
        item.Delete("catSort")
    end for
end sub

' ---------- hidden categories (kept in the registry, see Settings.brs) ----------

' Live TV: group names, and "section:<name>" for whole sections. A case-sensitive set.
function fsLoadHiddenCategories() as Object
    return fsCatLoadSet("hiddenCategories")
end function

' Movies and series: "movie:<ids>" / "series:<ids>", ids as the category node has them ("12,15" when merged).
function fsLoadHiddenVodCategories() as Object
    return fsCatLoadSet("hiddenVodCategories")
end function

function fsCatLoadSet(key as String) as Object
    keys = {}
    keys.SetModeCaseSensitive()
    saved = fsRegistryRead(key)
    if type(saved) = "roArray" then
        for each s in saved
            if fsStr(s) <> "" then keys[fsStr(s)] = true
        end for
    end if
    return keys
end function

sub fsHideCategory(key as String, vod as Boolean)
    name = "hiddenCategories"
    if vod then name = "hiddenVodCategories"
    keys = fsCatLoadSet(name)
    keys[key] = true
    fsRegistryWrite(name, keys.Keys())
end sub

' Live TV groups the user moved: a case-sensitive AA, group name -> the section it is in now ("": on its own).
function fsLoadMovedCategories() as Object
    moved = {}
    moved.SetModeCaseSensitive()
    saved = fsRegistryRead("movedCategories")
    if type(saved) = "roAssociativeArray" then
        for each group in saved
            moved[group] = fsStr(saved[group])
        end for
    end if
    return moved
end function

' Moves groups to a section ("": on their own; invalid: back to where they are sorted by themselves).
sub fsMoveCategories(groups as Object, section as Dynamic)
    moved = fsLoadMovedCategories()
    for each group in groups
        if section = invalid then
            moved.Delete(group)
        else
            moved[group] = section
        end if
    end for
    fsRegistryWrite("movedCategories", moved)
end sub

sub fsResetMovedCategories()
    section = fsRegistry()
    section.Delete("movedCategories")
    section.Flush()
end sub

' How many categories are hidden, live and VOD together.
function fsHiddenCategoryCount() as Integer
    return fsLoadHiddenCategories().Count() + fsLoadHiddenVodCategories().Count()
end function

sub fsShowAllCategories()
    section = fsRegistry()
    section.Delete("hiddenCategories")
    section.Delete("hiddenVodCategories")
    section.Flush()
end sub
