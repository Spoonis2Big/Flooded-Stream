' Render-thread side of the guide data: asks the EpgTask (m.global.epgTask) for the channels on screen.

' Requests guide data for the channels in list from index first to last (clipped), skipping ones that are
' loaded and still current. Failed loads aren't retried until the channels are loaded again.
sub fsRequestEpg(list as Dynamic, first as Integer, last as Integer)
    task = m.global.epgTask
    if task = invalid or list = invalid then return
    count = list.GetChildCount()
    if first < 0 then first = 0
    if last > count - 1 then last = count - 1
    if last < first then return

    now = fsNow()
    wanted = []
    for each channel in list.GetChildren(last - first + 1, first)
        info = channel.info
        if info <> invalid and info.streamId <> "" then
            state = info.epgState
            if state = "done" and fsEpgStale(info.programmes, now) then
                info.epgState = ""
                state = ""
            end if
            if state = "" then wanted.Push(info)
        end if
    end for
    ' The task serves the newest first: push the nearest channels last.
    if wanted.Count() > 0 then task.request = fsReversed(wanted)
end sub

function fsReversed(items as Object) as Object
    result = []
    for i = items.Count() - 1 to 0 step -1
        result.Push(items[i])
    end for
    return result
end function
