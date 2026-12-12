' Tidies the names IPTV providers send: "|US| ESPN ᴴᴰ" becomes "ESPN HD", "EN - The Matrix (1999) [4K]" becomes
' "The Matrix 4K" (year 1999), the group "|UK| SPORTS" becomes "Sports". It only removes things it recognises:
' country and language prefixes, quality tags, years in brackets, provider tags like VIP, decorative symbols and
' superscript letters. Letter case of titles is never changed.
'
' A BrightScript port of src/FadedStreamz.Core/TitleCleaner.cs (and android/core/.../TitleCleaner.kt): keep the
' three in step. All three are tested against samples/title-cleaner-cases.tsv.
'
' fsCleanName(raw) returns { title, quality, year, country, display } (missing values are "").

function fsCleanName(raw as Dynamic) as Object
    original = fsStr(raw)
    result = { title: original, quality: "", year: "", country: "", display: original }
    if original = "" then return result
    tc = fsTitleCleaner()
    if not tc.mightNeedCleaning.IsMatch(original) then return result ' most names: skip the work (Roku is slow)

    s = original
    if tc.nonAscii.IsMatch(s) then s = fsTcDecorations(s, tc)

    ' Bracketed years, quality and provider tags, anywhere.
    out = ""
    rest = s
    while true
        found = tc.bracket.Match(rest)
        if found.Count() = 0 then exit while
        whole = found[0]
        at = Instr(1, rest, whole)
        out = out + Left(rest, at - 1)
        tag = found[1].Trim()
        if tc.year.IsMatch(tag) then
            if result.year = "" then result.year = tag
            out = out + " "
        else
            q = fsTcTagListQuality(tag, tc)
            if q = invalid then
                out = out + whole
            else
                if q <> "" then result.quality = fsTcBest(result.quality, q, tc)
                out = out + " "
            end if
        end if
        rest = Mid(rest, at + Len(whole))
    end while
    s = out + rest

    ' Prefixes, possibly several: "|EN| VIP | The Matrix".
    for i = 1 to 4
        tag = invalid
        found = tc.wrappedPrefix.Match(s)
        if found.Count() > 0 then tag = fsTcPrefixTag(found[1].Trim(), true, tc)
        if tag = invalid then
            found = tc.codePrefix.Match(s)
            if found.Count() = 0 then found = tc.dashPrefix.Match(s)
            if found.Count() > 0 then tag = fsTcPrefixTag(found[1], false, tc)
        end if
        if tag = invalid then exit for
        if tag.kind = "C" and result.country = "" then result.country = tag.value
        if tag.kind = "Q" then result.quality = fsTcBest(result.quality, tag.value, tc)
        s = Mid(s, Len(found[0]) + 1)
    end for

    ' Quality words at the end: "ESPN FHD", "Movie 1080p".
    for i = 1 to 3
        found = tc.lastWord.Match(s)
        if found.Count() = 0 then exit for
        q = tc.qualities[UCase(found[1])]
        if q = invalid then exit for
        result.quality = fsTcBest(result.quality, q, tc)
        s = Left(s, Len(s) - Len(found[0]))
    end for

    s = tc.emptyBrackets.ReplaceAll(s, " ")
    s = tc.repeatedBars.ReplaceAll(s, " | ")
    s = fsTcTrim(tc.spaces.ReplaceAll(s, " "))

    if s = "" then ' nothing but tags: keep what was there
        if result.country <> "" then s = result.country else s = original
        result = { title: s, quality: "", year: "", country: "", display: s }
        return result
    end if
    result.title = s
    result.display = s
    if result.quality <> "" then result.display = s + " " + result.quality
    return result
end function

' Clean names for a list of group names, as an AA keyed by the provider's name. Country prefixes are dropped when
' the groups all come from one country, and kept as "US · Sports" when there are several, so that the US and UK
' sports groups don't merge into one.
function fsCleanGroups(groups as Object) as Object
    tc = fsTitleCleaner()
    cleaned = {}
    cleaned.SetModeCaseSensitive()
    countries = {}
    countries.SetModeCaseSensitive()
    for each g in groups
        if g <> invalid and g <> "" and not cleaned.DoesExist(g) then
            c = fsCleanName(g)
            cleaned[g] = c
            if c.country <> "" then countries[c.country] = true
        end if
    end for

    several = countries.Count() > 1
    result = {}
    result.SetModeCaseSensitive()
    for each g in cleaned
        c = cleaned[g]
        name = fsTcUntangle(c.display, tc)
        if several and c.country <> "" then name = c.country + " " + Chr(183) + " " + name
        result[g] = name
    end for
    return result
