import XCTest
@testable import FloodedCore

/// The files every Flooded Stream app's tests read, so that the apps stay in step.
private enum Samples {
    static let folder = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("samples")
    static func url(_ path: String) -> URL { folder.appendingPathComponent(path) }
    static func data(_ path: String) throws -> Data { try Data(contentsOf: url(path)) }
}

final class TitleCleanerTests: XCTestCase {
    func testCleansProviderNames() throws {
        let cases = String(decoding: try Samples.data("title-cleaner-cases.tsv"), as: UTF8.self)
            .components(separatedBy: .newlines).filter { !$0.isEmpty && !$0.hasPrefix("#") }.map { $0.components(separatedBy: "\t") }
        XCTAssertGreaterThan(cases.count, 30)
        for f in cases {
            let c = TitleCleaner.clean(f[0])
            XCTAssertEqual([c.title, c.quality ?? "", c.year.map(String.init) ?? "", c.country ?? ""], Array(f[1...4]), f[0])
        }
    }

    func testDisplayKeepsTheQuality() {
        XCTAssertEqual(TitleCleaner.clean("|US| ESPN ᴴᴰ").display, "ESPN HD")
        XCTAssertEqual(TitleCleaner.clean("US: ESPN").display, "ESPN")
        XCTAssertEqual(TitleCleaner.clean("Sky Cinema [HD] 4K").display, "Sky Cinema 4K")
    }

    func testGroups() {
        let one = TitleCleaner.cleanGroups(["|US| SPORTS ᴴᴰ", "US: NEWS", "US| NFL GAME PASS", "Kids & Family", nil])
        XCTAssertEqual(one, ["|US| SPORTS ᴴᴰ": "Sports HD", "US: NEWS": "News", "US| NFL GAME PASS": "NFL Game Pass", "Kids & Family": "Kids & Family"])
        let several = TitleCleaner.cleanGroups(["|US| SPORTS", "|UK| SPORTS", "ESPN+ EVENTS", "|AR|"])
        XCTAssertEqual(several, ["|US| SPORTS": "US · Sports", "|UK| SPORTS": "UK · Sports", "ESPN+ EVENTS": "ESPN+ Events", "|AR|": "AR"])
    }

    func testFixesShouting() {
        let cases = [
            "CBS 9 LOS ANGELES CA (KCAL)": "CBS 9 Los Angeles CA (KCAL)",
            "LIVE EVENT 20 - NO EVENT": "Live Event 20 - No Event",
            "KF SOPOTI VS. KS BURRELI": "KF Sopoti vs. KS Burreli",
            "BEIN SPORT 8 4K": "beIN Sport 8 4K",
            "NETFLIX SCI-FI": "Netflix Sci-Fi",
            "DON'T STOP": "Don't Stop",
            "ABC30 FRESNO": "ABC30 Fresno",
            "HBO Max": "HBO Max",
            "القناة": "القناة",
        ]
        for (name, expected) in cases { XCTAssertEqual(TitleCleaner.fixCaps(name), expected) }
    }

    func testLiveMoviesAndSeriesGroupsAreTidiedSeparately() {
        let channels = M3UParser.parse("""
            #EXTM3U
            #EXTINF:-1 group-title="US| SPORTS",US| NBC SPORTS CHICAGO
            http://h/u/p/1
            #EXTINF:-1 group-title="UK| SPORTS",UK| SKY SPORTS F1 FHD
            http://h/u/p/2
            #EXTINF:-1 group-title="|EN| ACTION/THRILLER",EN - The November Man (2014)
            http://h/movie/u/p/3.mkv
            """)
        XCTAssertEqual(channels.map(\.name), ["NBC Sports Chicago", "Sky Sports F1 FHD", "The November Man"])
        XCTAssertEqual(channels.map(\.group), ["US · Sports", "UK · Sports", "Action/Thriller"])
    }

