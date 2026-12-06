' Small helpers shared by the parsers, the loader task and the screens.
' Everything here is plain BrightScript, so it also runs off-device in the tests (npm test).

' A value from parsed JSON as a trimmed string. Xtream panels send numbers as strings, strings as
' numbers and "" or null for missing values, so every read goes through this.
function fsStr(value as Dynamic) as String
    if value = invalid then return ""
    if GetInterface(value, "ifString") <> invalid then return value.Trim()
    t = type(value)
    if t = "Integer" or t = "roInteger" or t = "LongInteger" or t = "roLongInteger" then return value.ToStr()
    if t = "Float" or t = "roFloat" or t = "Double" or t = "roDouble" then return Str(value).Trim()
    return ""
end function

' The first of the given keys that holds a non-empty value, or "".
function fsFirst(aa as Dynamic, keys as Object) as String
    if type(aa) <> "roAssociativeArray" then return ""
    for each key in keys
        s = fsStr(aa[key])
        if s <> "" then return s
    end for
    return ""
end function

function fsToInt(s as String) as Integer
    if s = "" then return 0
    return s.ToInt()
end function

' Current time, Unix seconds (UTC).
function fsNow() as Integer
    return CreateObject("roDateTime").AsSeconds()
end function

function fsStartsWith(s as String, prefix as String) as Boolean
    return LCase(Left(s, Len(prefix))) = LCase(prefix)
end function

function fsEndsWith(s as String, suffix as String) as Boolean
    return LCase(Right(s, Len(suffix))) = LCase(suffix)
end function

function fsIsHttpUrl(s as String) as Boolean
    return fsStartsWith(s, "http://") or fsStartsWith(s, "https://")
end function

' s if it is an http(s) URL, otherwise "" (logos and posters are often junk like "null" or a bare file name).
function fsUrlOrEmpty(s as String) as String
    if fsIsHttpUrl(s) then return s
    return ""
end function

' The URL without its query string or fragment.
function fsStripQuery(url as String) as String
    q = Instr(1, url, "?")
    if q > 0 then url = Left(url, q - 1)
    h = Instr(1, url, "#")
    if h > 0 then url = Left(url, h - 1)
    return url
end function

' The path part of an absolute URL ("/live/user/pass/1.ts"), without query string. "" if there is none.
function fsUrlPath(url as String) as String
    url = fsStripQuery(url)
    scheme = Instr(1, url, "://")
    if scheme = 0 then return ""
    slash = Instr(scheme + 3, url, "/")
    if slash = 0 then return ""
    return Mid(url, slash)
end function

' Percent-encodes a value for a query string or path segment (RFC 3986 unreserved characters are kept).
function fsUrlEncode(s as String) as String
    bytes = CreateObject("roByteArray")
    bytes.FromAsciiString(s) ' despite its name this stores the string as UTF-8
    out = ""
    for i = 0 to bytes.Count() - 1
        b = bytes[i]
        if (b >= 48 and b <= 57) or (b >= 65 and b <= 90) or (b >= 97 and b <= 122) or b = 45 or b = 46 or b = 95 or b = 126 then
            out = out + Chr(b)
        else
            hex = "0123456789ABCDEF"
            out = out + "%" + Mid(hex, (b \ 16) + 1, 1) + Mid(hex, (b mod 16) + 1, 1)
        end if
    end for
    return out
end function

' Decodes %XX escapes and "+" (as a space) in a query-string value.
function fsUrlDecode(s as String) as String
    s = s.Replace("+", " ")
    if Instr(1, s, "%") = 0 then return s
    bytes = CreateObject("roByteArray")
    i = 1
    n = Len(s)
    while i <= n
        c = Mid(s, i, 1)
        if c = "%" and i + 2 <= n then
            hexPair = Mid(s, i + 1, 2)
            if fsIsHex(hexPair) then
                bytes.Push(Val(hexPair, 16))
                i = i + 3
            else
                bytes.Push(37)
                i = i + 1
            end if
        else
            chunk = CreateObject("roByteArray")
            chunk.FromAsciiString(c)
            bytes.Append(chunk)
            i = i + 1
        end if
    end while
    return bytes.ToAsciiString()
end function

function fsIsHex(s as String) as Boolean
    if Len(s) = 0 then return false
    for i = 1 to Len(s)
        if Instr(1, "0123456789abcdefABCDEF", Mid(s, i, 1)) = 0 then return false
    end for
    return true
end function

' The Roku Video node needs to know the stream type. Most IPTV live streams are HLS.
function fsStreamFormat(url as String) as String
    path = LCase(fsStripQuery(url))
    if fsEndsWith(path, ".m3u8") then return "hls"
    if fsEndsWith(path, ".mpd") then return "dash"
    if fsEndsWith(path, ".mp4") or fsEndsWith(path, ".m4v") or fsEndsWith(path, ".mov") then return "mp4"
    if fsEndsWith(path, ".mkv") then return "mkv"
    if fsEndsWith(path, ".ism") or Instr(1, path, ".ism/") > 0 then return "ism"
    return "hls"
end function

' Roku can't play the continuous MPEG-TS streams Xtream panels send by default (.../live/user/pass/123.ts),
' but the same panels serve every live channel as HLS at the same path ending in .m3u8.
function fsPreferHls(url as String) as String
    path = fsUrlPath(url)
    if Instr(1, LCase(path), "/live/") = 0 then return url
    q = Instr(1, url, "?")
    base = url
    query = ""
    if q > 0 then
        base = Left(url, q - 1)
        query = Mid(url, q)
    end if
    if fsEndsWith(base, ".ts") then return Left(base, Len(base) - 3) + ".m3u8" + query
    return url
end function
