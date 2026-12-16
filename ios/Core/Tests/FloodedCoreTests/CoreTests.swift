import XCTest
@testable import FloodedCore

private func date(_ iso: String) -> Date {
    let f = ISO8601DateFormatter()
    return f.date(from: iso)!
}

final class M3UParserTests: XCTestCase {
    func testParsesAttributesTitleAndUrl() {
        let text = """
        #EXTM3U x-tvg-url="http://example.com/epg.xml"
        #EXTINF:-1 tvg-id="news.us" tvg-name="News HD" tvg-logo="http://img/news.png" group-title="News, Weather",News HD
        http://example.com/live/1.ts
        #EXTINF:-1,Plain Channel
        #EXTGRP:Misc
        http://example.com/live/2.m3u8
        """
        let channels = M3UParser.parse(text)
        XCTAssertEqual(channels.count, 2)
        let first = channels[0]
        XCTAssertEqual(first.name, "News HD")
        XCTAssertEqual(first.streamUrl, "http://example.com/live/1.ts")
        XCTAssertEqual(first.group, "News, Weather")
        XCTAssertEqual(first.logoUrl, "http://img/news.png")
        XCTAssertEqual(first.epgKey, "news.us")
        XCTAssertEqual(channels[1].name, "Plain Channel")
        XCTAssertEqual(channels[1].group, "Misc")
        XCTAssertEqual(channels[1].epgKey, "Plain Channel")
    }

    func testHandlesBomCrlfAndBareUrls() {
        XCTAssertEqual(M3UParser.parse("\u{FEFF}#EXTM3U\r\nhttp://a/1\r\n\r\n").map(\.name), ["http://a/1"])
    }
}

