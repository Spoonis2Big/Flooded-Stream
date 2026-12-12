sub init()
    m.backdrop = m.top.FindNode("backdrop")
    m.poster = m.top.FindNode("poster")
    m.title = m.top.FindNode("title")
    m.facts = m.top.FindNode("facts")
    m.plot = m.top.FindNode("plot")
    m.people = m.top.FindNode("people")
    m.status = m.top.FindNode("status")
    m.actions = m.top.FindNode("actions")
    m.seasons = m.top.FindNode("seasons")
    m.episodes = m.top.FindNode("episodes")
    m.hint = m.top.FindNode("hint")
    m.ratingPill = m.top.FindNode("ratingPill")
    m.ratingLabel = m.top.FindNode("rating")
    m.posterTile = m.top.FindNode("posterTile")
    m.episodesTitle = m.top.FindNode("episodesTitle")

    m.actions.ObserveField("itemSelected", "onActionSelected")
    m.seasons.ObserveField("itemFocused", "onSeasonFocused")
    m.seasons.ObserveField("itemSelected", "onSeasonSelected")
    m.episodes.ObserveField("itemSelected", "onEpisodeSelected")
    m.top.ObserveField("focusedChild", "onFocusChanged")

    m.seasonNodes = []
end sub

sub onItemChange()
    item = m.top.item
    if item = invalid then return
    m.isSeries = item.kind = "series"
    m.title.text = item.title
    m.year = item.ReleaseDate
    m.ratingLabel.text = item.ShortDescriptionLine2
    m.ratingPill.visible = m.ratingLabel.text <> ""
    m.facts.translation = [430, 184]
    if m.ratingPill.visible then m.facts.translation = [580, 184]
    setFacts([m.year])
    m.plot.text = ""
    m.people.text = ""
    m.poster.uri = item.HDPosterUrl
    m.posterTile.blendColor = fsTileColor(item.title)
    ' The poster stands in, dimmed, until the backdrop arrives with the details.
    m.backdrop.uri = item.HDPosterUrl
    m.backdrop.opacity = 0.4
    m.episodesTitle.visible = false
    m.actions.visible = false
    m.seasons.visible = false
    m.episodes.visible = false
    m.seasonNodes = []
    m.status.text = "Loading..."
    m.status.visible = true
    m.hint.text = "Back  return to the list"

    m.task = CreateObject("roSGNode", "VodTask")
    m.task.settings = m.top.settings
    m.task.kind = item.kind
    m.task.mode = "details"
    m.task.param = item.itemId
    m.task.title = item.title
    m.task.year = item.ReleaseDate
    if item.kind = "series" and item.alternates <> invalid and item.alternates.Count() > 0 then
        m.task.param = item.itemId + "," + item.alternates.Join(",") ' other versions to try
    end if
    m.task.ObserveField("finished", "onDetailsLoaded")
    m.task.control = "RUN"

    if not m.isSeries then showMovieActions() ' the movie can play before the details arrive
end sub

sub onDetailsLoaded(event as Object)
    task = event.GetRoSGNode()
    if m.task = invalid or not task.IsSameNode(m.task) then return ' an answer for an item no longer shown
    m.task = invalid
    m.status.visible = false
    if task.error <> "" then
        m.status.text = task.error
        m.status.visible = true
        return
    end if

    d = task.details
    m.plot.text = d.plot
    ' TMDB's poster, year and rating, when the provider has none.
    if m.top.item.HDPosterUrl = "" and fsStr(d.poster) <> "" then
        m.poster.uri = d.poster
        if d.backdrop = "" then m.backdrop.uri = d.poster
    end if
    if m.year = "" then m.year = fsStr(d.year)
    if m.ratingLabel.text = "" and fsStr(d.rating) <> "" then
        m.ratingLabel.text = fsRatingNumber(d.rating)
        m.ratingPill.visible = true
        m.facts.translation = [580, 184]
    end if
    if fsStr(d.notice) <> "" then
        m.status.text = d.notice
        m.status.visible = true
    end if
    if d.backdrop <> "" then
        m.backdrop.uri = d.backdrop
        m.backdrop.opacity = 0.9
    end if
    setFacts([m.year, d.duration, d.genre])

    people = []
    if d.director <> "" then people.Push("Director: " + d.director)
    if d.cast <> "" then people.Push("Cast: " + d.cast)
    m.people.text = people.Join("     ")

    if m.isSeries then showSeasons(d.seasons)
end sub

