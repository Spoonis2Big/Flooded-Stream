' Sections, in tab order.
function sectionNames() as Object
    return ["Live TV", "TV Guide", "Movies", "Series", "Search", "Settings"]
end function

sub init()
    m.live = m.top.FindNode("live")
    m.guide = m.top.FindNode("guide")
    m.movies = m.top.FindNode("movies")
    m.series = m.top.FindNode("series")
    m.search = m.top.FindNode("search")
    m.setup = m.top.FindNode("setup")
    m.tabs = m.top.FindNode("tabs")
    m.details = m.top.FindNode("details")
    m.player = m.top.FindNode("player")
    m.banner = m.top.FindNode("banner")
    m.busy = m.top.FindNode("busy")
    m.toast = m.top.FindNode("toast")
    m.screens = [m.live, m.guide, m.movies, m.series, m.search, m.setup]

    m.top.FindNode("spinner").poster.uri = "pkg:/images/spinner.png"
    m.top.FindNode("bannerTimer").ObserveField("fire", "hideBanner")
    m.top.FindNode("toastTimer").ObserveField("fire", "hideToast")
    m.top.FindNode("retryTimer").ObserveField("fire", "retryLive")
    clockTimer = m.top.FindNode("clockTimer")
    clockTimer.ObserveField("fire", "onClock")
    clockTimer.control = "start"

    m.tabs.ObserveField("selected", "onTabChange")
    m.tabs.ObserveField("enter", "focusSection")
    m.live.ObserveField("playRequest", "onLivePlayRequest")
    m.live.ObserveField("message", "onScreenMessage")
    m.guide.ObserveField("playRequest", "onGuidePlayRequest")
    m.movies.ObserveField("openItem", "onOpenItem")
    m.series.ObserveField("openItem", "onOpenItem")
    m.search.ObserveField("openItem", "onOpenItem")
    m.search.ObserveField("playRequest", "onSearchPlayRequest")
    m.details.ObserveField("playRequest", "onVodPlayRequest")
    m.setup.ObserveField("done", "onSetupDone")
    m.player.ObserveField("state", "onPlayerState")
    m.player.ObserveField("position", "onPlayerPosition")

    m.play = invalid      ' { mode: "live" | "vod", list, index, origin }
    m.previous = invalid  ' the live channel before this one: { list, index }
    m.retries = 0
    m.lastSaved = 0

    m.settings = fsLoadSettings()
    m.tabs.tabs = sectionNames()
    m.setup.settings = m.settings
    m.details.settings = m.settings

    if fsSettingsProblem(m.settings) = "" then
        showSection(0)
        loadSource()
    else
        showSection(m.screens.Count() - 1)
        focusSection()
    end if
end sub

sub onClock()
    m.global.clock = fsNow()
end sub

' ---------- sections ----------

sub showSection(index as Integer)
    if m.tabs.selected <> index then m.tabs.selected = index ' calls back into onTabChange
    for i = 0 to m.screens.Count() - 1
        m.screens[i].visible = i = index
    end for
    if index = 1 then
        category = m.live.currentCategory
        if category = invalid or category.GetChildCount() = 0 then category = m.live.callFunc("categoryNamed", { title: "" })
        if category <> invalid and (m.guide.content = invalid or not m.guide.content.IsSameNode(category)) then m.guide.content = category
    end if
end sub

sub onTabChange()
    showSection(m.tabs.selected)
end sub

sub focusSection()
    m.screens[m.tabs.selected].SetFocus(true)
end sub

sub focusTabs()
    m.tabs.SetFocus(true)
end sub

' ---------- loading ----------

sub loadSource()
    showBusy("Loading channels...")
    stopLoader()
    m.loader = CreateObject("roSGNode", "LoadSourceTask")
    m.loader.settings = m.settings
    m.loader.favorites = fsLoadFavorites().Keys()
    m.loader.ObserveField("finished", "onLoaded")
    m.loader.ObserveField("refreshed", "onRefreshed")
    m.loader.ObserveField("refreshError", "onRefreshError")
    m.loader.control = "RUN"
