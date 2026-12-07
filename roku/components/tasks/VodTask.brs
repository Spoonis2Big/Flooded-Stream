' Item nodes: title, HDPosterUrl, url (movies), streamFormat, ShortDescriptionLine1 (year | rating),
' ShortDescriptionLine2 (the rating alone, "7.5"), ReleaseDate (the year),
' plus itemId and kind.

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
        for each c in fsXtreamCategories(response.json)
            addCategory(root, c.id, c.name)
        end for
        m.top.content = root

    else if mode = "items" or mode = "search" then
        url = fsXtreamApiUrl(account, actions.items)
        if mode = "items" and param <> "recent" then url = url + "&category_id=" + fsUrlEncode(param)
        response = fsHttpGetJson(url, 120000)
        if not response.ok then
            finish("Couldn't load the list. " + response.error)
            return
        end if
        items = fsXtreamVodItems(response.json, kind, account)
        if mode = "search" then
            items = fsVodSearch(items, param, 200)
        else if param = "recent" then
            items = fsVodRecent(items, 60)
        end if
        m.top.content = itemNodes(items)

    else if mode = "details" then
        response = fsHttpGetJson(fsXtreamApiUrl(account, actions.info, "&" + actions.idParam + "=" + fsUrlEncode(param)))
        if not response.ok then
            finish("Couldn't load the details. " + response.error)
            return
        end if
        if kind = "series" then
            m.top.details = fsXtreamSeriesDetails(response.json, account)
        else
            m.top.details = fsXtreamMovieDetails(response.json)
        end if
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
        node.AddFields({ itemId: item.id, kind: item.kind })
    end for
    return root
end function
