' The Flooded Stream look, shared with the Android and Windows apps: true black, layered greys, one blue accent,
' red only for LIVE. (Android: android/app/src/main/java/app/floodedstream/ui/Theme.kt.)
' The same values are written out in the components' XML, which can't call functions.

function fsTheme() as Object
    return {
        bg: "0x000000FF"
        cell: "0x1C1C1EFF"          ' cards, panels
        raised: "0x2C2C2EFF"        ' tiles and controls on cards
        raised2: "0x3A3A3CFF"
        text: "0xFFFFFFFF"
        secondary: "0xEBEBF599"     ' 60 %
        tertiary: "0xEBEBF54D"      ' 30 %
        section: "0x8E8E93FF"       ' section titles
        accent: "0x4C8DFFFF"
        star: "0xFFD60AFF"
        live: "0xFF453AFF"
        glass: "0x2C2C2EF2"
        tabSelected: "0x151517FF"
        logoTile: "0xB8B8BDFF"      ' light tile behind channel logos (most are dark on transparent)
        dark: "0x000000FF"          ' text on a white (focused) card
        darkSecondary: "0x3A3A3CFF"
    }
end function

' Kotlin / Java String.hashCode, so a channel gets the same colour here as in the Android app.
function fsNameHash(s as String) as LongInteger
    h = 0&
    for i = 1 to Len(s)
        h = (h * 31& + Asc(Mid(s, i, 1))) mod 4294967296&
    end for
    if h >= 2147483648& then h = h - 4294967296&
    if h < 0 then h = -h
    return h
end function

function fsNameHue(s as String) as Integer
    return CInt(fsNameHash(s) mod 360&)
end function

' HSV (hue 0..360, saturation and value 0..1) -> "0xRRGGBBFF".
function fsHsv(h as Dynamic, s as Dynamic, v as Dynamic) as String
    c = v * s
    hh = h / 60.0
    x = c * (1 - Abs((hh - Int(hh / 2) * 2) - 1))
    r = 0.0
    g = 0.0
    b = 0.0
    if hh < 1 then
        r = c : g = x
    else if hh < 2 then
        r = x : g = c
    else if hh < 3 then
        g = c : b = x
    else if hh < 4 then
        g = x : b = c
    else if hh < 5 then
        r = x : b = c
    else
        r = c : b = x
    end if
    base = v - c
    return "0x" + fsHex2(r + base) + fsHex2(g + base) + fsHex2(b + base) + "FF"
end function

function fsHex2(f as Dynamic) as String
    n = Int(f * 255 + 0.5)
    if n < 0 then n = 0
    if n > 255 then n = 255
    s = StrI(n, 16)
    if Len(s) < 2 then s = "0" + s
    return UCase(s)
end function

' Guide colours for a channel: [programme on now, other programmes] (as Android's guideColors).
function fsGuideColors(name as String) as Object
    hue = fsNameHue(name)
    return [fsHsv(hue, 0.42, 0.30), fsHsv(hue, 0.36, 0.22)]
end function

' Tile behind a channel's initials while it has no logo (Android's tileColors, first stop).
function fsTileColor(name as String) as String
    return fsHsv(fsNameHue(name), 0.45, 0.42)
end function

' "BBC One HD" -> "BO", "Channel 4" -> "C4".
function fsInitials(name as String) as String
    cleaned = ""
    for i = 1 to Len(name)
        c = Mid(name, i, 1)
        if Instr(1, "|:-_()[]", c) > 0 then c = " "
        cleaned = cleaned + c
    end for
    words = []
    for each w in cleaned.Split(" ")
        u = UCase(w)
        if w <> "" and u <> "HD" and u <> "FHD" and u <> "UHD" and u <> "4K" and u <> "SD" then words.Push(w)
    end for
    if words.Count() = 0 then return UCase(Left(name, 2))
    if words.Count() = 1 then return UCase(Left(words[0], 2))
    return UCase(Left(words[0], 1) + Left(words[1], 1))
end function