end sub

' A load started for other settings must not deliver its channels later.
sub stopLoader()
    if m.loader = invalid then return
    m.loader.UnobserveField("finished")
    m.loader.UnobserveField("refreshed")
    m.loader.UnobserveField("refreshError")
    m.loader.control = "stop"
    m.loader = invalid
end sub

sub onLoaded()
    loader = m.loader
    hideBusy()
    if loader.error <> "" then
        stopLoader()
        m.setup.message = loader.error
        showSection(m.screens.Count() - 1)
        focusSection()
        return
    end if
    ' A list from the cache: keep the task, which is downloading the fresh one.
    if not loader.fromCache then stopLoader()

    m.setup.message = ""
    m.live.content = loader.content
    m.search.settings = m.settings
    m.search.channels = m.live.callFunc("categoryNamed", { title: "" })
    m.movies.settings = m.settings
    m.series.settings = m.settings
    m.details.settings = m.settings
    startEpg()
    showSection(0)
    focusSection()
    showToast(loader.summary)

    if m.settings.autoplay <> "no" then playLastChannel()
end sub

' The fresh list, after the saved one was shown: swapped in quietly, keeping the category being looked at. What is
' playing keeps playing (it holds its own list).
sub onRefreshed()
    content = m.loader.refreshed
    stopLoader()
    if content = invalid then return
    category = ""
    if m.live.currentCategory <> invalid then category = m.live.currentCategory.title
    channels = m.live.FindNode("channels")
    channelsFocused = channels.HasFocus()
    m.live.content = content
    m.search.channels = m.live.callFunc("categoryNamed", { title: "" })
    if category <> "" then
        list = m.live.callFunc("categoryNamed", { title: category })
        if list <> invalid and list.title = category then m.live.callFunc("reveal", { list: list, index: -1 })
    end if
    if channelsFocused then channels.SetFocus(true)
end sub

' The saved list stays when the fresh one can't be loaded.
sub onRefreshError()
    message = m.loader.refreshError
    stopLoader()
    showToast("Couldn't update the channel list. " + message)
end sub

sub startEpg()
    old = m.global.epgTask
    if old <> invalid then old.control = "stop"
    m.global.epgTask = invalid
    if fsSettingsAccount(m.settings) = invalid then return ' guide data needs an Xtream account
    task = CreateObject("roSGNode", "EpgTask")
    task.settings = m.settings
    task.control = "RUN"
    m.global.epgTask = task
end sub

sub playLastChannel()
    last = fsLoadLastChannel()
    if last = invalid then return
    list = m.live.callFunc("categoryNamed", { title: last.category })
    if list = invalid then return
    for i = 0 to list.GetChildCount() - 1
        if fsIsVersionOf(list.GetChild(i), last.url) then
            m.live.callFunc("reveal", { list: list, index: i })
            playLive(list, i, "live")
            return
        end if
    end for
end sub

sub onSetupDone()
    done = m.setup.done
    m.settings = done.settings
    fsSaveSettings(m.settings)
    m.details.settings = m.settings ' the TMDB key is used without reloading
    if done.reload then loadSource()
end sub

' ---------- movies and series ----------

sub onOpenItem(event as Object)
    m.details.item = event.GetData()
    m.details.visible = true
    m.tabs.visible = false
    m.screens[m.tabs.selected].visible = false
    m.details.SetFocus(true)
end sub

sub closeDetails()
    m.details.visible = false
    m.tabs.visible = true
    showSection(m.tabs.selected)
    focusSection()
end sub

' ---------- playback ----------

sub onLivePlayRequest()
    request = m.live.playRequest
    playLive(request.list, request.index, "live")
end sub

sub onGuidePlayRequest()
    request = m.guide.playRequest
    playLive(request.list, request.index, "guide")
end sub

sub onSearchPlayRequest()
    request = m.search.playRequest
    playLive(request.list, request.index, "search")
end sub