    func testEpisodeTitlesLoseTheShowName() {
        XCTAssertEqual(TitleCleaner.episodeTitle("Great Show - S01E02 - Pilot", number: 2), "Pilot")
        XCTAssertEqual(TitleCleaner.episodeTitle("EN - Great Show S01E03", number: 3), "Episode 3")
        XCTAssertEqual(TitleCleaner.episodeTitle("The One Where It Ends", number: 4), "The One Where It Ends")
        XCTAssertEqual(TitleCleaner.episodeTitle(nil, number: 5), "Episode 5")
    }

    func testOriginalNameIsKeptForTheGuide() {
        let channels = M3UParser.parse("""
            #EXTM3U
            #EXTINF:-1 group-title="|US| NEWS ★",|US| CNN ᴴᴰ
            http://h/live/u/p/1.ts
            #EXTINF:-1 tvg-id="bbc1.uk" group-title="|US| NEWS ★",BBC One
            http://h/live/u/p/2.ts
            """)
        XCTAssertEqual([channels[0].name, channels[0].group, channels[0].epgKey], ["CNN HD", "News", "|US| CNN ᴴᴰ"])
        XCTAssertEqual([channels[1].name, channels[1].rawName, channels[1].epgKey], ["BBC One", nil, "bbc1.uk"])
    }

    func testPlaylistEpisodesGroupIntoOneShowWhateverTheTags() async throws {
        let (_, library) = PlaylistLibrary.split(M3UParser.parse("""
            #EXTM3U
            #EXTINF:-1 group-title="Series",EN - Great Show (2019) S01E01 Pilot
            http://h/series/u/p/1.mkv
            #EXTINF:-1 group-title="Series",|EN| Great Show S01E02 [HD]
            http://h/series/u/p/2.mkv
            #EXTINF:-1 group-title="Movies",EN - Some Film (2021) [4K]
            http://h/movie/u/p/3.mkv
            """))
        let shows = try await library.load(.series).items
        XCTAssertEqual(shows.map(\.name), ["Great Show"])
        XCTAssertEqual(shows[0].year, 2019)
        let details = try await library.details(shows[0])
        XCTAssertEqual(details.seasons[0].episodes.map(\.title), ["Pilot", "Episode 2"])
        let films = try await library.load(.movie).items
        XCTAssertEqual(films.map(\.name), ["Some Film 4K"])
        XCTAssertEqual(films[0].year, 2021)
    }
}

final class DuplicatesTests: XCTestCase {
    private func ch(_ name: String, _ url: String, group: String? = "Sports", tvgId: String? = nil) -> Channel {
        Channel(name: name, streamUrl: url, group: group, tvgId: tvgId)
    }

    func testQualitiesOfOneChannelBecomeOneEntry() {
        let merged = Duplicates.mergeChannels([ch("ESPN 4K", "u1"), ch("ESPN HD", "u2"), ch("Fox Sports", "u3"),
                                               ch("ESPN FHD", "u4", tvgId: "espn.us"), ch("ESPN", "u5")])
        XCTAssertEqual(merged.map(\.name), ["ESPN FHD", "Fox Sports"])
        XCTAssertEqual(merged[0].streamUrls, ["u4", "u2", "u5", "u1"])
        XCTAssertEqual(merged[0].tvgId, "espn.us")
        XCTAssertTrue(merged[0].isIn(["u1"])) // a favorite saved under any version still counts
    }

    func testHevcAndSdAreBackups() {
        let merged = Duplicates.mergeChannels([ch("Sky Atlantic SD", "sd"), ch("Sky Atlantic HEVC HD", "hevc"), ch("Sky Atlantic HD", "hd")])
        XCTAssertEqual(merged.map(\.streamUrls), [["hd", "hevc", "sd"]])
    }

    func testDifferentChannelsStayApart() {
        XCTAssertEqual(Duplicates.mergeChannels([
            ch("Channel 4", "a"), ch("Channel 4 +1", "b"),
            ch("ESPN", "c", group: "US · Sports"), ch("ESPN", "d", group: "UK · Sports"),
            ch("FOX", "e", tvgId: "kdfw"), ch("FOX", "f", tvgId: "kttv"),
            ch("No Event Streaming", "g"), ch("No Event Streaming", "h"),
        ]).count, 8)
    }

