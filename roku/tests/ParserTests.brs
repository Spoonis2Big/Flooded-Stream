' Off-device tests for the shared BrightScript code (playlist parsing, Xtream URLs and responses).
' Run with "npm test": it runs this file in the brs interpreter together with components/lib.

sub Main()
    m.failures = 0
    m.passes = 0

    testM3uBasics()
    testM3uQuotedCommaAndGroups()
    testClassifyAndHls()
    testUrlEncoding()
    testXtreamAccountUrls()
    testXtreamTryParse()
    testXtreamLogin()
    testXtreamLiveChannels()
    testEpgParsing()
    testEpgLookups()
    testGuideBlocks()
    testTimeText()
    testVodItems()
    testVodRecentAndSearch()
    testVodDetails()
    testTheme()
    testTitleCleanerCases()
    testTitleCleanerGroupsAndEpisodes()
    testTitleCleanerInPlaylists()
    testFixCaps()
    testMergeChannels()
    testMergeVod()
    testCategoryCases()
    testVodCategories()
    testCatalogSections()
    testCatalogMoves()
    testTmdb()

    if m.failures = 0 then
        print "ALL PASSED (" + m.passes.ToStr() + " checks)"
    else
        print m.failures.ToStr() + " FAILED, " + m.passes.ToStr() + " passed"
    end if
end sub

sub check(name as String, actual as Dynamic, expected as Dynamic)
    if type(actual) = type(expected) or (GetInterface(actual, "ifString") <> invalid and GetInterface(expected, "ifString") <> invalid) or (fsIsNumber(actual) and fsIsNumber(expected)) then
        if actual = expected then
            m.passes = m.passes + 1
            return
        end if
    end if
    m.failures = m.failures + 1
    print "FAIL " + name + ": expected [" + FormatJson(expected) + "] got [" + FormatJson(actual) + "]"
end sub

function fsIsNumber(v as Dynamic) as Boolean
    t = type(v)
    return t = "Integer" or t = "roInteger" or t = "LongInteger" or t = "roLongInteger" or t = "Float" or t = "roFloat" or t = "Double" or t = "roDouble"
end function

sub testM3uBasics()
    text = Chr(65279) + "#EXTM3U" + Chr(13) + Chr(10)
    text = text + "#EXTINF:-1 tvg-id=" + Chr(34) + "news.us" + Chr(34) + " tvg-name=" + Chr(34) + "News HD" + Chr(34)
    text = text + " tvg-logo=" + Chr(34) + "http://img/news.png" + Chr(34) + " group-title=" + Chr(34) + "News" + Chr(34) + ",News Channel" + Chr(13) + Chr(10)
    text = text + "http://host/live/u/p/1.ts" + Chr(10) + Chr(10)
    text = text + "#EXTINF:-1,Bare" + Chr(10) + "http://host/bare.m3u8" + Chr(10)
    text = text + "http://host/no-info" + Chr(10)

    channels = fsParseM3u(text)
    check("m3u count", channels.Count(), 3)
    check("m3u name", channels[0].name, "News Channel")
    check("m3u tvgId", channels[0].tvgId, "news.us")
    check("m3u tvgName", channels[0].tvgName, "News HD")
    check("m3u logo", channels[0].logo, "http://img/news.png")
    check("m3u group", channels[0].group, "News")
    check("m3u url", channels[0].url, "http://host/live/u/p/1.ts")
    check("m3u bare name", channels[1].name, "Bare")
    check("m3u bare group", channels[1].group, "")
    check("m3u no-info name is url", channels[2].name, "http://host/no-info")
end sub

sub testM3uQuotedCommaAndGroups()
    q = Chr(34)
    text = "#EXTM3U" + Chr(10)
    text = text + "#EXTINF:-1 TVG-NAME=" + q + "Fallback, Name" + q + " group-title=" + q + "A, B" + q + "," + Chr(10)
    text = text + "#EXTGRP:Ignored because group-title wins" + Chr(10) + "http://x/1" + Chr(10)
    text = text + "#EXTINF:-1 tvg-id = " + q + "spaced" + q + ",Grouped" + Chr(10) + "#EXTGRP: Sports " + Chr(10) + "http://x/2" + Chr(10)

    channels = fsParseM3u(text)
    check("quoted comma: name falls back to tvg-name", channels[0].name, "Fallback, Name")
    check("quoted comma: group", channels[0].group, "A, B")
    check("spaces around = in attribute", channels[1].tvgId, "spaced")
    check("#EXTGRP group", channels[1].group, "Sports")
end sub

