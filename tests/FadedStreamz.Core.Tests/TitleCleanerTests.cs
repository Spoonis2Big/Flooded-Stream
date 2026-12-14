using FadedStreamz.Core;

namespace FadedStreamz.Core.Tests;

public class TitleCleanerTests
{
    /// <summary>The cases in samples/title-cleaner-cases.tsv, which the Android and Roku tests check too.</summary>
    public static IEnumerable<object?[]> SharedCases() =>
        File.ReadAllLines(Path.Combine(AppContext.BaseDirectory, "title-cleaner-cases.tsv"))
            .Where(l => l.Length > 0 && !l.StartsWith('#'))
            .Select(l => l.Split('\t'))
            .Select(f => new object?[] { f[0], f[1], Empty(f[2]), Empty(f[3]), Empty(f[4]) });

    private static string? Empty(string s) => s.Length == 0 ? null : s;

    [Theory]
    [MemberData(nameof(SharedCases))]
    public void Cleans_provider_names(string raw, string title, string? quality, string? year, string? country)
    {
        var c = TitleCleaner.Clean(raw);
        Assert.Equal((title, quality, year, country), (c.Title, c.Quality, c.Year?.ToString(), c.Country));
    }

    [Fact]
    public void Display_keeps_the_quality()
    {
        Assert.Equal("ESPN HD", TitleCleaner.Clean("|US| ESPN ᴴᴰ").Display);
        Assert.Equal("ESPN", TitleCleaner.Clean("US: ESPN").Display);
        Assert.Equal("Sky Cinema 4K", TitleCleaner.Clean("Sky Cinema [HD] 4K").Display); // the best one wins
    }

    [Fact]
    public void Groups_from_one_country_lose_the_prefix()
    {
        var groups = TitleCleaner.CleanGroups(["|US| SPORTS ᴴᴰ", "US: NEWS", "US| NFL GAME PASS", "Kids & Family", null]);
        Assert.Equal("Sports HD", groups["|US| SPORTS ᴴᴰ"]);
        Assert.Equal("News", groups["US: NEWS"]);
        Assert.Equal("NFL Game Pass", groups["US| NFL GAME PASS"]);
        Assert.Equal("Kids & Family", groups["Kids & Family"]);
    }

    [Fact]
    public void Groups_from_several_countries_keep_it()
    {
        var groups = TitleCleaner.CleanGroups(["|US| SPORTS", "|UK| SPORTS", "ESPN+ EVENTS", "|AR|"]);
        Assert.Equal("US · Sports", groups["|US| SPORTS"]);
        Assert.Equal("UK · Sports", groups["|UK| SPORTS"]);
        Assert.Equal("ESPN+ Events", groups["ESPN+ EVENTS"]);
        Assert.Equal("AR", groups["|AR|"]);
    }

    [Theory]
    [InlineData("CBS 9 LOS ANGELES CA (KCAL)", "CBS 9 Los Angeles CA (KCAL)")]
    [InlineData("LIVE EVENT 20 - NO EVENT", "Live Event 20 - No Event")]
    [InlineData("KF SOPOTI VS. KS BURRELI", "KF Sopoti vs. KS Burreli")]
    [InlineData("BEIN SPORT 8 4K", "beIN Sport 8 4K")]
    [InlineData("NETFLIX SCI-FI", "Netflix Sci-Fi")]
    [InlineData("DON'T STOP", "Don't Stop")]
    [InlineData("ABC30 FRESNO", "ABC30 Fresno")]
    [InlineData("HBO Max", "HBO Max")] // has small letters: left alone
    [InlineData("القناة", "القناة")]
    public void Fixes_shouting(string name, string expected) => Assert.Equal(expected, TitleCleaner.FixCaps(name));

    [Fact]
    public void Live_tv_movies_and_series_groups_are_tidied_separately()
    {
        var channels = M3uParser.Parse("""
            #EXTM3U
            #EXTINF:-1 group-title="US| SPORTS",US| NBC SPORTS CHICAGO
            http://h/u/p/1
            #EXTINF:-1 group-title="UK| SPORTS",UK| SKY SPORTS F1 FHD
            http://h/u/p/2
            #EXTINF:-1 group-title="|EN| ACTION/THRILLER",EN - The November Man (2014)
            http://h/movie/u/p/3.mkv
            """);
        Assert.Equal(("NBC Sports Chicago", "US · Sports"), (channels[0].Name, channels[0].Group));
        Assert.Equal(("Sky Sports F1 FHD", "UK · Sports"), (channels[1].Name, channels[1].Group));
        Assert.Equal(("The November Man", "Action/Thriller"), (channels[2].Name, channels[2].Group)); // movie names keep their case
    }

    [Theory]
    [InlineData("Great Show - S01E02 - Pilot", 2, "Pilot")]
    [InlineData("EN - Great Show S01E03", 3, "Episode 3")]
    [InlineData("The One Where It Ends", 4, "The One Where It Ends")]
    [InlineData(null, 5, "Episode 5")]
    public void Episode_titles_lose_the_show_name(string? raw, int number, string expected) =>
        Assert.Equal(expected, TitleCleaner.EpisodeTitle(raw, number));

    [Fact]
    public void Playlist_names_are_cleaned_and_the_original_kept_for_the_guide()
    {
        var channels = M3uParser.Parse("""
            #EXTM3U
            #EXTINF:-1 group-title="|US| NEWS ★",|US| CNN ᴴᴰ
            http://h/live/u/p/1.ts
            #EXTINF:-1 tvg-id="bbc1.uk" group-title="|US| NEWS ★",BBC One
            http://h/live/u/p/2.ts
            """);

        Assert.Equal(("CNN HD", "News"), (channels[0].Name, channels[0].Group));
        Assert.Equal("|US| CNN ᴴᴰ", channels[0].EpgKey); // guides list channels under the provider's name
        Assert.Equal(("BBC One", null, "bbc1.uk"), (channels[1].Name, channels[1].RawName, channels[1].EpgKey));
    }

    [Fact]
    public async Task Playlist_episodes_group_into_one_show_whatever_the_tags()
    {
        var (_, library) = PlaylistLibrary.Split(M3uParser.Parse("""
            #EXTM3U
            #EXTINF:-1 group-title="Series",EN - Great Show (2019) S01E01 Pilot
            http://h/series/u/p/1.mkv
            #EXTINF:-1 group-title="Series",|EN| Great Show S01E02 [HD]
            http://h/series/u/p/2.mkv
            #EXTINF:-1 group-title="Movies",EN - Some Film (2021) [4K]
            http://h/movie/u/p/3.mkv
            """));

        var series = await library.LoadAsync(VodKind.Series);
        var show = Assert.Single(series.Items);
        Assert.Equal(("Great Show", 2019), (show.Name, show.Year));
        var episodes = (await library.GetDetailsAsync(show)).Seasons![0].Episodes;
        Assert.Equal(["Pilot", "Episode 2"], episodes.Select(e => e.Title));

        var film = Assert.Single((await library.LoadAsync(VodKind.Movie)).Items);
        Assert.Equal(("Some Film 4K", 2021), (film.Name, film.Year));
    }
}