sub onVodPlayRequest()
    request = m.details.playRequest
    playVod(request.list, request.index, request.fromStart = true)
end sub

sub playLive(list as Object, index as Integer, origin as String)
    count = list.GetChildCount()
    if count = 0 then return
    index = (index + count) mod count ' channel up/down wraps around
    if m.play <> invalid and m.play.mode = "live" and not (m.play.list.IsSameNode(list) and m.play.index = index) then
        m.previous = { list: m.play.list, index: m.play.index }
    end if
    if m.play <> invalid and m.play.mode = "live" then origin = m.play.origin
    m.play = { mode: "live", list: list, index: index, origin: origin, version: 0, played: false }
    m.retries = 0

    channel = list.GetChild(index)
    m.global.playingUrl = channel.url
    fsSaveLastChannel(channel.url, list.title)
    startVersion(channel)

    m.banner.status = ""
    m.banner.channel = channel
    showBanner()
    if channel.info <> invalid then
        task = m.global.epgTask
        if task <> invalid and channel.info.epgState = "" then task.request = [channel.info]
    end if
end sub

sub playVod(list as Object, index as Integer, fromStart as Boolean)
    if index < 0 or index >= list.GetChildCount() then return
    m.play = { mode: "vod", list: list, index: index, origin: "details", version: 0, played: false }
    item = list.GetChild(index)
    start = 0
    if not fromStart then start = fsResumePosition(item.url)
    item.PlayStart = start
    m.lastSaved = start
    m.banner.visible = false
    startVersion(item)
    if start > 0 then showToast("Resuming from " + fsDurationText(start))
end sub

' Plays version m.play.version of a channel, movie or episode: 0 is its own url, then its alternates.
sub startVersion(content as Object)
    version = m.play.version
    if version > 0 then
        content = content.Clone(false)
        content.url = content.alternates[version - 1]
        content.streamFormat = fsStreamFormat(content.url)
    end if
    startVideo(content)
end sub

' After a failure: the next version that hasn't been tried, when this one never played. False if there is none.
function tryNextVersion() as Boolean
    if m.play.played then return false
    item = m.play.list.GetChild(m.play.index)
    if item = invalid or item.alternates = invalid or m.play.version >= item.alternates.Count() then return false
    m.play.version = m.play.version + 1
    m.retries = 0
    left = item.alternates.Count() - m.play.version
    showToast("That version didn't play. Trying another (" + left.ToStr() + " more after this)...")
    startVersion(item)
    return true
end function

function fsIsVersionOf(node as Object, url as String) as Boolean
    if node.url = url then return true
    if node.alternates <> invalid then
        for each u in node.alternates
            if u = url then return true
        end for
    end if
    return false
end function

sub startVideo(content as Object)
    m.player.control = "stop"
    m.player.content = content
    m.player.visible = true
    m.player.SetFocus(true)
    m.player.control = "play"
end sub

sub closePlayer()
    if m.play = invalid then return
    play = m.play
    if play.mode = "vod" then saveVodPosition()
    m.player.control = "stop"
    m.player.visible = false
    m.banner.visible = false
    m.top.FindNode("retryTimer").control = "stop"
    m.play = invalid

    if play.origin = "details" then
        m.details.callFunc("refresh", { list: play.list, index: play.index })
        m.details.SetFocus(true)
    else if play.origin = "guide" then
        showSection(1)
        focusSection()
    else if play.origin = "search" then
        showSection(4)
        m.search.callFunc("reveal", { list: play.list, index: play.index })
    else
        showSection(0)
        ' The list may be gone: the channels were loaded again while this one played.
        if not m.live.callFunc("reveal", { list: play.list, index: play.index }) then focusSection()
    end if
end sub

sub saveVodPosition()
    position = Int(m.player.position)
    duration = Int(m.player.duration)
    item = m.play.list.GetChild(m.play.index)
    if item <> invalid and position > 0 then fsSaveResumePosition(item.url, position, duration)
end sub