end function

' An episode title without the show name and number: "Show - S01E02 - Pilot" -> "Pilot".
function fsCleanEpisodeTitle(raw as Dynamic, number as Integer) as String
    title = fsCleanName(raw).title
    found = fsTitleCleaner().episode.Match(title)
    if found.Count() > 0 and found[3].ToInt() <> 0 then title = found[4].Trim()
    if title = "" then title = "Episode " + number.ToStr()
    return title
end function

' The word lists and patterns, made once per thread. The patterns are the same as on Windows and Android.
function fsTitleCleaner() as Object
    if m.fsTitleCleanerData <> invalid then return m.fsTitleCleanerData

    qualities = {}
    pairs = ["8K", "8K", "4320P", "8K", "4K", "4K", "UHD", "4K", "2160P", "4K", "FHD", "FHD", "1080P", "FHD", "1080I", "FHD", "HD", "HD", "720P", "HD", "SD", "SD", "480P", "SD", "576P", "SD"]
    for i = 0 to pairs.Count() - 1 step 2
        qualities[pairs[i]] = pairs[i + 1]
    end for

    ' Superscript and small-capital letters, and the capital each stands for: ᴴ -> H, ⁴ -> 4, ᶠᵖˢ -> FPS.
    superscripts = {}
    superscripts.SetModeCaseSensitive()
    codes = [&h1D2C, "A", &h1D43, "A", &h1D2E, "B", &h1D47, "B", &h1D9C, "C", &h1D30, "D", &h1D48, "D", &h1D05, "D", &h1D31, "E", &h1D49, "E", &h1DA0, "F", &hA730, "F", &h1D33, "G", &h1D4D, "G", &h1D34, "H", &h02B0, "H", &h029C, "H", &h1D35, "I", &h2071, "I", &h1D36, "J", &h02B2, "J", &h1D37, "K", &h1D4F, "K", &h1D0B, "K", &h1D38, "L", &h02E1, "L", &h1D39, "M", &h1D50, "M", &h1D3A, "N", &h207F, "N", &h1D3C, "O", &h1D52, "O", &h1D3E, "P", &h1D56, "P", &h1D3F, "R", &h02B3, "R", &h02E2, "S", &hA731, "S", &h1D40, "T", &h1D57, "T", &h1D41, "U", &h1D58, "U", &h1D1C, "U", &h2C7D, "V", &h1D42, "W", &h02B7, "W", &h02E3, "X", &h02B8, "Y", &h1DBB, "Z", &h2070, "0", &h2074, "4", &h2075, "5", &h2076, "6", &h2077, "7", &h2078, "8", &h2079, "9", &h207A, "+"]
    for i = 0 to codes.Count() - 1 step 2
        superscripts[Chr(codes[i])] = codes[i + 1]
    end for

    ' codes: country, language and region codes providers put in front of names ("US:", "|FR|", "[AR]").
    ' noise: provider tags that say nothing about the content. Only removed in brackets or as a prefix, in capitals.
    ' keepUpper: words of 4+ capitals that stay in capitals when a SHOUTING group name is tidied.
    ' mightNeedCleaning: anything any step could change (brackets, bars, colons, " - ", symbols, doubled or edge
    ' separators, a quality word at the end). Names without any of these come out as they went in.
    data = {
        codes: fsTcSet("US USA UK GB CA CAN AU AUS NZ IE IN IND PK BD LK NP AF AR ARA ARAB EN ENG FR FRA DE GER ES ESP SP IT ITA PT POR BR BRA NL NED BE CH AT PL POL RO HU CZ SK GR TR TUR RU RUS UA SE SW SWE NO NOR DK DEN FI FIN IL IR IQ SA AE UAE EG MA DZ TN LB SY JO KW QA NG ZA KE GH MX MEX LAT LATAM LATINO CO CL PE VE AL ALB BG HR RS SRB BA MK SI EX-YU EXYU YU PH ID MY TH VN CN JP KR KOR HK TW CARIB AFR ASIA EU INT KU KUR PER SO SOM ET SN CM CI"),
        noise: fsTcSet("VIP PREMIUM BACKUP ALT MULTI MULTISUB MULTI-SUB SUB SUBS DUB DUBBED NEW RAW VOD LIVE HEVC H265 H.265 H264 H.264 X265 X264 HDR HDR10 HQ LQ 50FPS 60FPS FPS NF AMZ DSNP ATVP HMAX"),
        keepUpper: fsTcSet("ESPN CNBC MSNBC HGTV NBCSN BEIN DAZN UEFA FIFA NCAA NASCAR WNBA CBBC TVNZ AFCON CONCACAF LALIGA MOTOGP"),
        qualities: qualities,
        rank: ["SD", "HD", "FHD", "4K", "8K"],
        superscripts: superscripts,
        bars: Chr(&h2502) + Chr(&h2503) + Chr(&h2551) + Chr(&hA6) + Chr(&h2022) + Chr(&hB7) + Chr(&h25CF),
        bracket: CreateObject("roRegex", "[\[\(\{]\s*([^\[\]\(\)\{\}]{1,20}?)\s*[\]\)\}]", ""),
        wrappedPrefix: CreateObject("roRegex", "^\s*[\|\[\(\{]\s*([^\|\[\]\(\)\{\}]{1,12}?)\s*[\|\]\)\}]\s*", ""),
        codePrefix: CreateObject("roRegex", "^\s*([A-Z0-9][A-Z0-9+.]{1,5}(-[A-Z]{2,4})?)\s*[:\|]\s*", ""),
        dashPrefix: CreateObject("roRegex", "^\s*([A-Z0-9][A-Z0-9+.]{1,5}(-[A-Z]{2,4})?)\s+-\s+", ""),
        lastWord: CreateObject("roRegex", "[\s\|\-:]+([A-Za-z0-9.+]+)\s*$", ""),
        year: CreateObject("roRegex", "^(19|20)\d\d$", ""),
        emptyBrackets: CreateObject("roRegex", "[\[\(\{]\s*[\]\)\}]", ""),
        repeatedBars: CreateObject("roRegex", "(\s*\|\s*){2,}", ""),
        spaces: CreateObject("roRegex", "\s+", ""),
        nonAscii: CreateObject("roRegex", "[^\x00-\x7F]", ""),
        episode: CreateObject("roRegex", "^(.+?)[\s._\-:]*S(\d{1,2})[\s._\-]*E(\d{1,3})\b[\s._\-:]*(.*)$", "i"),
        mightNeedCleaning: CreateObject("roRegex", "[\[\(\{\|:]|\s-\s|[^\x00-\x7F]|\s\s|^[\s\-_,/]|[\s\-_,/]$|[\s\-](8K|4320P|4K|UHD|2160P|FHD|1080P|1080I|HD|720P|SD|480P|576P)\s*$", "i")
    }
    m.fsTitleCleanerData = data
    return data