sub testClassifyAndHls()
    check("classify live", fsClassifyUrl("http://h:8080/live/u/p/1.ts"), "live")
    check("classify movie", fsClassifyUrl("http://h/movie/u/p/2.mkv"), "movie")
    check("classify series", fsClassifyUrl("http://h/SERIES/u/p/3.mp4"), "series")
    check("classify ignores query", fsClassifyUrl("http://h/live.php?x=/movie/"), "live")

    check("ts to hls", fsPreferHls("http://h/live/u/p/1.ts"), "http://h/live/u/p/1.m3u8")
    check("ts to hls keeps query", fsPreferHls("http://h/live/u/p/1.ts?token=a"), "http://h/live/u/p/1.m3u8?token=a")
    check("non-xtream ts untouched", fsPreferHls("http://h/stream/1.ts"), "http://h/stream/1.ts")

    check("format hls", fsStreamFormat("http://h/a.m3u8?x=1"), "hls")
    check("format mp4", fsStreamFormat("http://h/a.MP4"), "mp4")
    check("format dash", fsStreamFormat("http://h/a.mpd"), "dash")
    check("format default", fsStreamFormat("http://h/12345"), "hls")
end sub

sub testUrlEncoding()
    check("encode", fsUrlEncode("a b&c=d/é"), "a%20b%26c%3Dd%2F%C3%A9")
    check("encode unreserved", fsUrlEncode("Az09-._~"), "Az09-._~")
    check("decode", fsUrlDecode("a%20b+c%26%C3%A9"), "a b c&é")
    check("decode bad escape", fsUrlDecode("100%zz"), "100%zz")
end sub

sub testXtreamAccountUrls()
    account = fsXtreamAccount(" example.com:8080/ ", "user name", "p&ss")
    check("base gets http", account.base, "http://example.com:8080")
    check("api url", fsXtreamApiUrl(account, "get_live_streams"), "http://example.com:8080/player_api.php?username=user%20name&password=p%26ss&action=get_live_streams")
    check("live url", fsXtreamLiveUrl(account, "42"), "http://example.com:8080/live/user%20name/p%26ss/42.m3u8")
    check("movie url", fsXtreamMovieUrl(account, "7", "mkv"), "http://example.com:8080/movie/user%20name/p%26ss/7.mkv")
    check("movie url default ext", fsXtreamMovieUrl(account, "7", ""), "http://example.com:8080/movie/user%20name/p%26ss/7.mp4")
end sub

sub testXtreamTryParse()
    account = fsXtreamTryParse("http://example.com:8080/get.php?username=demo&password=s%40cret&type=m3u_plus&output=ts")
    check("tryparse ok", account <> invalid, true)
    if account <> invalid then
        check("tryparse base", account.base, "http://example.com:8080")
        check("tryparse user", account.username, "demo")
        check("tryparse password", account.password, "s@cret")
    end if

    sub_ = fsXtreamTryParse("https://h.example/panel/xmltv.php?USERNAME=a&Password=b")
    check("tryparse subfolder", sub_ <> invalid, true)
    if sub_ <> invalid then check("tryparse subfolder base", sub_.base, "https://h.example/panel")

    check("tryparse plain m3u", fsXtreamTryParse("http://h/list.m3u") = invalid, true)
    check("tryparse missing password", fsXtreamTryParse("http://h/get.php?username=a") = invalid, true)
    check("tryparse not http", fsXtreamTryParse("ftp://h/get.php?username=a&password=b") = invalid, true)
end sub

sub testXtreamLogin()
    check("login ok", fsXtreamLoginProblem(ParseJson("{""user_info"":{""auth"":1,""status"":""Active""}}")), "")
    check("login bad", fsXtreamLoginProblem(ParseJson("{""user_info"":{""auth"":0}}")), "Login failed: check the username and password.")
    check("login expired", fsXtreamLoginProblem(ParseJson("{""user_info"":{""auth"":""1"",""status"":""Expired""}}")), "The account is expired.")
    check("login not xtream", Left(fsXtreamLoginProblem(ParseJson("[]")), 22), "The server didn't answ")
end sub

