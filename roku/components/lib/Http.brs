' HTTP GET for Task threads (roUrlTransfer isn't allowed on the render thread).
' Returns { ok, code, body, error }.
function fsHttpGet(url as String, timeoutMs = 30000 as Integer, headers = invalid as Dynamic) as Object
    port = CreateObject("roMessagePort")
    xfer = fsHttpTransfer(url, port, headers)

    if not xfer.AsyncGetToString() then return { ok: false, code: 0, body: "", error: "Could not start the download." }

    msg = Wait(timeoutMs, port)
    if type(msg) <> "roUrlEvent" then
        xfer.AsyncCancel()
        return { ok: false, code: 0, body: "", error: "The server took too long to answer." }
    end if
    return fsHttpResult(msg)
end function

' Several GETs at once (faster than one after another: most of the wait is the server). Returns one
' { ok, code, body, error } per URL, in the same order. timeoutMs is for all of them together.
function fsHttpGetAll(urls as Object, timeoutMs = 60000 as Integer) as Object
    port = CreateObject("roMessagePort")
    results = []
    pending = {}
    xfers = []
    for i = 0 to urls.Count() - 1
        xfer = fsHttpTransfer(urls[i], port, invalid)
        xfers.Push(xfer)
        if xfer.AsyncGetToString() then
            results.Push(invalid)
            pending[xfer.GetIdentity().ToStr()] = i
        else
            results.Push({ ok: false, code: 0, body: "", error: "Could not start the download." })
        end if
    end for

    clock = CreateObject("roTimespan")
    while pending.Count() > 0
        remaining = timeoutMs - clock.TotalMilliseconds()
        if remaining <= 0 then exit while
        msg = Wait(remaining, port)
        if type(msg) = "roUrlEvent" then
            key = msg.GetSourceIdentity().ToStr()
            if pending.DoesExist(key) then
                results[pending[key]] = fsHttpResult(msg)
                pending.Delete(key)
            end if
        end if
    end while

    for each key in pending
        i = pending[key]
        xfers[i].AsyncCancel()
        results[i] = { ok: false, code: 0, body: "", error: "The server took too long to answer." }
    end for
    return results
end function

function fsHttpTransfer(url as String, port as Object, headers as Dynamic) as Object
    xfer = CreateObject("roUrlTransfer")
    xfer.SetMessagePort(port)
    xfer.SetUrl(url)
    xfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
    xfer.InitClientCertificates()
    xfer.EnableEncodings(true) ' accept gzip-compressed responses
    xfer.RetainBodyOnError(true)
    xfer.AddHeader("User-Agent", "FloodedStream-Roku/0.3")
    if headers <> invalid then
        for each name in headers
            xfer.AddHeader(name, headers[name])
        end for
    end if
    return xfer
end function

function fsHttpResult(msg as Object) as Object
    code = msg.GetResponseCode()
    if code >= 200 and code < 300 then return { ok: true, code: code, body: msg.GetString(), error: "" }
    if code > 0 then return { ok: false, code: code, body: msg.GetString(), error: "The server answered HTTP " + code.ToStr() + "." }
    return { ok: false, code: code, body: "", error: "Could not connect: " + msg.GetFailureReason() }
end function

' Downloads and parses JSON. Returns { ok, json, error }.
function fsHttpGetJson(url as String, timeoutMs = 60000 as Integer) as Object
    return fsHttpJson(fsHttpGet(url, timeoutMs))
end function

' { ok, json, error } from a { ok, body, error } response.
function fsHttpJson(response as Object) as Object
    if not response.ok then return { ok: false, json: invalid, error: response.error }
    json = ParseJson(response.body)
    if json = invalid then return { ok: false, json: invalid, error: "The server's answer wasn't valid JSON." }
    return { ok: true, json: json, error: "" }
end function