end function

' A case-sensitive set (AA of true) from space-separated words.
function fsTcSet(words as String) as Object
    result = {}
    result.SetModeCaseSensitive()
    for each w in words.Split(" ")
        if w <> "" then result[w] = true
    end for
    return result
end function

' "[4K]", "(VIP)", "[HEVC 4K]": when every word is a tag, the best quality among them ("" if none). Else invalid.
function fsTcTagListQuality(tag as String, tc as Object) as Dynamic
    found = ""
    count = 0
    for each w in tag.Replace("/", " ").Replace(",", " ").Replace("|", " ").Split(" ")
        if w <> "" then
            count = count + 1
            u = UCase(w)
            q = tc.qualities[u]
            if q <> invalid then
                found = fsTcBest(found, q, tc)
            else if not tc.noise.DoesExist(u) then
                return invalid
            end if
        end if
    end for
    if count = 0 then return invalid
    return found
end function

' What a prefix tag is: { kind: "C" (country), "Q" (quality) or "N" (noise), value }, or invalid if it isn't a tag.
function fsTcPrefixTag(tag as String, wrapped as Boolean, tc as Object) as Dynamic
    if tc.codes.DoesExist(tag) then return { kind: "C", value: tag }
    q = tc.qualities[UCase(tag)]
    if q <> invalid then return { kind: "Q", value: q }
    if tc.noise.DoesExist(tag) then return { kind: "N", value: tag }
    ' Between bars any short capitalised tag is a provider's label: "|NF|", "[ARABIC]".
    if wrapped and Len(tag) <= 6 then
        hasLetter = false
        for i = 1 to Len(tag)
            a = Asc(Mid(tag, i, 1))
            if a >= 97 and a <= 122 then return invalid
            if a > 127 or (a >= 65 and a <= 90) then hasLetter = true
        end for
        if hasLetter then return { kind: "N", value: tag }
    end if
    return invalid