sub testXtreamLiveChannels()
    categories = ParseJson("[{""category_id"":""2"",""category_name"":""Sports""},{""category_id"":1,""category_name"":""News""},{""category_name"":""no id""}]")
    streams = ParseJson("[" + "{""stream_id"":10,""name"":""News 1"",""category_id"":""1"",""stream_icon"":""http://i/n1.png"",""epg_channel_id"":""n1""}," + "{""stream_id"":""11"",""name"":"""",""category_id"":2,""stream_icon"":""null""}," + "{""stream_id"":12,""name"":""Loose"",""category_id"":""99""}," + "{""name"":""no id""}" + "]")
    account = fsXtreamAccount("http://h", "u", "p")

    check("categories parsed", fsXtreamCategories(categories).Count(), 2)
    channels = fsXtreamLiveChannels(streams, categories, account)
    check("live count", channels.Count(), 3)
    check("ordered by category: first is Sports", channels[0].group, "Sports")
    check("untitled", channels[0].name, "Untitled")
    check("bad logo dropped", channels[0].logo, "")
    check("numeric category id matches", channels[1].group, "News")
    check("live url", channels[1].url, "http://h/live/u/p/10.m3u8")
    check("logo", channels[1].logo, "http://i/n1.png")
    check("epg id", channels[1].tvgId, "n1")
    check("unknown category last", channels[2].name, "Loose")
    check("unknown category group", channels[2].group, "")
end sub

sub testEpgParsing()
    ' "Morning News" / "Headlines" in base64; one plain-text title; one bad entry.
    json = ParseJson("{""epg_listings"":[" + "{""title"":""TGF0ZSBTaG93"",""description"":"""",""start_timestamp"":""1700003600"",""stop_timestamp"":""1700007200""}," + "{""title"":""TW9ybmluZyBOZXdz"",""description"":""SGVhZGxpbmVz"",""start_timestamp"":1700000000,""stop_timestamp"":1700003600}," + "{""title"":""Plain Title!"",""start_timestamp"":""1700007200"",""stop_timestamp"":""1700010800""}," + "{""title"":""eA=="",""start_timestamp"":""0"",""stop_timestamp"":""0""}" + "]}")
    programmes = fsParseShortEpg(json)
    check("epg count", programmes.Count(), 3)
    check("epg sorted + base64 title", programmes[0].title, "Morning News")
    check("epg base64 description", programmes[0].description, "Headlines")
    check("epg start", programmes[0].start, 1700000000)
    check("epg second", programmes[1].title, "Late Show")
    check("epg plain text kept", programmes[2].title, "Plain Title!")
    check("epg not xtream", fsParseShortEpg(ParseJson("[]")).Count(), 0)
    check("epg empty listings", fsParseShortEpg(ParseJson("{""epg_listings"":[]}")).Count(), 0)
    check("base64 utf8", fsBase64Text("Q2Fmw6k="), "Café")
end sub

sub testEpgLookups()
    p = [{ title: "A", start: 1000, endAt: 2000 }, { title: "B", start: 2000, endAt: 3000 }, { title: "C", start: 4000, endAt: 5000 }]
    check("at start", fsProgrammeAt(p, 1000), 0)
    check("at boundary", fsProgrammeAt(p, 2000), 1)
    check("at gap", fsProgrammeAt(p, 3500), -1)
    check("after gap", fsProgrammeAfter(p, 3500), 2)
    check("after last", fsProgrammeAfter(p, 4500), -1)
    check("before", fsProgrammeBefore(p, 3500), 1)
    check("before first", fsProgrammeBefore(p, 1500), -1)
    check("stale no", fsEpgStale(p, 4999), false)
    check("stale yes", fsEpgStale(p, 5000), true)
    check("progress", fsProgress(p[0], 1500), 0.5)
end sub

sub testGuideBlocks()
    p = [{ title: "A", start: 0, endAt: 1800 }, { title: "B", start: 1800, endAt: 9000 }, { title: "C", start: 9000, endAt: 12000 }, { title: "D", start: 20000, endAt: 21000 }]
    ' Window 900..9900 at 2 px/minute: A clipped to 15 min, B whole, C clipped, D outside.
    blocks = fsGuideBlocks(p, 900, 9900, 2.0, 2000)
    check("blocks count", blocks.Count(), 3)
    check("block A x", blocks[0].x, 0)
    check("block A width", blocks[0].width, 30)
    check("block B x", blocks[1].x, 30)
    check("block B width", blocks[1].width, 240)
    check("block B is now", blocks[1].isNow, true)
    check("block C width", blocks[2].width, 30)
    check("block A not now", blocks[0].isNow, false)

    check("half hour utc", fsHalfHourBefore(1700001234, 0), 1700001000)
    check("half hour +5:45", fsHalfHourBefore(1700001234, 20700) + 20700 - ((fsHalfHourBefore(1700001234, 20700) + 20700) mod 1800), fsHalfHourBefore(1700001234, 20700) + 20700)
end sub

sub testTimeText()
    check("clock pm", fsClockText(20, 5), "8:05 PM")
    check("clock midnight", fsClockText(0, 30), "12:30 AM")
    check("clock noon", fsClockText(12, 0), "12:00 PM")
    check("duration short", fsDurationText(754), "12:34")
    check("duration long", fsDurationText(3723), "1:02:03")
    check("left min", fsTimeLeftText(1000 + 12 * 60, 1000), "12 min left")
    check("left hours", fsTimeLeftText(1000 + 65 * 60, 1000), "1 h 5 min left")
end sub