    func testQualityGroupsFoldIntoThePlainGroup() {
        let merged = Duplicates.mergeChannels([
            ch("Sky Atlantic HD", "a", group: "UK · Entertainment"), ch("Sky Atlantic HEVC", "b", group: "UK · Entertainment HEVC"),
            ch("Gold HEVC", "c", group: "UK · Entertainment HEVC"), ch("Relax", "d", group: "4K Relax"),
        ])
        XCTAssertEqual(merged.map(\.group), ["UK · Entertainment", "UK · Entertainment", "4K Relax"])
        XCTAssertEqual(merged[0].streamUrls, ["a", "b"])
    }

    func testMoviesMergeAcrossCategoriesAndYearsMustAgree() {
        let merged = Duplicates.mergeVod([
            VodItem(kind: .movie, id: "1", name: "Glory 4K", categoryId: "uhd", year: 1989, streamUrl: "g4k"),
            VodItem(kind: .movie, id: "2", name: "Glory", posterUrl: "p", categoryId: "war", year: 1989, streamUrl: "g"),
            VodItem(kind: .movie, id: "3", name: "Glory", categoryId: "drama", streamUrl: "g2"),
            VodItem(kind: .movie, id: "4", name: "Dune", year: 1984, streamUrl: "d84"),
            VodItem(kind: .movie, id: "5", name: "Dune", year: 2021, streamUrl: "d21"),
            VodItem(kind: .movie, id: "6", name: "Dune", streamUrl: "d"),
        ])
        XCTAssertEqual(merged.count, 4)
        XCTAssertEqual([merged[0].name, merged[0].posterUrl, merged[0].categoryId], ["Glory", "p", "war"])
        XCTAssertEqual(merged[0].streamUrls, ["g", "g2", "g4k"])
        XCTAssertEqual(Set(merged[0].categoryIds), ["war", "drama", "uhd"])
    }

    func testSeriesKeepOtherIdsToTry() {
        let merged = Duplicates.mergeVod([VodItem(kind: .series, id: "10", name: "The Office", year: 2005),
                                          VodItem(kind: .series, id: "11", name: "The Office HD", year: 2005)])
        XCTAssertEqual(merged.map(\.id), ["11"])
        XCTAssertEqual(merged[0].alternates, ["10"])
    }

    func testPlaylistsMergeChannelsMoviesAndEpisodes() async throws {
        let (live, library) = PlaylistLibrary.split(M3UParser.parse("""
            #EXTM3U
            #EXTINF:-1 group-title="UK| SPORTS",UK| SKY SPORTS F1 FHD
            http://h/u/p/1
            #EXTINF:-1 group-title="UK| SPORTS",UK| SKY SPORTS F1 HD
            http://h/u/p/2
            #EXTINF:-1 group-title="|EN| WAR",EN - Glory (1989)
            http://h/movie/u/p/3.mkv
            #EXTINF:-1 group-title="|EN| 4K MOVIES",EN - Glory (1989) 4K
            http://h/movie/u/p/4.mkv
            #EXTINF:-1 group-title="|EN| COMEDY",EN - The Office S01 E01
            http://h/series/u/p/5.mkv
            #EXTINF:-1 group-title="|EN| COMEDY",EN - The Office S01 E01 4K
            http://h/series/u/p/6.mkv
            """))
        XCTAssertEqual(live.map(\.streamUrls), [["http://h/u/p/1", "http://h/u/p/2"]])
        let movies = try await library.load(.movie).items
        XCTAssertEqual(movies.map(\.streamUrls), [["http://h/movie/u/p/3.mkv", "http://h/movie/u/p/4.mkv"]])
        let shows = try await library.load(.series).items
        XCTAssertEqual(shows.count, 1)
        let episodes = try await library.details(shows[0]).seasons.flatMap(\.episodes)
        XCTAssertEqual(episodes.map(\.streamUrls), [["http://h/series/u/p/5.mkv", "http://h/series/u/p/6.mkv"]])
    }
}

