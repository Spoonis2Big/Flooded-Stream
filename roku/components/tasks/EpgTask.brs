sub init()
    m.top.functionName = "work"
end sub

sub work()
    account = fsSettingsAccount(m.top.settings)
    if account = invalid then return

    port = CreateObject("roMessagePort")
    m.top.ObserveField("request", port)

    queue = []      ' info nodes waiting, newest last
    active = {}     ' transfer id -> { xfer, info, started }
    maxActive = 4
    maxQueue = 150
    timeoutMs = 20000
    clock = CreateObject("roTimespan")

    while true
        msg = Wait(1000, port)
        msgType = type(msg)

        if msgType = "roSGNodeEvent" and msg.GetField() = "request" then
            for each info in msg.GetData()
                if info <> invalid and info.epgState = "" and info.streamId <> "" then
                    info.epgState = "queued"
                    queue.Push(info)
                end if
            end for
            ' Forget the oldest requests when the user has scrolled far past them.
            while queue.Count() > maxQueue
                old = queue.Shift()
                old.epgState = ""
            end while

        else if msgType = "roUrlEvent" then
            key = msg.GetSourceIdentity().ToStr()
            job = active[key]
            if job <> invalid then
                active.Delete(key)
                if msg.GetResponseCode() = 200 then
                    job.info.programmes = fsParseShortEpg(ParseJson(msg.GetString()))
                    job.info.epgState = "done"
                else
                    job.info.epgState = "failed"
                end if
            end if
        end if

        ' Give up on downloads that hang.
        now = clock.TotalMilliseconds()
        for each key in active.Keys()
            job = active[key]
            if now - job.started > timeoutMs then
                job.xfer.AsyncCancel()
                job.info.epgState = "failed"
                active.Delete(key)
            end if
        end for

        ' Start more downloads, newest request first (what is on screen now).
        while active.Count() < maxActive and queue.Count() > 0
            info = queue.Pop()
            xfer = CreateObject("roUrlTransfer")
            xfer.SetMessagePort(port)
            xfer.SetUrl(fsXtreamEpgUrl(account, info.streamId, 12))
            xfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
            xfer.InitClientCertificates()
            xfer.EnableEncodings(true)
            xfer.AddHeader("User-Agent", "FloodedStream-Roku/0.3")
            if xfer.AsyncGetToString() then
                info.epgState = "loading"
                active[xfer.GetIdentity().ToStr()] = { xfer: xfer, info: info, started: clock.TotalMilliseconds() }
            else
                info.epgState = "failed"
            end if
        end while
    end while
end sub