sub testVodItems()
    account = fsXtreamAccount("http://h", "u", "p")
    movies = fsXtreamVodItems(ParseJson("[{""stream_id"":7,""name"":""Paper Moons (2011)"",""stream_icon"":""http://i/7.png"",""rating"":""6.86"",""added"":""1700000000"",""category_id"":""2"",""container_extension"":""mkv""},{""name"":""no id""}]"), "movie", account)
    check("movies count", movies.Count(), 1)
    check("movie title without year", movies[0].title, "Paper Moons")
    check("movie url", movies[0].url, "http://h/movie/u/p/7.mkv")
    check("movie year from title", movies[0].year, "2011")
    check("movie rating", movies[0].rating, "6.9 / 10")
    check("movie added", movies[0].added, 1700000000)
    check("movie subtitle", fsVodSubtitle(movies[0]), "2011  |  6.9 / 10")

    series = fsXtreamVodItems(ParseJson("[{""series_id"":""500"",""name"":""Night Shift"",""cover"":""http://i/s.png"",""releaseDate"":""2019-05-01"",""rating"":0,""last_modified"":""1700000500""}]"), "series", account)
    check("series id", series[0].id, "500")
    check("series poster", series[0].poster, "http://i/s.png")
    check("series year from date", series[0].year, "2019")
    check("series no rating", series[0].rating, "")
    check("series no url", series[0].url, "")
    check("year none", fsVodYear("Movie 2000", ""), "")
    check("year brackets", fsVodYear("Movie [1999] HD", ""), "1999")
end sub

sub testVodRecentAndSearch()
    items = [{ title: "Old Movie", added: 100 }, { title: "New Movie", added: 300 }, { title: "Undated", added: 0 }, { title: "Middle Show", added: 200 }]
    recent = fsVodRecent(items, 2)
    check("recent count", recent.Count(), 2)
    check("recent first", recent[0].title, "New Movie")
    check("recent second", recent[1].title, "Middle Show")

    check("search words", fsVodSearch(items, "movie NEW", 10).Count(), 1)
    check("search any order", fsVodSearch(items, "movie", 10).Count(), 2)
    check("search max", fsVodSearch(items, "e", 1).Count(), 1)
    check("search empty", fsVodSearch(items, "  ", 10).Count(), 0)
end sub

