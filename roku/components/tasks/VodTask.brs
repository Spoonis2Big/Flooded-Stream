' Item nodes: title, HDPosterUrl, url (movies), streamFormat, ShortDescriptionLine1 (year | rating),
' ShortDescriptionLine2 (the rating alone, "7.5"), ReleaseDate (the year),
' plus itemId, kind and alternates (other versions: URLs of a movie, ids of a series; see Duplicates.brs).

sub init()
    m.top.functionName = "work"
end sub

sub work()
    account = fsSettingsAccount(m.top.settings)
    if account = invalid then
        finish("Movies and Series need an Xtream Codes login (or a get.php playlist URL).")
        return
    end if

    kind = m.top.kind
    actions = fsVodActions(kind)
    mode = m.top.mode
    param = m.top.param

    if mode = "categories" then
        response = fsHttpGetJson(fsXtreamApiUrl(account, actions.categories))
        if not response.ok then
            finish("Couldn't load the categories. " + response.error)
            return
        end if
        root = CreateObject("roSGNode", "ContentNode")
        addCategory(root, "recent", "Recently added")
        for each c in fsVodCategoryList(fsXtreamCategories(response.json), kind, fsLoadHiddenVodCategories())
            addCategory(root, c.id, c.name)
        end for
        m.top.content = root

    else if mode = "items" or mode = "search" then
        ' A category whose look-alikes were merged has several ids ("12,15"): their lists are downloaded together.
        url = fsXtreamApiUrl(account, actions.items)
        urls = [url]
        if mode = "items" and param <> "recent" then
            urls = []
            for each id in param.Split(",")
                urls.Push(url + "&category_id=" + fsUrlEncode(id))
            end for
        end if
        items = []
        for each response in fsHttpGetAll(urls, 120000)
            response = fsHttpJson(response)
            if not response.ok then
                finish("Couldn't load the list. " + response.error)
                return
            end if
            items.Append(fsXtreamVodItems(response.json, kind, account))
        end for
        items = fsMergeVodItems(items)
        if mode = "search" or param = "recent" then items = fsVodWithoutHidden(items, kind, fsLoadHiddenVodCategories())
        if mode = "search" then
            items = fsVodSearch(items, param, 200)
        else if param = "recent" then
            items = fsVodRecent(items, 60)
        else
            fsCatNewestFirst(items)
        end if
        m.top.content = itemNodes(items)

    else if mode = "details" then
        ' param is the item's id, then its other versions' ids, separated by commas. A merged series uses the
        ' first version that has episodes; a movie's details come from the first.
        ids = param.Split(",")
        details = invalid
        for i = 0 to ids.Count() - 1
            response = fsHttpGetJson(fsXtreamApiUrl(account, actions.info, "&" + actions.idParam + "=" + fsUrlEncode(ids[i])))
            if response.ok then
                if kind <> "series" then
                    details = fsXtreamMovieDetails(response.json)
                    exit for
                end if
                found = fsXtreamSeriesDetails(response.json, account)
                if details = invalid or found.seasons.Count() > 0 then details = found
                if found.seasons.Count() > 0 then exit for
            else if i = 0 then
                finish("Couldn't load the details. " + response.error)
                return
            end if
            if kind <> "series" then exit for
        end for
        ' TMDB fills in what the provider left blank, when the user has set a key. Its problems don't hide the details.
        details = fsTmdbFill(details, invalid)
        details.notice = ""
        key = fsStr(m.top.settings.tmdbKey)
        if key <> "" then
            found = fsTmdbFind(kind, m.top.title, m.top.year, key, fsTmdbLanguage())
            if found.ok then
                details = fsTmdbFill(details, found.info)
            else
                details.notice = found.error
            end if
        end if
        m.top.details = details
    end if
    finish("")
end sub

sub finish(errorText as String)
    m.top.error = errorText
    m.top.finished = true
end sub

sub addCategory(root as Object, id as String, title as String)
    node = root.CreateChild("ContentNode")
    node.SetFields({ id: id, title: title })
end sub

function itemNodes(items as Object) as Object
    root = CreateObject("roSGNode", "ContentNode")
    for each item in items
        node = root.CreateChild("ContentNode")
        node.SetFields({ title: item.title, HDPosterUrl: item.poster, url: item.url, streamFormat: fsStreamFormat(item.url), ShortDescriptionLine1: fsVodSubtitle(item), ShortDescriptionLine2: fsRatingNumber(item.rating), ReleaseDate: item.year })
        node.AddFields({ itemId: item.id, kind: item.kind, alternates: item.alternates })
    end for
    return root
end function

' The device's language for TMDB: "en_US" -> "en-US".
function fsTmdbLanguage() as String
    locale = CreateObject("roDeviceInfo").GetCurrentLocale()
    if locale = "" then return "en-US"
    return locale.Replace("_", "-")
end function