sub onPlayerPosition()
    if m.play = invalid or m.play.mode <> "vod" then return
    position = Int(m.player.position)
    if Abs(position - m.lastSaved) >= 30 then
        m.lastSaved = position
        saveVodPosition()
    end if
end sub

sub onPlayerState()
    if m.play = invalid then return
    state = m.player.state

    if state = "playing" then
        m.retries = 0
        m.play.played = true
        if m.play.mode = "live" and m.banner.status <> "" then m.banner.status = ""
        return
    end if

    if (state = "error" or state = "finished" and m.play.mode = "live") and tryNextVersion() then
        return
    end if

    if m.play.mode = "live" and (state = "error" or state = "finished") then
        ' Live streams drop now and then: try again a few times before giving up.
        if m.retries < 3 then
            m.retries = m.retries + 1
            m.banner.status = "Connection lost. Reconnecting... (" + m.retries.ToStr() + " of 3)"
            showBanner()
            m.top.FindNode("retryTimer").control = "start"
        else
            message = "Couldn't play " + m.play.list.GetChild(m.play.index).title + "."
            if m.player.errorMsg <> "" then message = message + " (" + m.player.errorMsg + ")"
            closePlayer()
            showToast(message)
        end if
    else if m.play.mode = "vod" and state = "finished" then
        item = m.play.list.GetChild(m.play.index)
        fsSaveResumePosition(item.url, 0, 0) ' watched: start from the beginning next time
        if m.play.index + 1 < m.play.list.GetChildCount() then
            showToast("Next: " + m.play.list.GetChild(m.play.index + 1).title)
            playVod(m.play.list, m.play.index + 1, true)
        else
            m.play.mode = "done" ' nothing left to save
            closePlayer()
        end if
    else if m.play.mode = "vod" and state = "error" then
        message = "Couldn't play this."
        if m.player.errorMsg <> "" then message = message + " (" + m.player.errorMsg + ")"
        m.play.mode = "done"
        closePlayer()
        showToast(message)
    end if
end sub

sub retryLive()
    if m.play = invalid or m.play.mode <> "live" then return
    startVersion(m.play.list.GetChild(m.play.index))
end sub

' ---------- overlays ----------

sub showBanner()
    m.banner.visible = true
    m.top.FindNode("bannerTimer").control = "start"
end sub

sub hideBanner()
    m.banner.visible = false
end sub

sub showBusy(text as String)
    m.top.FindNode("busyText").text = text
    m.busy.visible = true
    m.top.FindNode("spinner").control = "start"
end sub

sub hideBusy()
    m.busy.visible = false
    m.top.FindNode("spinner").control = "stop"
end sub

sub showToast(text as String)
    if text = "" then return
    m.top.FindNode("toastText").text = text
    m.toast.visible = true
    m.top.FindNode("toastTimer").control = "start"
end sub

sub hideToast()
    m.toast.visible = false
end sub

sub onScreenMessage(event as Object)
    showToast(event.GetData())
end sub

' Keys the focused screen didn't use bubble up to here.
function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false

    if m.player.visible then
        if key = "back" then
            closePlayer()
            return true
        end if
        if m.play <> invalid and m.play.mode = "live" then
            if key = "up" or key = "channelup" then
                playLive(m.play.list, m.play.index - 1, m.play.origin)
                return true
            else if key = "down" or key = "channeldown" then
                playLive(m.play.list, m.play.index + 1, m.play.origin)
                return true
            else if key = "options" or key = "info" then
                if m.banner.visible then
                    hideBanner()
                else
                    showBanner()
                end if
                return true
            else if key = "replay" and m.previous <> invalid then
                playLive(m.previous.list, m.previous.index, m.play.origin)
                return true
            end if
        end if
        return false
    end if

    if m.details.visible then
        if key = "back" then
            closeDetails()
            return true
        end if
        return false
    end if

    ' In a section: Back or ▲ (from the top of a list) goes up to the tabs; Back from the tabs leaves the app.
    if not m.tabs.IsInFocusChain() and (key = "back" or key = "up") then
        focusTabs()
        return true
    end if
    return false
end function