end function

function fsTcBest(a as String, b as String, tc as Object) as String
    if a = "" then return b
    if fsTcRank(b, tc) > fsTcRank(a, tc) then return b
    return a
end function

function fsTcRank(quality as String, tc as Object) as Integer
    for i = 0 to tc.rank.Count() - 1
        if tc.rank[i] = quality then return i
    end for
    return -1
end function

' Trims spaces and the separators " |-:_,/" from both ends.
function fsTcTrim(s as String) as String
    chars = " |-:_,/"
    first = 1
    last = Len(s)
    while first <= last and Instr(1, chars, Mid(s, first, 1)) > 0
        first = first + 1
    end while
    while last >= first and Instr(1, chars, Mid(s, last, 1)) > 0
        last = last - 1
    end while
    return Mid(s, first, last - first + 1)
end function

' "SPORTS" -> "Sports", "NFL GAME PASS" -> "NFL Game Pass". Only for plain-ASCII names with no small letters.
function fsTcUntangle(s as String, tc as Object) as String
    hasUpper = false
    for i = 1 to Len(s)
        a = Asc(Mid(s, i, 1))
        if a > 127 or (a >= 97 and a <= 122) then return s
        if a >= 65 and a <= 90 then hasUpper = true
    end for
    if not hasUpper then return s

    out = ""
    word = ""
    for i = 1 to Len(s) + 1
        c = Mid(s, i, 1)
        a = 0
        if c <> "" then a = Asc(c)
        if a >= 65 and a <= 90 then
            word = word + c
        else
            if Len(word) >= 4 and not tc.keepUpper.DoesExist(word) then word = Left(word, 1) + LCase(Mid(word, 2))
            out = out + word + c
            word = ""
        end if
    end for
    return out
end function

' Superscript tags become bracketed words ("ESPN ᴴᴰ" -> "ESPN [HD]"), bar-like symbols become "|", and other
' symbols and emoji become spaces. Letters of every script are kept.
function fsTcDecorations(s as String, tc as Object) as String
    out = ""
    inRun = false
    for i = 1 to Len(s)
        c = Mid(s, i, 1)
        letter = tc.superscripts[c]
        if letter <> invalid then
            if not inRun then out = out + " ["
            out = out + letter
            inRun = true
        else
            if inRun then
                out = out + "] "
                inRun = false
            end if
            if Asc(c) > 127 and Instr(1, tc.bars, c) > 0 then
                out = out + "|"
            else if fsTcIsSymbol(Asc(c)) then
                out = out + " "
            else
                out = out + c
            end if
        end if
    end for
    if inRun then out = out + "]"
    return out
end function

function fsTcIsSymbol(c as Integer) as Boolean
    if c < &h200B then return false
    if c >= &h2190 and c <= &h21FF then return true ' arrows
    if c >= &h2300 and c <= &h23FF then return true ' technical
    if c >= &h2460 and c <= &h27BF then return true ' enclosed letters, boxes, shapes, symbols, dingbats
    if c >= &h2900 and c <= &h297F then return true
    if c >= &h2B00 and c <= &h2BFF then return true ' stars
    if c >= &hD800 and c <= &hDFFF then return true ' emoji as surrogate pairs (the off-device interpreter)
    if c >= &hE000 and c <= &hF8FF then return true ' private use
    if c >= &hFE00 and c <= &hFE0F then return true ' variation selectors
    if c >= &h1F000 and c <= &h1FAFF then return true ' emoji (a Roku gives whole code points)
    return (c >= &h200B and c <= &h200D) or c = &h2060 or c = &hFEFF ' invisible joiners
end function
