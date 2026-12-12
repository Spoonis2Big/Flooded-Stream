' HTTP GET for Task threads (roUrlTransfer isn't allowed on the render thread).
' Returns { ok, code, body, error }.
function fsHttpGet(url as String, timeoutMs = 30000 as Integer, headers = invalid as Dynamic) as Object
    port = CreateObject("roMessagePort")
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

    if not xfer.AsyncGetToString() then return { ok: false, code: 0, body: "", error: "Could not start the download." }

    msg = Wait(timeoutMs, port)
    if type(msg) <> "roUrlEvent" then
        xfer.AsyncCancel()
        return { ok: false, code: 0, body: "", error: "The server took too long to answer." }
    end if

    code = msg.GetResponseCode()
    if code >= 200 and code < 300 then return { ok: true, code: code, body: msg.GetString(), error: "" }
    if code > 0 then return { ok: false, code: code, body: msg.GetString(), error: "The server answered HTTP " + code.ToStr() + "." }
    return { ok: false, code: code, body: "", error: "Could not connect: " + msg.GetFailureReason() }
end function

' Downloads and parses JSON. Returns { ok, json, error }.
function fsHttpGetJson(url as String, timeoutMs = 60000 as Integer) as Object
    response = fsHttpGet(url, timeoutMs)
    if not response.ok then return { ok: false, json: invalid, error: response.error }
    json = ParseJson(response.body)
    if json = invalid then return { ok: false, json: invalid, error: "The server's answer wasn't valid JSON." }
    return { ok: true, json: json, error: "" }
end function