final class GuideMatchingTests: XCTestCase {
    private let guide = XMLTVParser.parseGuide(fileAt: Samples.url("xmltv/matching.xml"))

    func testMatchesChannelsToTheGuide() {
        let index = EPGIndex(guide)
        func match(_ name: String, _ group: String, _ tvgId: String? = nil) -> String? {
            index.guideId(Channel(name: name, streamUrl: "http://h/\(name)/\(group)/\(tvgId ?? "")", group: group, tvgId: tvgId))
        }
        XCTAssertEqual(match("Sky Atlantic HD", "UK · Entertainment"), "SkyAtlantic.uk") // by name
        XCTAssertEqual(match("ESPN", "UK · Sports"), "ESPN.uk") // the group's country decides
        XCTAssertEqual(match("ESPN", "US · Sports"), "ESPN.us")
        XCTAssertNil(match("ESPN", "Sports")) // two ESPNs, no country: no guess
        XCTAssertEqual(match("CBS 9 Los Angeles CA (KCAL)", "CBS Network"), "KCAL.us") // call sign
        XCTAssertEqual(match("FOX 40 Tallahassee FL (WTWC)", "FOX Network"), "loc.FOX (WTWC-DT2) Tallahassee, FL")
        XCTAssertEqual(match("Eurosport 1", "Sports", "Eurosport1.uk"), "uk.Eurosport 1") // guide id written another way
        XCTAssertEqual(match("Recipe TV", "Entertainment", "RECIPETV-HD"), "recipetv-hd") // any case, guide's spelling
        XCTAssertNil(match("Sports", "Entertainment")) // two "Sports": no guess
        XCTAssertNil(match("No Shows", "Entertainment")) // in the guide, but nothing on
        XCTAssertNil(match("Something Else", "Entertainment"))
    }

    func testReadsEpisodeDetailsAndLogos() throws {
        let index = EPGIndex(guide)
        func show(_ id: String) -> Programme? { guide.programmes.first { $0.channelId == id } }
        XCTAssertEqual(show("SkyAtlantic.uk")?.extra, "New · S2 E5 · The Heirs of the Dragon · Drama")
        XCTAssertEqual(show("recipetv-hd")?.episode, "Ep. 12")
        XCTAssertNotNil(show("ESPN.us"))
        XCTAssertNil(show("ESPN.us")?.extra)
        XCTAssertEqual(guide.channels.count, 11)
        XCTAssertEqual(index.logo(for: Channel(name: "Recipe TV", streamUrl: "u", tvgId: "recipetv-hd")), "https://example.com/recipe.png")
        XCTAssertEqual(index.logo(for: Channel(name: "ESPN", streamUrl: "u", group: "US · Sports")), "https://example.com/espn.png")
        let time = try XCTUnwrap(XMLTVParser.parseTime("20261212203000"))
        XCTAssertEqual(index.now(Channel(name: "CBS 9 (KCAL)", streamUrl: "u2"), at: time)?.title, "Show KCAL.us")
    }

    func testReadsXmltvEpisodeNumbers() {
        XCTAssertEqual(XMLTVParser.episodeLabel("1.4.0/1"), "S2 E5")
        XCTAssertEqual(XMLTVParser.episodeLabel("0.0."), "S1 E1")
        XCTAssertEqual(XMLTVParser.episodeLabel(".9."), "E10")
        XCTAssertEqual(XMLTVParser.episodeLabel("2.."), "S3")
        XCTAssertNil(XMLTVParser.episodeLabel(""))
    }
}

final class LogoDirectoryTests: XCTestCase {
    private func directory() throws -> LogoDirectory {
        try LogoDirectory.fromIptvOrg(channels: try Samples.data("iptv-org/channels.json"), logos: try Samples.data("iptv-org/logos.json"))
    }

    private func logo(_ d: LogoDirectory, _ name: String, _ group: String, _ tvgId: String? = nil) -> String? {
        d.logo(for: Channel(name: name, streamUrl: "http://h/\(name)/\(group)/\(tvgId ?? "")", group: group, tvgId: tvgId))
    }

