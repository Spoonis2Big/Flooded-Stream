' Merges entries a playlist lists more than once: "ESPN FHD", "ESPN HD" and "ESPN 4K" become one channel that
' plays the preferred version and keeps the others as backups (the alternates array). Movies and series listed
' twice in a list become one item too. A BrightScript port of Duplicates.cs: the same rules in all three apps.

function fsDuplicatesData() as Object
    if m.fsDuplicatesData = invalid then
        words = "8K|4K|UHD|FHD|HD|SD|HEVC|H\.?265|H264|RAW"
        m.fsDuplicatesData = {
            ' Which version plays first: full HD, HD, unmarked, then 4K, 8K and SD. HEVC and raw feeds go last.
            preference: ["FHD", "HD", "", "4K", "8K", "SD"],
            slow: { HEVC: true, H265: true, RAW: true },
            qualityWord: CreateObject("roRegex", "^[\[(]?(" + words + ")[\])]?$", "i"),
            qualityWords: CreateObject("roRegex", "(^|\s)[\[(]?(" + words + ")[\])]?(?=\s|$)", "i"),
            ' ASCII other than a-z, 0-9 and "+" (names are lower-cased first). Letters of other scripts are kept.
            punctuation: CreateObject("roRegex", "[\x00-\x2A\x2C-\x2F\x3A-\x60\x7B-\x7F]", ""),
            ' Empty event slots share names like "No Event Streaming"; they are different channels.
            placeholder: CreateObject("roRegex", "\b(no event|no stream|offline|coming soon)", "i")
        }
    end if
    return m.fsDuplicatesData
end function

' What makes two names the same: letters and digits, ignoring case, spacing, punctuation and quality words.
' "+" is kept, so "Channel 4 +1" stays apart from "Channel 4".
function fsDupKey(name as String) as String
    d = fsDuplicatesData()
    return d.punctuation.ReplaceAll(LCase(d.qualityWords.ReplaceAll(name, " ")), "")
end function

' Lower plays first. Judged on the name's quality words.
function fsDupRank(name as String) as Integer
    d = fsDuplicatesData()
    quality = ""
    slow = false
    for each word in name.Split(" ")
        match = d.qualityWord.Match(word)
        if match.Count() > 1 then
            w = UCase(match[1]).Replace(".", "")
            if d.slow.DoesExist(w) then
                slow = true
            else if w = "UHD" then
                quality = "4K"
            else if w <> "H264" then
                quality = w
            end if
        end if
    end for
    rank = 0
    for i = 0 to d.preference.Count() - 1
        if d.preference[i] = quality then rank = i * 2
    end for
    if slow then rank = rank + 1
    return rank
end function

' Merges live channels ({ name, url, group, logo, tvgId, ... }) with the same name in the same group. Groups that
' differ only by a quality word ("UK · Entertainment HEVC") are folded into the plain group when the playlist has
' one. Channels whose guide ids differ are different channels and are never merged. Every channel returned has
' an alternates array.
function fsMergeChannels(channels as Object) as Object
    d = fsDuplicatesData()
    groups = {}
    groups.SetModeCaseSensitive()
    for each c in channels
        if c.group <> "" then groups[c.group] = true
    end for
    families = {}
    families.SetModeCaseSensitive()

    open = {}
    open.SetModeCaseSensitive()
    clusters = []
    for each c in channels
        if c.alternates = invalid then c.alternates = []
        key = fsDupKey(c.name)
        if key = "" or d.placeholder.IsMatch(c.name) then
            clusters.Push([c])
        else
            at = fsDupFamily(c.group, groups, families) + Chr(1) + key
            list = open[at]
            if list <> invalid and fsDupSameGuide(list, c) then
                list.Push(c)
            else
                list = [c]
                open[at] = list
                clusters.Push(list)
            end if
        end if
    end for

    result = []
    for each list in clusters
        family = fsDupFamily(list[0].group, groups, families)
        if list.Count() = 1 then
            list[0].group = family
            result.Push(list[0])
        else
            for i = 0 to list.Count() - 1
                list[i].dupRank = fsDupRank(list[i].name) * 1000000 + i ' ties keep playlist order
            end for
            list.SortBy("dupRank")
            best = list[0]
            best.group = family
            alternates = []
            alternates.Append(best.alternates)
            for i = 1 to list.Count() - 1
                other = list[i]
                alternates.Push(other.url)
                alternates.Append(other.alternates)
                if best.logo = "" then best.logo = other.logo
                if best.tvgId = "" then best.tvgId = other.tvgId
                if best.tvgName <> invalid and best.tvgName = "" and other.tvgName <> invalid then best.tvgName = other.tvgName
            end for
            best.alternates = alternates
            best.Delete("dupRank")
            result.Push(best)
        end if
    end for
    return result