sub testVodDetails()
    movie = fsXtreamMovieDetails(ParseJson("{""info"":{""plot"":""A plot."",""genre"":""Drama"",""backdrop_path"":["""",""http://i/b.jpg""],""duration"":""01:42:00""}}"))
    check("movie plot", movie.plot, "A plot.")
    check("movie backdrop from array", movie.backdrop, "http://i/b.jpg")
    check("movie info as array", fsXtreamMovieDetails(ParseJson("{""info"":[]}")).plot, "")

    account = fsXtreamAccount("http://h", "u", "p")
    json = ParseJson("{""info"":{""plot"":""Show plot"",""backdrop_path"":""http://i/sb.jpg""},""seasons"":[{""season_number"":2,""name"":""Second""}]," + """episodes"":{""2"":[{""id"":""22"",""season"":2,""episode_num"":""2"",""title"":""B"",""container_extension"":""mp4""},{""id"":""21"",""season"":""2"",""episode_num"":1,""title"":"""",""info"":{""duration"":""00:45:00"",""movie_image"":""http://i/e.jpg""}}]," + """1"":[{""id"":""11"",""season"":1,""episode_num"":1,""title"":""Pilot"",""container_extension"":""mkv""}]}}")
    details = fsXtreamSeriesDetails(json, account)
    check("series plot", details.plot, "Show plot")
    check("series backdrop string", details.backdrop, "http://i/sb.jpg")
    check("season count", details.seasons.Count(), 2)
    check("seasons sorted", details.seasons[0].number, 1)
    check("default season name", details.seasons[0].name, "Season 1")
    check("named season", details.seasons[1].name, "Second")
    check("episodes sorted", details.seasons[1].episodes[0].id, "21")
    check("untitled episode", details.seasons[1].episodes[0].title, "Episode 1")
    check("episode info", details.seasons[1].episodes[0].duration, "00:45:00")
    check("episode url", details.seasons[0].episodes[0].url, "http://h/series/u/p/11.mkv")
    check("episode label", fsEpisodeLabel(2, 13), "S02E13")

    arrays = fsXtreamSeriesDetails(ParseJson("{""episodes"":[[{""id"":""1"",""season"":1,""episode_num"":1}]]}"), account)
    check("episodes as arrays", arrays.seasons.Count(), 1)
end sub

' Channel colours must match the Android app's (Kotlin String.hashCode, then HSV).
sub testTheme()
    check("name hash", fsNameHash("BBC One HD"), 1907012653&)
    check("name hash 2", fsNameHash("Al Jazeera English"), 428934573&)
    check("hue", fsNameHue("Sky Sports F1"), 99)
    colors = fsGuideColors("BBC One HD")
    check("guide colour now", colors[0], "0x2C4D33FF")
    check("guide colour other", colors[1], "0x243828FF")
    check("hsv white", fsHsv(0, 0, 1), "0xFFFFFFFF")
    check("hsv red", fsHsv(0, 1, 1), "0xFF0000FF")
    check("initials two words", fsInitials("BBC One HD"), "BO")
    check("initials with number", fsInitials("Channel 4"), "C4")
    check("initials one word", fsInitials("Discovery"), "DI")
    check("rating number", fsRatingNumber("7.5 / 10"), "7.5")
end sub

' The cases in samples/title-cleaner-cases.tsv (shared with the Windows and Android tests); scripts/test.js turns
' them into titleCleanerCases().
sub testTitleCleanerCases()
    cases = titleCleanerCases()
    check("title cases loaded", cases.Count() > 30, true)
    for each c in cases
        clean = fsCleanName(c[0])
        check("clean [" + c[0] + "]", [clean.title, clean.quality, clean.year, clean.country].Join("|"), [c[1], c[2], c[3], c[4]].Join("|"))
    end for
    check("display keeps quality", fsCleanName("|US| ESPN " + Chr(&h1D34) + Chr(&h1D30)).display, "ESPN HD")
    check("display without quality", fsCleanName("US: ESPN").display, "ESPN")
    check("best quality wins", fsCleanName("Sky Cinema [HD] 4K").display, "Sky Cinema 4K")
end sub

sub testTitleCleanerGroupsAndEpisodes()
    one = fsCleanGroups(["|US| SPORTS " + Chr(&h1D34) + Chr(&h1D30), "US: NEWS", "US| NFL GAME PASS", "Kids & Family", ""])
    check("one country: prefix dropped", one["|US| SPORTS " + Chr(&h1D34) + Chr(&h1D30)], "Sports HD")
    check("one country: news", one["US: NEWS"], "News")
    check("acronyms stay", one["US| NFL GAME PASS"], "NFL Game Pass")
    check("mixed case untouched", one["Kids & Family"], "Kids & Family")

    several = fsCleanGroups(["|US| SPORTS", "|UK| SPORTS", "ESPN+ EVENTS", "|AR|"])
    check("several countries: US", several["|US| SPORTS"], "US " + Chr(183) + " Sports")
    check("several countries: UK", several["|UK| SPORTS"], "UK " + Chr(183) + " Sports")
    check("keep-upper word", several["ESPN+ EVENTS"], "ESPN+ Events")
    check("only a code", several["|AR|"], "AR")

    check("episode title", fsCleanEpisodeTitle("Great Show - S01E02 - Pilot", 2), "Pilot")
    check("episode without title", fsCleanEpisodeTitle("EN - Great Show S01E03", 3), "Episode 3")
    check("episode plain title", fsCleanEpisodeTitle("The One Where It Ends", 4), "The One Where It Ends")
    check("episode no title", fsCleanEpisodeTitle(invalid, 5), "Episode 5")
end sub

sub testTitleCleanerInPlaylists()
    q = Chr(34)
    text = "#EXTM3U" + Chr(10)
    text = text + "#EXTINF:-1 group-title=" + q + "|US| NEWS" + q + ",|US| CNN " + Chr(&h1D34) + Chr(&h1D30) + Chr(10) + "http://h/live/u/p/1.ts" + Chr(10)
    text = text + "#EXTINF:-1 group-title=" + q + "|US| NEWS" + q + ",BBC One" + Chr(10) + "http://h/live/u/p/2.ts" + Chr(10)
    channels = fsParseM3u(text)
    check("playlist name cleaned", channels[0].name, "CNN HD")
    check("playlist raw name kept", channels[0].rawName, "|US| CNN " + Chr(&h1D34) + Chr(&h1D30))
    check("playlist group cleaned", channels[0].group, "News")
    check("clean name: no raw name", channels[1].rawName, "")

    categories = ParseJson("[{""category_id"":""1"",""category_name"":""|EN| ACTION""},{""category_id"":""2"",""category_name"":""|FR| ACTION""}]")
    streams = ParseJson("[{""stream_id"":1,""name"":""EN: Big News FHD"",""category_id"":""1""}]")
    live = fsXtreamLiveChannels(streams, categories, fsXtreamAccount("http://h", "u", "p"))
    check("xtream live name", live[0].name, "Big News FHD")
    check("xtream live raw name", live[0].rawName, "EN: Big News FHD")
    check("xtream categories keep countries", live[0].group, "EN " + Chr(183) + " Action")
end sub

sub testFixCaps()
    cases = [["CBS 9 LOS ANGELES CA (KCAL)", "CBS 9 Los Angeles CA (KCAL)"], ["LIVE EVENT 20 - NO EVENT", "Live Event 20 - No Event"], ["KF SOPOTI VS. KS BURRELI", "KF Sopoti vs. KS Burreli"], ["BEIN SPORT 8 4K", "beIN Sport 8 4K"], ["NETFLIX SCI-FI", "Netflix Sci-Fi"], ["DON'T STOP", "Don't Stop"], ["ABC30 FRESNO", "ABC30 Fresno"], ["HBO Max", "HBO Max"], [Chr(&h627) + Chr(&h644), Chr(&h627) + Chr(&h644)]]
    for each c in cases
        check("fix caps [" + c[0] + "]", fsFixCaps(c[0]), c[1])
    end for

    q = Chr(34)
    text = "#EXTM3U" + Chr(10)
    text = text + "#EXTINF:-1 group-title=" + q + "US| SPORTS" + q + ",US| NBC SPORTS CHICAGO" + Chr(10) + "http://h/u/p/1" + Chr(10)
    text = text + "#EXTINF:-1 group-title=" + q + "UK| SPORTS" + q + ",UK| SKY SPORTS F1 FHD" + Chr(10) + "http://h/u/p/2" + Chr(10)
    text = text + "#EXTINF:-1 group-title=" + q + "|EN| ACTION/THRILLER" + q + ",EN - The November Man (2014)" + Chr(10) + "http://h/movie/u/p/3.mkv" + Chr(10)
    channels = fsParseM3u(text)
    check("live caps fixed", channels[0].name, "NBC Sports Chicago")
    check("live groups keep countries", channels[0].group, "US " + Chr(183) + " Sports")
    check("live groups keep countries (UK)", channels[1].group, "UK " + Chr(183) + " Sports")
    check("movie name", channels[2].name, "The November Man")
    check("movie group judged on its own", channels[2].group, "Action/Thriller")
end sub

function dupCh(name as String, url as String, group = "Sports" as String, tvgId = "" as String) as Object
    return { name: name, url: url, group: group, logo: "", tvgId: tvgId, tvgName: "", streamId: "", rawName: "" }
end function

function dupUrls(c as Object) as String
    urls = [c.url]
    urls.Append(c.alternates)
    return urls.Join(",")
end function

sub testMergeChannels()
    merged = fsMergeChannels([dupCh("ESPN 4K", "u1"), dupCh("ESPN HD", "u2"), dupCh("Fox Sports", "u3"), dupCh("ESPN FHD", "u4", "Sports", "espn.us"), dupCh("ESPN", "u5")])
    check("merged count", merged.Count(), 2)
    check("merged prefers FHD", merged[0].name, "ESPN FHD")
    check("merged versions", dupUrls(merged[0]), "u4,u2,u5,u1")
    check("merged guide id", merged[0].tvgId, "espn.us")
    check("unmerged has no alternates", merged[1].alternates.Count(), 0)

    merged = fsMergeChannels([dupCh("Sky Atlantic SD", "sd"), dupCh("Sky Atlantic HEVC HD", "hevc"), dupCh("Sky Atlantic HD", "hd")])
    check("hevc and sd are backups", dupUrls(merged[0]), "hd,hevc,sd")

    merged = fsMergeChannels([dupCh("Channel 4", "a"), dupCh("Channel 4 +1", "b"), dupCh("ESPN", "c", "US · Sports"), dupCh("ESPN", "d", "UK · Sports"), dupCh("FOX", "e", "Sports", "kdfw"), dupCh("FOX", "f", "Sports", "kttv"), dupCh("No Event Streaming", "g"), dupCh("No Event Streaming", "h")])
    check("different channels stay apart", merged.Count(), 8)

    merged = fsMergeChannels([dupCh("Sky Atlantic HD", "a", "UK · Entertainment"), dupCh("Sky Atlantic HEVC", "b", "UK · Entertainment HEVC"), dupCh("Gold HEVC", "c", "UK · Entertainment HEVC"), dupCh("Relax", "d", "4K Relax")])
    check("quality groups fold", merged[0].group + "|" + merged[1].group + "|" + merged[2].group, "UK · Entertainment|UK · Entertainment|4K Relax")
    check("folded versions", dupUrls(merged[0]), "a,b")

    check("key", fsDupKey("Sky Sports F1 [FHD] (H.265)"), "skysportsf1")
    check("key keeps +1", fsDupKey("E4 +1 HD"), "e4+1")
end sub

function dupVod(kind as String, id as String, title as String, year as String, url = "" as String, poster = "" as String) as Object
    return { kind: kind, id: id, title: title, poster: poster, categoryId: "", rating: "", year: year, added: 0, url: url }
end function

sub testMergeVod()
    merged = fsMergeVodItems([dupVod("movie", "1", "Glory 4K", "1989", "g4k"), dupVod("movie", "2", "Glory", "1989", "g", "p"), dupVod("movie", "3", "Glory", "", "g2"), dupVod("movie", "4", "Dune", "1984", "d84"), dupVod("movie", "5", "Dune", "2021", "d21"), dupVod("movie", "6", "Dune", "", "d")])
    check("movies merged", merged.Count(), 4)
    check("movie title", merged[0].title, "Glory")
    check("movie poster", merged[0].poster, "p")
    check("movie versions", dupUrls(merged[0]), "g,g2,g4k")

    merged = fsMergeVodItems([dupVod("series", "10", "The Office", "2005"), dupVod("series", "11", "The Office HD", "2005")])
    check("series id", merged[0].id, "11")
    check("series other ids", merged[0].alternates.Join(","), "10")
end sub

sub testTmdb()
    search = tmdbSample("search-movie.json")
    check("tmdb match 1984", fsTmdbBestMatch(search, "Dune", "1984"), "841")
    check("tmdb match 2021", fsTmdbBestMatch(search, "Dune", "2021"), "438631")
    check("tmdb match no year", fsTmdbBestMatch(search, "Dune", ""), "438631")
    check("tmdb wrong year", fsTmdbBestMatch(search, "Dune", "2000"), "")
    check("tmdb part two", fsTmdbBestMatch(search, "Dune Part Two", "2024"), "693134")
    check("tmdb nothing alike", fsTmdbBestMatch(search, "Arrival", "2016"), "")

    check("tmdb query", fsTmdbQuery("EN - The Office (US) HD"), "The Office")
    check("tmdb query year", fsTmdbQuery("Dune (1984) 4K"), "Dune")
    check("tmdb query brackets", fsTmdbQuery("|EN| Glory [1989]"), "Glory")

    info = fsTmdbDetails(tmdbSample("movie.json"), "movie")
    check("tmdb id", info.id, "841")
    check("tmdb plot", Left(info.plot, 18), "In the year 10,191")
    check("tmdb genre", info.genre, "Action, Science Fiction")
    check("tmdb cast", info.cast, "Kyle MacLachlan, Francesca Annis, Brad Dourif, Jos" + Chr(233) + " Ferrer, Linda Hunt, Freddie Jones")
    check("tmdb director", info.director, "David Lynch")
    check("tmdb duration", info.duration, "2h 17m")
    check("tmdb poster", info.poster, "https://image.tmdb.org/t/p/w500/a3nDwAnKAl0jsSmsGaO.jpg")
    check("tmdb backdrop", info.backdrop, "https://image.tmdb.org/t/p/w1280/pCHV6BntWLO2H6wQOj4LwzAWqpa.jpg")
    check("tmdb rating", info.rating, "6.2 / 10")
    check("tmdb year", info.year, "1984")

    tv = fsTmdbDetails(tmdbSample("tv.json"), "series")
    check("tmdb tv", tv.genre + "|" + tv.duration + "|" + tv.year + "|" + tv.cast, "Comedy|22m|2005|Steve Carell, Rainn Wilson")
    check("tmdb tv no director, rating or backdrop", tv.director + tv.rating + tv.backdrop, "")

    filled = fsTmdbFill({ plot: "The provider's plot", genre: "", cast: "", director: "", duration: "", releaseDate: "", backdrop: "", seasons: [] }, info)
    check("tmdb provider wins", filled.plot, "The provider's plot")
    check("tmdb fills blanks", filled.director + "|" + filled.poster, "David Lynch|" + info.poster)
    check("tmdb read token", fsTmdbIsReadToken("eyJhbGciOiJIUzI1NiJ9." + String(60, "x")), true)
    check("tmdb api key", fsTmdbIsReadToken("0123456789abcdef0123456789abcdef"), false)
end sub

' The cases in samples/category-cases.tsv (shared with the iPhone and Android tests); scripts/test.js turns them
' into categoryCases().
sub testCategoryCases()
    cases = categoryCases()
    check("category cases loaded", cases.Count() > 10, true)
    for each c in cases
        rule = c[0]
        input = c[1]
        if rule = "plain" then
            check("plain [" + input + "]", fsCatPlain(input), c[2])
        else if rule = "section" then
            check("section [" + input + "]", fsCatSection(input), c[2])
        else if rule = "families" then
            groups = input.Split("|")
            families = fsCatFamilies(groups)
            names = []
            for each g in groups
                names.Push(families[g])
            end for
            check("families [" + input + "]", names.Join("|"), c[2])
        else if rule = "order" then
            check("order [" + input + "]", fsCatSortNames(input.Split("|")).Join("|"), c[2])
        else if rule = "moved" then
            check("moved [" + input + "]", catalogRows(movedLayout(input)), c[2])
        else if rule = "targets" then
            layout = movedLayout(input)
            others = []
            for each entry in layout.top
                if entry.isSection then others.Push(entry.name)
            end for
            group = input.Split("|")[0]
            check("targets [" + input + "]", fsCatMoveTargets(group, layout.sectionOf[group], others, {}).Join("|"), c[2])
        else
            check("known rule " + rule, false, true)
        end if
    end for
end sub

' The layout of "group|group>section|group>": groups, some moved to a section or (">" alone) on their own.
function movedLayout(input as String) as Object
    groups = []
    moved = {}
    moved.SetModeCaseSensitive()
    for each part in input.Split("|")
        arrow = Instr(1, part, ">")
        if arrow > 0 then
            group = Left(part, arrow - 1)
            moved[group] = Mid(part, arrow + 1)
            groups.Push(group)
        else
            groups.Push(part)
        end if
    end for
    return fsCatalogLayout(groups, {}, moved)
end function

sub testVodCategories()
    hidden = {}
    list = fsVodCategoryList([{ id: "1", name: "Drama" }, { id: "2", name: "Action HD" }, { id: "3", name: "Action" }, { id: "4", name: "Comedy" }], "movie", hidden)
    names = []
    for each c in list
        names.Push(c.name + "=" + c.id)
    end for
    check("vod categories merged A-Z", names.Join("|"), "Action=2,3|Comedy=4|Drama=1")

    hidden["movie:2,3"] = true
    check("vod category hidden", fsVodCategoryList([{ id: "2", name: "Action HD" }, { id: "3", name: "Action" }, { id: "4", name: "Comedy" }], "movie", hidden).Count(), 1)
    items = fsVodWithoutHidden([{ title: "a", categoryId: "2" }, { title: "b", categoryId: "4" }, { title: "c", categoryId: "3" }], "movie", hidden)
    check("vod hidden items", items.Count(), 1)
    check("vod hidden other kind", fsVodWithoutHidden([{ title: "a", categoryId: "2" }], "series", hidden).Count(), 1)

    items = [{ title: "old", added: 100 }, { title: "none", added: 0 }, { title: "new", added: 300 }, { title: "none2", added: 0 }, { title: "mid", added: 200 }]
    fsCatNewestFirst(items)
    titles = []
    for each item in items
        titles.Push(item.title)
    end for
    check("newest first", titles.Join(","), "new,mid,old,none,none2")
end sub

sub testCatalogSections()
    groups = ["US · NBA", "Relax", "US · NFL", "News", "Cartoon Network", "The Zoo", "abc Local"]
    check("catalog layout", catalogRows(fsCatalogLayout(groups, {}, {})), "abc Local|Cartoon Network|News|Relax|US · Sports: US · NBA, US · NFL|The Zoo")

    hidden = {}
    hidden["US · NFL"] = true
    hidden["Relax"] = true
    check("catalog hides groups", catalogRows(fsCatalogLayout(groups, hidden, {})), "abc Local|Cartoon Network|News|US · Sports: US · NBA|The Zoo")
    hidden["section:US · Sports"] = true
    layout = fsCatalogLayout(groups, hidden, {})
    check("catalog hides sections", catalogRows(layout), "abc Local|Cartoon Network|News|The Zoo")
    check("hidden section still known", layout.sectionOf["US · NBA"], "US · Sports")
end sub

' Moving a group rearranges the tree that is on screen. (Without channels: the interpreter can't copy nodes.)
sub testCatalogMoves()
    names = ["UK · Sky Sports", "UK · NFL", "UK · Boxing", "Relax"]
    root = CreateObject("roSGNode", "ContentNode")
    root.AddFields({ groupNames: names })
    fsCatalogCategory(root, "all", "All channels", "")
    fsCatalogCategory(root, "favorites", "Favorites", "")
    groups = {}
    groups.SetModeCaseSensitive()
    for each name in names
        node = CreateObject("roSGNode", "ContentNode")
        node.SetFields({ id: "group", title: name })
        node.AddFields({ key: name, parent: "" })
        groups[name] = node
    end for
    fsCatalogArrange(root, groups, fsCatalogLayout(names, {}, {}))
    sorted = "All channels|Favorites|Relax|UK · Sports|UK · Sports/UK · Boxing|UK · Sports/UK · NFL|UK · Sports/UK · Sky Sports"
    check("catalog tree", treeRows(root), sorted)

    moved = {}
    moved.SetModeCaseSensitive()
    moved["UK · Boxing"] = "Entertainment"
    check("tree after a move", treeRows(rearranged(root, moved)), "All channels|Favorites|Entertainment|Entertainment/UK · Boxing|Relax|UK · Sports|UK · Sports/UK · NFL|UK · Sports/UK · Sky Sports")
    moved["UK · Boxing"] = ""
    check("tree with a group on its own", treeRows(rearranged(root, moved)), "All channels|Favorites|Relax|UK · Boxing|UK · Sports|UK · Sports/UK · NFL|UK · Sports/UK · Sky Sports")
    check("tree after moving back", treeRows(rearranged(root, {})), sorted)
end sub

function rearranged(root as Object, moved as Object) as Object
    groups = {}
    groups.SetModeCaseSensitive()
    for each node in root.GetChildren(-1, 0)
        if node.id = "group" then groups[node.key] = node
    end for
    fsCatalogArrange(root, groups, fsCatalogLayout(root.groupNames, {}, moved))
    return root
end function

function treeRows(root as Object) as String
    rows = []
    for each node in root.GetChildren(-1, 0)
        name = node.title
        if node.parent <> "" then name = node.parent + "/" + name
        rows.Push(name)
    end for
    return rows.Join("|")
end function

function catalogRows(layout as Object) as String
    rows = []
    for each entry in layout.top
        if entry.isSection then rows.Push(entry.name + ": " + entry.groups.Join(", ")) else rows.Push(entry.name)
    end for
    return rows.Join("|")
end function