    func testFindsLogos() throws {
        let d = try directory()
        XCTAssertEqual(logo(d, "Sky Atlantic HEVC HD", "UK · Entertainment"), "https://example.com/sky-atlantic.png") // main logo, PNG, ~512 wide
        XCTAssertEqual(logo(d, "Sky Atlantic", "DE · Entertainment"), "https://example.com/sky-atlantic-de.png")
        XCTAssertNil(logo(d, "Sky Atlantic", "Entertainment")) // no country: no guess
        XCTAssertEqual(logo(d, "Game Show Central", "US · Entertainment"), "https://example.com/gsc.png")
        XCTAssertNil(logo(d, "Game Show Central", "UK · Entertainment")) // only a US one exists
        XCTAssertEqual(logo(d, "CBS 9 Los Angeles CA (KCAL)", "US · CBS Network"), "https://example.com/kcal.jpg") // in use beats unused
        XCTAssertNil(logo(d, "Eurosport 1 FHD", "UK · Sports", "uk.Eurosport 1")) // only a French one exists
        XCTAssertEqual(logo(d, "Whatever", "Sports", "eurosport1.fr"), "https://example.com/eurosport1.png") // exact id, any case
        XCTAssertNil(logo(d, "SVG Only", "US · Entertainment")) // no format every app shows
        XCTAssertNil(logo(d, "Adult One", "US · Entertainment")) // adult channels left out
        XCTAssertNil(logo(d, "No Logo", "US · Entertainment"))
    }

    func testCacheRoundTrips() throws {
        let copy = LogoDirectory(cacheText: try directory().cacheText)
        XCTAssertEqual(copy.count, 5)
        XCTAssertEqual(logo(copy, "KCAL 9", "US · Local"), "https://example.com/kcal.jpg")
    }

    func testCacheIsUsedBeforeDownloading() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".tsv")
        defer { try? FileManager.default.removeItem(at: file) }
        let offline: (String) async throws -> Data = { _ in throw URLError(.notConnectedToInternet) }
        try "GameShowCentral.us\thttps://example.com/gsc.png\tGame Show Central\n".write(to: file, atomically: true, encoding: .utf8)
        var loaded = try await LogoDirectory.load(cacheFile: file, download: offline)
        XCTAssertEqual(loaded.count, 1)
        // Stale, and the download fails: still used.
        loaded = try await LogoDirectory.load(cacheFile: file, now: Date().addingTimeInterval(8 * 86_400), download: offline)
        XCTAssertEqual(loaded.count, 1)
        try FileManager.default.removeItem(at: file) // nothing to fall back on
        do {
            _ = try await LogoDirectory.load(cacheFile: file, download: offline)
            XCTFail("expected an error")
        } catch {}
        // A download is saved for next time.
        loaded = try await LogoDirectory.load(cacheFile: file) {
            try Samples.data($0 == LogoDirectory.logosUrl ? "iptv-org/logos.json" : "iptv-org/channels.json")
        }
        XCTAssertEqual(loaded.count, 5)
        loaded = try await LogoDirectory.load(cacheFile: file, download: offline)
        XCTAssertEqual(loaded.count, 5)
    }
}

final class TMDBTests: XCTestCase {
    private func sample(_ name: String) throws -> Any? { XtreamParser.parse(try Samples.data("tmdb/\(name)")) }

    func testPicksTheRightSearchResult() throws {
        let search = try sample("search-movie.json")
        XCTAssertEqual(TMDBParser.bestMatch(search, query: "Dune", year: 1984), 841)
        XCTAssertEqual(TMDBParser.bestMatch(search, query: "Dune", year: 2021), 438631)
        XCTAssertEqual(TMDBParser.bestMatch(search, query: "Dune", year: nil), 438631)
        XCTAssertNil(TMDBParser.bestMatch(search, query: "Dune", year: 2000))
        XCTAssertEqual(TMDBParser.bestMatch(search, query: "Dune Part Two", year: 2024), 693134)
        XCTAssertNil(TMDBParser.bestMatch(search, query: "Arrival", year: 2016))
    }