end function

function fsDupFamily(group as String, groups as Object, families as Object) as String
    if group = "" then return ""
    family = families[group]
    if family <> invalid then return family
    plain = fsDuplicatesData().qualityWords.ReplaceAll(group, " ")
    while Instr(1, plain, "  ") > 0
        plain = plain.Replace("  ", " ")
    end while
    plain = plain.Trim()
    family = group
    if plain <> "" and plain <> group and groups.DoesExist(plain) then family = plain
    families[group] = family
    return family
end function

function fsDupSameGuide(list as Object, c as Object) as Boolean
    if c.tvgId = "" then return true
    for each other in list
        if other.tvgId <> "" and LCase(other.tvgId) <> LCase(c.tvgId) then return false
    end for
    return true
end function

' Merges movies or series ({ kind, id, title, poster, categoryId, rating, year, added, url }) with the same name and
' year. An entry without a year joins the one with the same name, when only one year is listed for it.
' Each item returned has an alternates array: for movies, the other versions' URLs; for series, their ids.
function fsMergeVodItems(items as Object) as Object
    byKey = {}
    byKey.SetModeCaseSensitive()
    dated = {} ' name key -> the dated clusters of that name
    dated.SetModeCaseSensitive()
    clusters = []
    for each item in items
        if item.alternates = invalid then item.alternates = []
        key = fsDupKey(item.title)
        if key = "" then
            clusters.Push({ items: [item], gone: false })
        else
            at = key + Chr(1) + item.year
            cluster = byKey[at]
            if cluster = invalid then
                cluster = { items: [], gone: false, key: key, year: item.year }
                byKey[at] = cluster
                clusters.Push(cluster)
                if item.year <> "" then
                    if dated[key] = invalid then dated[key] = []
                    dated[key].Push(cluster)
                end if
            end if
            cluster.items.Push(item)
        end if
    end for

    ' A name with no year joins the only dated entry of that name.
    for each cluster in clusters
        if cluster.key <> invalid and cluster.year = "" then
            targets = dated[cluster.key]
            if targets <> invalid and targets.Count() = 1 then
                targets[0].items.Append(cluster.items)
                cluster.gone = true
            end if
        end if
    end for

    result = []
    for each cluster in clusters
        if not cluster.gone then result.Push(fsDupMergeVod(cluster.items))
    end for
    return result
end function

function fsDupMergeVod(list as Object) as Object
    if list.Count() = 1 then return list[0]
    for i = 0 to list.Count() - 1
        list[i].dupRank = fsDupRank(list[i].title) * 1000000 + i ' ties keep list order
    end for
    list.SortBy("dupRank")
    best = list[0]
    seen = {}
    seen.SetModeCaseSensitive()
    alternates = []
    for i = 0 to list.Count() - 1
        item = list[i]
        item.Delete("dupRank")
        candidates = []
        if i > 0 then
            if item.kind = "movie" then candidates.Push(item.url) else candidates.Push(item.id)
        end if
        candidates.Append(item.alternates)
        for each value in candidates
            if value <> "" and value <> best.url and value <> best.id and not seen.DoesExist(value) then
                seen[value] = true
                alternates.Push(value)
            end if
        end for
        if best.poster = "" then best.poster = item.poster
        if best.rating = "" then best.rating = item.rating
        if best.year = "" then best.year = item.year
        if item.added > best.added then best.added = item.added
    end for
    best.alternates = alternates
    return best
end function