final class XMLTVParserTests: XCTestCase {
    let xml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE tv SYSTEM "xmltv.dtd">
    <tv>
      <channel id="news.us"><display-name>News</display-name></channel>
      <programme start="20261128200000 +0100" stop="20261128210000 +0100" channel="news.us">
        <title lang="en">Evening News</title>
        <desc lang="en">Headlines.</desc>
      </programme>
      <programme start="20261128210000 +0100" stop="20261128220000 +0100" channel="news.us">
        <title>Late Show</title>
      </programme>
      <programme start="20261129210000 +0100" stop="20261129220000 +0100" channel="news.us" />
    </tv>
    """

    func testParsesProgrammesWithOffsets() {
        let programmes = XMLTVParser.parse(data: Data(xml.utf8))
        XCTAssertEqual(programmes.map(\.title), ["Evening News", "Late Show", "Untitled"])
        XCTAssertEqual(programmes[0].description, "Headlines.")
        XCTAssertEqual(programmes[0].start, date("2026-11-28T19:00:00Z"))

        let index = EPGIndex(programmes)
        let channel = Channel(name: "News", streamUrl: "http://x", tvgId: "NEWS.US")
        let at = date("2026-11-28T19:30:00Z")
        XCTAssertEqual(index.now(channel, at: at)?.title, "Evening News")
        XCTAssertEqual(index.next(channel, at: at)?.title, "Late Show")
        XCTAssertEqual(index.now(channel, at: at)!.progress(at: at), 0.5, accuracy: 0.0001)
    }

    func testKeepsOnlyTheRequestedWindow() {
        let programmes = XMLTVParser.parse(data: Data(xml.utf8), from: date("2026-11-28T19:30:00Z"), until: date("2026-11-28T20:30:00Z"))
        XCTAssertEqual(programmes.map(\.title), ["Evening News", "Late Show"])
    }

    func testParsesFromFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".xml")
        try Data(xml.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(XMLTVParser.parseGuide(fileAt: url).programmes.count, 3)
    }

    func testParseTimeReadsOffset() {
        XCTAssertEqual(XMLTVParser.parseTime("20261128203000"), date("2026-11-28T20:30:00Z"))
        XCTAssertEqual(XMLTVParser.parseTime("20261128203000 -0500"), date("2026-11-29T01:30:00Z"))
        XCTAssertNil(XMLTVParser.parseTime("2026"))
    }

    func testGzipHeaderLength() throws {
        // Header with FNAME "a.xml".
        let header: [UInt8] = [0x1F, 0x8B, 8, 0x08, 0, 0, 0, 0, 0, 3] + Array("a.xml".utf8) + [0]
        XCTAssertEqual(try Gzip.headerLength(Data(header + [1, 2, 3])), header.count)
        XCTAssertTrue(Gzip.isGzip(Data(header)))
        XCTAssertFalse(Gzip.isGzip(Data("<tv>".utf8)))
    }
}

final class XtreamAccountTests: XCTestCase {
    func testBuildsUrlsWithEscapedCredentials() {
        let acct = XtreamAccount(server: "http://host:8080/", username: "me", password: "p&ss")
        XCTAssertEqual(acct.playlistUrl, "http://host:8080/get.php?username=me&password=p%26ss&type=m3u_plus&output=ts")
        XCTAssertEqual(acct.guideUrl, "http://host:8080/xmltv.php?username=me&password=p%26ss")
    }

    func testRecognisesPlaylistUrlsAndRoundTrips() {
        let a = XtreamAccount.tryParse("http://host.tv:8080/get.php?username=me&password=p%26ss&type=m3u_plus&output=ts")
        XCTAssertEqual(a, XtreamAccount(server: "http://host.tv:8080", username: "me", password: "p&ss"))
        XCTAssertEqual(a?.movieUrl("42", ext: "mkv"), "http://host.tv:8080/movie/me/p%26ss/42.mkv")
        XCTAssertEqual(a?.apiUrl("get_series"), "http://host.tv:8080/player_api.php?username=me&password=p%26ss&action=get_series")
        XCTAssertEqual(XtreamAccount.tryParse("https://h/panel/get.php?username=u&password=p")?.server, "https://h/panel")
    }

    func testRejectsOtherSources() {
        for url in ["http://host/playlist.m3u", "http://host/get.php?username=me", #"C:\lists\get.php"#, ""] {
            XCTAssertNil(XtreamAccount.tryParse(url), url)
        }
    }

    func testRedactsPasswordsFromUrls() {
        XCTAssertEqual(StreamURL.redact("http://h/get.php?username=me&password=secret&type=m3u"), "http://h/get.php?username=me&password=***&type=m3u")
        XCTAssertEqual(StreamURL.redact("http://h/live/me/secret/1.ts"), "http://h/live/me/***/1.ts")
    }

    func testPrefersHlsForXtreamLiveStreams() {
        XCTAssertEqual(StreamURL.preferHLS("http://h/live/u/p/1.ts"), "http://h/live/u/p/1.m3u8")
        XCTAssertEqual(StreamURL.preferHLS("http://h/live/u/p/1.ts?token=x"), "http://h/live/u/p/1.m3u8?token=x")
        XCTAssertEqual(StreamURL.preferHLS("http://h/u/p/1.ts"), "http://h/u/p/1.ts")
        XCTAssertEqual(StreamURL.preferHLS("http://h/movie/u/p/1.mp4"), "http://h/movie/u/p/1.mp4")
        XCTAssertTrue(StreamURL.isPlayableByAVPlayer("http://h/movie/u/p/1.mp4"))
        XCTAssertTrue(StreamURL.isPlayableByAVPlayer("http://h/u/p/12345"))
        XCTAssertFalse(StreamURL.isPlayableByAVPlayer("http://h/movie/u/p/1.mkv"))
    }
}

final class XtreamParserTests: XCTestCase {
    let account = XtreamAccount(server: "http://h", username: "u", password: "p")

    func testParsesCategoriesAndMoviesWithMixedTypes() {
        let cats = XtreamParser.categories(XtreamParser.parse(#"[{"category_id":"7","category_name":"Action","parent_id":0},{"category_id":8}]"#))
        XCTAssertEqual(cats, [VodCategory(id: "7", name: "Action"), VodCategory(id: "8", name: "Other")])

        let movies = XtreamParser.movies(XtreamParser.parse("""
        [{"num":1,"name":"Big Movie (2019)","stream_id":101,"stream_icon":"http://img/1.jpg","rating":"7.4",
          "added":"1700000000","category_id":"7","container_extension":"mkv"},
         {"name":"No id"},
         {"name":"Plain","stream_id":"102","stream_icon":"","rating":"","category_id":null}]
        """), account: account)

        XCTAssertEqual(movies.count, 2)
        let m = movies[0]
        XCTAssertEqual(m.id, "101")
        XCTAssertEqual(m.name, "Big Movie")
        XCTAssertEqual(m.posterUrl, "http://img/1.jpg")
        XCTAssertEqual(m.categoryId, "7")
        XCTAssertEqual(m.rating, 7.4)
        XCTAssertEqual(m.year, 2019)
        XCTAssertEqual(m.streamUrl, "http://h/movie/u/p/101.mkv")
        XCTAssertEqual(m.added, Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertEqual(m.subtitle, "2019  ·  ★ 7.4")
        XCTAssertNil(movies[1].posterUrl)
        XCTAssertNil(movies[1].rating)
        XCTAssertNil(movies[1].categoryId)
        XCTAssertEqual(movies[1].streamUrl, "http://h/movie/u/p/102.mp4")
    }

    func testParsesLiveChannelsInCategoryOrder() {
        let channels = XtreamParser.liveChannels(XtreamParser.parse("""
        [{"name":"|US| ESPN HD","stream_id":7,"stream_icon":"http://img/espn.png","epg_channel_id":"espn.us","category_id":"2"},
         {"name":"No id"},
         {"name":"Loose","stream_id":"9","stream_icon":"","category_id":"99"},
         {"name":"BBC One","stream_id":"8","category_id":"1"}]
        """), categories: XtreamParser.parse(#"[{"category_id":"1","category_name":"UK"},{"category_id":"2","category_name":"US Sports"}]"#),
        account: account)

        XCTAssertEqual(channels.map(\.name), ["BBC One", "ESPN HD", "Loose"])
        XCTAssertEqual(channels.map(\.group), ["UK", "US Sports", nil])
        let espn = channels[1]
        XCTAssertEqual(espn.streamUrl, "http://h/live/u/p/7.ts")
        XCTAssertEqual(StreamURL.preferHLS(espn.streamUrl), "http://h/live/u/p/7.m3u8")
        XCTAssertEqual(espn.rawName, "|US| ESPN HD")
        XCTAssertEqual(espn.tvgId, "espn.us")
        XCTAssertEqual(espn.logoUrl, "http://img/espn.png")
        XCTAssertNil(channels[0].rawName)
        XCTAssertNil(channels[2].logoUrl)
    }

    func testLiveChannelsKeepTheOtherAddressesTheyMayBeServedAt() {
        let login = XtreamParser.parse(#"{"user_info":{"auth":1},"server_info":{"url":"cdn.example.com","port":"8080","https_port":"8443","server_protocol":"http"}}"#)
        let base = XtreamParser.streamBase(login)
        XCTAssertEqual(base, "http://cdn.example.com:8080")
        XCTAssertEqual(XtreamParser.streamBase(XtreamParser.parse(#"{"server_info":{"url":"s.tv","https_port":"443","server_protocol":"https"}}"#)), "https://s.tv")
        XCTAssertNil(XtreamParser.streamBase(XtreamParser.parse(#"{"user_info":{}}"#)))

        let odd = XtreamAccount(server: "http://h", username: "me", password: "p@ss!")
        let channel = XtreamParser.liveChannels(XtreamParser.parse(#"[{"name":"ESPN","stream_id":7}]"#), categories: nil,
                                                account: odd, streamBase: base)[0]
        XCTAssertEqual(channel.streamUrl, "http://h/live/me/p%40ss%21/7.ts")
        XCTAssertEqual(channel.alternates, [
            "http://cdn.example.com:8080/live/me/p%40ss%21/7.ts", "http://cdn.example.com:8080/me/p%40ss%21/7",
            "http://cdn.example.com:8080/live/me/p@ss!/7.ts", "http://cdn.example.com:8080/me/p@ss!/7",
            "http://h/me/p%40ss%21/7",
            "http://h/live/me/p@ss!/7.ts", "http://h/me/p@ss!/7",
        ])
        // A plain login on the same host: just the classic M3U form.
        XCTAssertEqual(XtreamParser.liveChannels(XtreamParser.parse(#"[{"name":"ESPN","stream_id":7}]"#), categories: nil,
                                                 account: account)[0].alternates, ["http://h/u/p/7"])
    }

    func testParsesMovieDetails() {
        let d = XtreamParser.movieDetails(XtreamParser.parse("""
        {"info":{"plot":"A plot.","genre":"Drama","cast":"A, B","director":"C","duration":"01:45:00",
                 "releasedate":"2019-05-01","backdrop_path":["http://img/bd.jpg"]},
         "movie_data":{"stream_id":101}}
        """))
        XCTAssertEqual([d.plot, d.genre, d.cast, d.director, d.duration, d.backdropUrl],
                       ["A plot.", "Drama", "A, B", "C", "01:45:00", "http://img/bd.jpg"])
        XCTAssertEqual(XtreamParser.movieDetails(XtreamParser.parse(#"{"info":[]}"#)), .none)
    }

    func testParsesSeriesWithObjectOrArrayEpisodes() {
        let asObject = """
        {"seasons":[{"season_number":1,"name":"Pilot season"}],
         "info":{"name":"Show","plot":"Show plot","backdrop_path":"http://img/b.jpg"},
         "episodes":{"2":[{"id":"22","episode_num":"1","title":"Two-one","container_extension":"mp4","season":2,"info":{"duration":"00:42:00"}}],
                     "1":[{"id":"12","episode_num":2,"title":"One-two","season":1,"container_extension":"mkv","info":[]},
                          {"id":"11","episode_num":1,"title":"One-one","season":1,"container_extension":"mkv"}]}}
        """
        let d = XtreamParser.seriesDetails(XtreamParser.parse(asObject), account: account)
        XCTAssertEqual(d.plot, "Show plot")
        XCTAssertEqual(d.backdropUrl, "http://img/b.jpg")
        XCTAssertEqual(d.seasons.map(\.number), [1, 2])
        XCTAssertEqual(d.seasons[0].name, "Pilot season")
        XCTAssertEqual(d.seasons[1].name, "Season 2")
        XCTAssertEqual(d.seasons[0].episodes.map(\.title), ["One-one", "One-two"])
        XCTAssertEqual(d.seasons[0].episodes[0].streamUrl, "http://h/series/u/p/11.mkv")
        XCTAssertEqual(d.seasons[1].episodes[0].label, "S02E01")
        XCTAssertEqual(d.seasons[1].episodes[0].duration, "00:42:00")

        let asArray = #"{"episodes":[[{"id":"1","episode_num":1,"season":1,"title":"E1"}]]}"#
        XCTAssertEqual(XtreamParser.seriesDetails(XtreamParser.parse(asArray), account: account).seasons.count, 1)
    }

    func testSurvivesGarbage() {
        XCTAssertTrue(XtreamParser.movies(XtreamParser.parse("not json"), account: account).isEmpty)
        XCTAssertTrue(XtreamParser.categories(XtreamParser.parse(#"{"user_info":{"auth":0}}"#)).isEmpty)
    }
}

final class PlaylistLibraryTests: XCTestCase {
    func testSplitsLiveMoviesAndSeriesAndGroupsEpisodes() async throws {
        let channels = [
            Channel(name: "News", streamUrl: "http://h/live/u/p/1.ts", group: "News"),
            Channel(name: "Plain stream", streamUrl: "http://h/u/p/2"),
            Channel(name: "Some Film (2021)", streamUrl: "http://h/movie/u/p/3.mkv", group: "Movies EN", logoUrl: "http://img/3.jpg"),
            Channel(name: "Great Show S01 E02 The Second", streamUrl: "http://h/series/u/p/5.mkv", group: "Series EN"),
            Channel(name: "Great Show S01E01", streamUrl: "http://h/series/u/p/4.mkv", group: "Series EN", logoUrl: "http://img/show.jpg"),
            Channel(name: "Great Show - S02E01", streamUrl: "http://h/series/u/p/6.mkv", group: "Series EN"),
            Channel(name: "Other Show", streamUrl: "http://h/series/u/p/7.mkv", group: "Series EN"),
        ]
        let (live, library) = PlaylistLibrary.split(channels)
        XCTAssertEqual(live.map(\.name), ["News", "Plain stream"])

        let movies = try await library.load(.movie)
        XCTAssertEqual(movies.items.count, 1)
        let film = movies.items[0]
        XCTAssertEqual(film.year, 2021)
        XCTAssertEqual(film.categoryId, "Movies EN")
        XCTAssertEqual(film.streamUrl, "http://h/movie/u/p/3.mkv")
        XCTAssertEqual(movies.categories, [VodCategory(id: "Movies EN", name: "Movies EN")])

        let series = try await library.load(.series)
        XCTAssertEqual(series.items.map(\.name), ["Great Show", "Other Show"])

        let details = try await library.details(series.items[0])
        XCTAssertEqual(details.seasons.map(\.number), [1, 2])
        XCTAssertEqual(details.seasons[0].episodes.map(\.label), ["S01E01", "S01E02"])
        XCTAssertEqual(details.seasons[0].episodes[1].title, "The Second")
    }

    func testParseEpisodeHandlesCommonPatterns() {
        func t(_ s: String) -> [String] { let p = PlaylistLibrary.parseEpisode(s); return [p.show, "\(p.season)", "\(p.episode)"] }
        XCTAssertEqual(t("Show.Name.S03E10.Finale"), ["Show.Name", "3", "10"])
        XCTAssertEqual(t("Show: s1 e5"), ["Show", "1", "5"])
        XCTAssertEqual(t("Just A Name"), ["Just A Name", "1", "0"])
    }
}

final class ChannelCatalogTests: XCTestCase {
    func testCategoriesAreAToZAndCountFavorites() {
        let catalog = ChannelCatalog([
            Channel(name: "B1", streamUrl: "u1", group: "Sports"), Channel(name: "A1", streamUrl: "u2", group: "News"),
            Channel(name: "B2", streamUrl: "u3", group: "Sports"), Channel(name: "X", streamUrl: "u4"),
        ])
        let cats = catalog.categories(favorites: ["u3"])
        XCTAssertEqual(cats.map { "\($0.name)=\($0.count)" }, ["All channels=4", "Favorites=1", "News=1", "Other=1", "Sports=2"])
        XCTAssertEqual(catalog.channels(in: ChannelCategory.favorites, favorites: ["u3"]).map(\.name), ["B2"])
        XCTAssertEqual(catalog.search("a1", epg: .empty, now: Date(timeIntervalSince1970: 0)).map(\.name), ["A1"])
    }
}

final class SourceLoaderTests: XCTestCase {
    func testLoadsLocalPlaylist() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m3u")
        try Data("#EXTM3U\n#EXTINF:-1 group-title=\"G\",One\nhttp://a/1\n".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let channels = try await SourceLoader(http: HTTP()).loadPlaylist(url.path)
        XCTAssertEqual(channels.map(\.name), ["One"])
    }
}

#if canImport(Compression)
final class GzipTests: XCTestCase {
    /// Two small gzipped guides (made with Python's gzip module), without and with a file name in the header.
    let samples = ["H4sIAAAAAAAC/7Oxr8jNUShLLSrOzM+zVTLUM1BSSM1Lzk/JzEu3VQoNcdO1ULK347IpKbOzKSjKTy9KzM1NVSguSSwqsVUyMjAyMzQ0sjAyAAEFbRCpBJTML0CSM0SWS85IzMtLzbFVSlSysynJLMlJtfPPS7XRhzBt9OFW4LPNEI9tRgRsCynPx2qbPtCDAGkRXWYMAQAA", "H4sICAAAAAAC/2d1aWRlLnhtbACzsa/IzVEoSy0qzszPs1Uy1DNQUkjNS85PycxLt1UKDXHTtVCyt+OyKSmzsykoyk8vSszNTVUoLkksKrFVMjIwMjM0NLIwMgABBW0QqQSUzC9AkjNElkvOSMzLS82xVUpUsrMpySzJSbXzz0u10YcwbfThVuCzzRCPbUYEbAspz8dqmz7QgwBpEV1mDAEAAA=="]

    func testInflatesGzippedGuides() throws {
        for sample in samples {
            let src = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".gz")
            let dst = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".xml")
            try Data(base64Encoded: sample)!.write(to: src)
            defer { try? FileManager.default.removeItem(at: src); try? FileManager.default.removeItem(at: dst) }
            XCTAssertTrue(Gzip.isGzip(fileAt: src))
            try Gzip.decompress(fileAt: src, to: dst)
            XCTAssertEqual(XMLTVParser.parseGuide(fileAt: dst).programmes.map(\.title), ["One", "Two"])
        }
    }
}
#endif

final class ChannelCacheTests: XCTestCase {
    func testKeepsTheLatestListPerSource() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = ChannelCache(directory: dir)
        let channels = [Channel(name: "ESPN HD", streamUrl: "http://h/live/u/p/7.ts", group: "Sports", tvgId: "espn.us",
                                rawName: "|US| ESPN ᴴᴰ", alternates: ["http://h/live/u/p/8.ts"])]

        XCTAssertNil(cache.load(source: "http://h/get.php?username=u&password=p"))
        cache.save(channels, source: "http://h/get.php?username=u&password=p")
        XCTAssertEqual(cache.load(source: "http://h/get.php?username=u&password=p"), channels)
        XCTAssertNil(cache.load(source: "http://h/get.php?username=u&password=other"))

        // Saving another source's list replaces it, and no file name shows the password.
        cache.save(channels, source: "http://other/list.m3u")
        XCTAssertNil(cache.load(source: "http://h/get.php?username=u&password=p"))
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertEqual(files.count, 1)
        XCTAssertFalse(files[0].contains("password"))
    }
}