    func testSearchesForTheCleanTitle() {
        XCTAssertEqual(TMDBParser.query("EN - The Office (US) HD"), "The Office")
        XCTAssertEqual(TMDBParser.query("Dune (1984) 4K"), "Dune")
        XCTAssertEqual(TMDBParser.query("|EN| Glory [1989]"), "Glory")
    }

    func testReadsMovieDetails() throws {
        let info = TMDBParser.details(try sample("movie.json"), kind: .movie)
        XCTAssertEqual(info.id, 841)
        XCTAssertTrue(info.plot?.hasPrefix("In the year 10,191") == true)
        XCTAssertEqual(info.genre, "Action, Science Fiction")
        XCTAssertEqual(info.cast, "Kyle MacLachlan, Francesca Annis, Brad Dourif, José Ferrer, Linda Hunt, Freddie Jones")
        XCTAssertEqual(info.director, "David Lynch")
        XCTAssertEqual(info.duration, "2h 17m")
        XCTAssertEqual(info.posterUrl, "https://image.tmdb.org/t/p/w500/a3nDwAnKAl0jsSmsGaO.jpg")
        XCTAssertEqual(info.backdropUrl, "https://image.tmdb.org/t/p/w1280/pCHV6BntWLO2H6wQOj4LwzAWqpa.jpg")
        XCTAssertEqual(info.rating, 6.2)
        XCTAssertEqual(info.year, 1984)
    }

    func testReadsSeriesDetails() throws {
        let info = TMDBParser.details(try sample("tv.json"), kind: .series)
        XCTAssertEqual([info.genre, info.duration, info.cast], ["Comedy", "22m", "Steve Carell, Rainn Wilson"])
        XCTAssertEqual(info.year, 2005)
        XCTAssertNil(info.director)
        XCTAssertNil(info.rating)
        XCTAssertNil(info.backdropUrl)
    }

    func testProviderDetailsWin() throws {
        let info = TMDBParser.details(try sample("movie.json"), kind: .movie)
        let filled = TMDBParser.fill(VodDetails(plot: "The provider's plot"), from: info)
        XCTAssertEqual([filled.plot, filled.director, filled.posterUrl], ["The provider's plot", "David Lynch", info.posterUrl])
    }

    private actor Fake {
        var status = 200
        var requests: [(url: String, headers: [String: String])] = []
        init(status: Int = 200) { self.status = status }
        func recover() { status = 200 }
        func fetch(_ url: String, _ headers: [String: String]) throws -> Data {
            requests.append((url, headers))
            if status != 200 { throw HTTPError(status: status, url: url) }
            let file = url.contains("/search/movie") ? "search-movie.json" : url.contains("/search/tv") ? "search-tv.json"
                : url.contains("/movie/") ? "movie.json" : "tv.json"
            return try Samples.data("tmdb/\(file)")
        }
    }

    func testLooksUpWithAnApiKeyAndRemembers() async throws {
        let fake = Fake()
        let client = TMDBClient(key: " 0123456789abcdef0123456789abcdef ") { try await fake.fetch($0, $1) }
        let info = try await client.find(.movie, name: "EN - Dune (1984) [4K]", year: 1984)
        XCTAssertEqual(info?.director, "David Lynch")
        _ = try await client.find(.movie, name: "Dune 4K", year: 1984)
        let requests = await fake.requests
        XCTAssertEqual(requests.count, 2)
        XCTAssertTrue(requests[0].url.contains("/search/movie?query=Dune&primary_release_year=1984"))
        XCTAssertTrue(requests[0].url.contains("api_key=0123456789abcdef0123456789abcdef"))
        XCTAssertTrue(requests[1].url.contains("/movie/841?append_to_response=credits"))
        XCTAssertTrue(requests[0].headers.isEmpty)
        XCTAssertFalse(HTTPError(status: 500, url: requests[0].url).localizedDescription.contains("0123456789abcdef")) // never shown
    }