' "2024  ·  2h 11m  ·  Drama, Mystery"
sub setFacts(parts as Object)
    shown = []
    for each part in parts
        if part <> invalid and part <> "" then shown.Push(part)
    end for
    m.facts.text = shown.Join("  " + Chr(183) + "  ")
end sub

sub onFocusChanged()
    if not m.top.HasFocus() then return
    if m.isSeries and m.episodes.visible then
        m.episodes.SetFocus(true)
    else if m.actions.visible then
        m.actions.SetFocus(true)
    end if
end sub

' ---------- movies ----------

sub showMovieActions()
    url = m.top.item.url
    resume = fsResumePosition(url)
    rows = CreateObject("roSGNode", "ContentNode")
    if resume > 0 then
        addButton(rows, "Resume from " + fsDurationText(resume))
        addButton(rows, "Play from the start")
    else
        addButton(rows, "Play")
    end if
    m.actions.content = rows
    m.actions.visible = true
    if m.top.IsInFocusChain() then m.actions.SetFocus(true)
end sub

sub addButton(rows as Object, title as String)
    node = rows.CreateChild("ContentNode")
    node.SetFields({ title: title, ShortDescriptionLine2: "button" })
end sub

sub onActionSelected()
    item = m.top.item
    movie = CreateObject("roSGNode", "ContentNode")
    movie.SetFields({ title: item.title, url: item.url, streamFormat: item.streamFormat, HDPosterUrl: item.HDPosterUrl })
    if item.alternates <> invalid then movie.AddFields({ alternates: item.alternates }) ' other versions, tried if this one fails
    list = CreateObject("roSGNode", "ContentNode")
    list.AppendChild(movie)
    m.top.playRequest = { list: list, index: 0, fromStart: m.actions.itemSelected = 1 }
end sub

' ---------- series ----------

sub showSeasons(seasons as Object)
    if seasons.Count() = 0 then
        m.status.text = "No episodes found."
        m.status.visible = true
        return
    end if
    resume = fsLoadResumePoints()
    rows = CreateObject("roSGNode", "ContentNode")
    m.seasonNodes = []
    for each season in seasons
        rows.CreateChild("ContentNode").title = season.name + "  (" + season.episodes.Count().ToStr() + ")"
        list = CreateObject("roSGNode", "ContentNode")
        for each e in season.episodes
            node = list.CreateChild("ContentNode")
            node.SetFields({ title: e.title, url: e.url, streamFormat: fsStreamFormat(e.url), HDPosterUrl: e.image, Description: e.plot })
            node.AddFields({ label: fsEpisodeLabel(e.season, e.number), duration: e.duration, resume: 0 })
        end for
        m.seasonNodes.Push(list)
    end for
    m.seasons.content = rows
    m.seasons.visible = true
    m.episodesTitle.visible = true
    m.episodes.visible = true
    applyResume(resume)
    showSeason(0)
    m.hint.text = "OK  play (resumes where you left off)       Left  seasons       Back  return to the list"
    if m.top.IsInFocusChain() then m.episodes.SetFocus(true)
end sub

sub applyResume(resume as Object)
    for each list in m.seasonNodes
        for each node in list.GetChildren(-1, 0)
            point = resume[node.url]
            position = 0
            if type(point) = "roAssociativeArray" then position = fsToInt(fsStr(point["position"]))
            node.resume = position
        end for
    end for
end sub

sub showSeason(index as Integer)
    if index < 0 or index >= m.seasonNodes.Count() then return
    m.episodes.content = m.seasonNodes[index]
end sub

sub onSeasonFocused()
    showSeason(m.seasons.itemFocused)
end sub

sub onSeasonSelected()
    m.episodes.SetFocus(true)
end sub

sub onEpisodeSelected()
    m.top.playRequest = { list: m.episodes.content, index: m.episodes.itemSelected, fromStart: false }
end sub

' ---------- called by the scene ----------

function refresh(params as Object) as Boolean
    if m.top.item = invalid then return false
    if m.isSeries then
        applyResume(fsLoadResumePoints())
        ' Show the episode that was playing (it may have moved on to the next one).
        if params <> invalid and params.list <> invalid and m.episodes.content <> invalid and params.list.IsSameNode(m.episodes.content) then
            m.episodes.jumpToItem = params.index
        end if
    else
        showMovieActions()
    end if
    return true
end function

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if m.episodes.HasFocus() and key = "left" then
        m.seasons.SetFocus(true)
        return true
    else if m.seasons.HasFocus() and key = "right" then
        m.episodes.SetFocus(true)
        return true
    end if
    return false
end function