    func testReadAccessTokensGoInAHeader() async throws {
        let fake = Fake()
        let token = "eyJhbGciOiJIUzI1NiJ9." + String(repeating: "x", count: 60)
        _ = try await TMDBClient(key: token) { try await fake.fetch($0, $1) }.find(.series, name: "The Office (US)", year: nil)
        let requests = await fake.requests
        XCTAssertEqual(requests[0].headers["Authorization"], "Bearer \(token)")
        XCTAssertFalse(requests[0].url.contains("api_key"))
        XCTAssertTrue(requests[1].url.contains("/tv/2316?"))
    }

    func testARejectedKeyIsReportedAndTriedAgain() async throws {
        let fake = Fake(status: 401)
        let client = TMDBClient(key: "wrong") { try await fake.fetch($0, $1) }
        do {
            _ = try await client.find(.movie, name: "Dune", year: 1984)
            XCTFail("expected an error")
        } catch { XCTAssertTrue(error is TMDBKeyError) }
        await fake.recover()
        let info = try await client.find(.movie, name: "Dune", year: 1984)
        XCTAssertNotNil(info)
    }
}

final class CategoryRulesTests: XCTestCase {
    func testSharedCases() throws {
        let text = String(decoding: try Samples.data("category-cases.tsv"), as: UTF8.self)
        var checked = 0
        for line in text.split(separator: "\n") where !line.hasPrefix("#") && !line.isEmpty {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            let (rule, input, expected) = (f[0], f[1], f.count > 2 ? f[2] : "")
            let list = input.split(separator: "|").map(String.init)
            switch rule {
            case "plain": XCTAssertEqual(CategoryRules.plain(input), expected, line.description)
            case "section": XCTAssertEqual(CategoryRules.section(input) ?? "", expected, line.description)
            case "families":
                let names = CategoryRules.families(list)
                XCTAssertEqual(list.map { names[$0]! }.joined(separator: "|"), expected, line.description)
            case "order": XCTAssertEqual(CategoryRules.sortedAZ(list, by: { $0 }).joined(separator: "|"), expected, line.description)
            case "moved": XCTAssertEqual(layout(movedCatalog(list)), expected, line.description)
            case "targets": XCTAssertEqual(movedCatalog(list).moveTargets(for: list[0]).joined(separator: "|"), expected, line.description)
            default: XCTFail("unknown rule \(rule)")
            }
            checked += 1
        }
        XCTAssertGreaterThan(checked, 10)
    }

    /// A catalog with one channel per group; "Group>Section" was moved there by hand.
    private func movedCatalog(_ list: [String]) -> ChannelCatalog {
        var channels: [Channel] = []
        var moved: [String: String] = [:]
        for entry in list {
            let parts = entry.split(separator: ">", omittingEmptySubsequences: false).map(String.init)
            channels.append(Channel(name: parts[0], streamUrl: "u:\(parts[0])", group: parts[0]))
            if parts.count > 1 { moved[parts[0]] = parts[1] }
        }
        return ChannelCatalog(channels, moved: moved)
    }

    private func layout(_ c: ChannelCatalog) -> String {
        c.categories(favorites: []).dropFirst(2).map { e in
            e.isSection ? e.name + ": " + c.subcategories(of: e.id).map(\.name).joined(separator: ", ") : e.name
        }.joined(separator: "|")
    }

    func testCategoriesMoveToAnotherSectionAndBack() {
        let catalog = movedCatalog(["UK · Sky Sports", "UK · NFL", "UK · Boxing", "UK · News"])
        let section = "__section:UK · Sports"
        XCTAssertTrue(catalog.canStandAlone("UK · NFL"))
        XCTAssertFalse(catalog.canStandAlone("UK · News"))

        let one = ChannelCatalog(catalog.everyChannel, moved: catalog.afterMoving("UK · Sky Sports", to: "Movies"))
        XCTAssertEqual(layout(one), "Movies: UK · Sky Sports|UK · News|UK · Sports: UK · Boxing, UK · NFL")
        XCTAssertEqual(one.channels(in: "__section:Movies", favorites: []).map(\.name), ["UK · Sky Sports"])
        XCTAssertTrue(one.isMoved("UK · Sky Sports"))
        XCTAssertFalse(one.isMoved("UK · NFL"))
        XCTAssertEqual(one.afterMoving("UK · Sky Sports", to: nil), [:])

        let all = ChannelCatalog(catalog.everyChannel, moved: catalog.afterMoving(section, to: "Sports"))
        XCTAssertEqual(layout(all), "Sports: UK · Boxing, UK · NFL, UK · Sky Sports|UK · News")
        XCTAssertEqual(all.afterMoving("__section:Sports", to: nil), [:])

        XCTAssertFalse(ChannelCatalog(catalog.everyChannel, hidden: ["__section:Movies"]).moveTargets(for: "UK · NFL").contains("Movies"))
    }

    func testCatalogFoldsGroupsIntoSectionsAndHides() {
        func ch(_ name: String, _ group: String) -> Channel { Channel(name: name, streamUrl: "u:\(name)", group: group) }
        let channels = [ch("NBC", "US Locals"), ch("ESPN", "NFL"), ch("NBA TV", "NBA"), ch("CNN", "News"), ch("Calm", "Relax")]
        let catalog = ChannelCatalog(channels)
        let top = catalog.categories(favorites: ["u:CNN"])
        // Lone groups keep their own names ("US Locals" is the only Local group); NFL and NBA make a Sports section.
        XCTAssertEqual(top.map(\.name), ["All channels", "Favorites", "News", "Relax", "Sports", "US Locals"])
        let sports = top.first { $0.name == "Sports" }!
        XCTAssertTrue(sports.isSection)
        XCTAssertEqual(sports.count, 2)
        XCTAssertEqual(catalog.subcategories(of: sports.id).map(\.name), ["NBA", "NFL"])
        XCTAssertEqual(catalog.channels(in: sports.id, favorites: []).map(\.name), ["NBA TV", "ESPN"])
        XCTAssertEqual(catalog.parent(of: "NFL")?.id, sports.id)

        // Hiding a section hides its groups' channels everywhere but Favorites.
        let hidden = ChannelCatalog(channels, hidden: [sports.id, "News"])
        XCTAssertEqual(hidden.channels.map(\.name), ["NBC", "Calm"])
        XCTAssertEqual(hidden.categories(favorites: ["u:CNN"]).map(\.name), ["All channels", "Favorites", "Relax", "US Locals"])
        XCTAssertEqual(hidden.channels(in: ChannelCategory.favorites, favorites: ["u:CNN"]).map(\.name), ["CNN"])
        XCTAssertEqual(hidden.hiddenCategories.map(\.name), ["News", "Sports"])
    }

    func testVodCatalogMergesSortsHidesAndShowsNewestFirst() {
        let d = { (t: TimeInterval) in Date(timeIntervalSince1970: t) }
        let catalog = VodCatalog(
            categories: [VodCategory(id: "1", name: "Action"), VodCategory(id: "2", name: "Action 4K"), VodCategory(id: "3", name: "Comedy"),
                         VodCategory(id: "4", name: "Adventure")],
            items: [VodItem(kind: .movie, id: "a", name: "Old", categoryId: "2", added: d(1)),
                    VodItem(kind: .movie, id: "b", name: "Undated", categoryId: "1"),
                    VodItem(kind: .movie, id: "c", name: "New", categoryId: "1", added: d(9), moreCategoryIds: ["2"]),
                    VodItem(kind: .movie, id: "d", name: "Funny", categoryId: "3", added: d(5))])
        let t = catalog.tidied(hidden: ["3"])
        XCTAssertEqual(t.categories.map(\.name), ["Action", "Adventure"])
        XCTAssertEqual(t.items.map(\.name), ["New", "Old", "Undated"])
        XCTAssertEqual(t.items[0].categoryIds, ["1"])
        XCTAssertEqual(t.items[1].categoryIds, ["1"])
        XCTAssertEqual(catalog.hiddenCategories(["3"]).map(\.name), ["Comedy"])
    }
}
