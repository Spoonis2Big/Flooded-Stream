using System.Text.Json;
using FadedStreamz.Core;

namespace FadedStreamz.Core.Tests;

public class XtreamAccountParseTests
{
    [Fact]
    public void Recognises_playlist_urls_and_round_trips()
    {
        Assert.True(XtreamAccount.TryParse("http://host.tv:8080/get.php?username=me&password=p%26ss&type=m3u_plus&output=ts", out var a));
        Assert.Equal(new XtreamAccount("http://host.tv:8080", "me", "p&ss"), a);
        Assert.Equal("http://host.tv:8080/movie/me/p%26ss/42.mkv", a.MovieUrl("42", "mkv"));
        Assert.Equal("http://host.tv:8080/player_api.php?username=me&password=p%26ss&action=get_series", a.ApiUrl("get_series"));
    }

    [Theory]
    [InlineData("http://host/playlist.m3u")]
    [InlineData("http://host/get.php?username=me")]
    [InlineData(@"C:\lists\get.php")]
    [InlineData("")]
    public void Rejects_other_sources(string url) => Assert.False(XtreamAccount.TryParse(url, out _));
}

public class XtreamParserTests
{
    private static readonly XtreamAccount Account = new("http://h", "u", "p");
    private static JsonElement Json(string s) => JsonDocument.Parse(s).RootElement;

    [Fact]
    public void Parses_categories_and_movies_with_mixed_types()
    {
        var cats = XtreamParser.Categories(Json("""[{"category_id":"7","category_name":"Action","parent_id":0},{"category_id":8}]"""));
        Assert.Equal([new VodCategory("7", "Action"), new VodCategory("8", "Other")], cats);

        var movies = XtreamParser.Movies(Json("""
            [{"num":1,"name":"Big Movie (2019)","stream_id":101,"stream_icon":"http://img/1.jpg","rating":"7.4",
              "added":"1700000000","category_id":"7","container_extension":"mkv"},
             {"name":"No id"},
             {"name":"Plain","stream_id":"102","stream_icon":"","rating":"","category_id":null}]
            """), Account);

        Assert.Equal(2, movies.Count);
        var m = movies[0];
        Assert.Equal(("101", "Big Movie", "http://img/1.jpg", "7", 7.4, 2019),
                     (m.Id, m.Name, m.PosterUrl, m.CategoryId, m.Rating, m.Year));
        Assert.Equal("http://h/movie/u/p/101.mkv", m.StreamUrl);
        Assert.Equal(DateTimeOffset.FromUnixTimeSeconds(1700000000), m.Added);
        Assert.Null(movies[1].PosterUrl);
        Assert.Null(movies[1].Rating);
        Assert.Equal("http://h/movie/u/p/102.mp4", movies[1].StreamUrl);
    }

    [Fact]
    public void Parses_movie_details()
    {
        var d = XtreamParser.MovieDetails(Json("""
            {"info":{"plot":"A plot.","genre":"Drama","cast":"A, B","director":"C","duration":"01:45:00",
                     "releasedate":"2019-05-01","backdrop_path":["http://img/bd.jpg"]},
             "movie_data":{"stream_id":101}}
            """));
        Assert.Equal(("A plot.", "Drama", "A, B", "C", "01:45:00", "http://img/bd.jpg"),
                     (d.Plot, d.Genre, d.Cast, d.Director, d.Duration, d.BackdropUrl));
        Assert.Equal(VodDetails.None, XtreamParser.MovieDetails(Json("""{"info":[]}""")));
    }

    [Fact]
    public void Parses_series_with_object_or_array_episodes()
    {
        const string asObject = """
            {"seasons":[{"season_number":1,"name":"Pilot season"}],
             "info":{"name":"Show","plot":"Show plot","backdrop_path":"http://img/b.jpg"},
             "episodes":{"2":[{"id":"22","episode_num":"1","title":"Two-one","container_extension":"mp4","season":2,"info":{"duration":"00:42:00"}}],
                         "1":[{"id":"12","episode_num":2,"title":"One-two","season":1,"container_extension":"mkv","info":[]},
                              {"id":"11","episode_num":1,"title":"One-one","season":1,"container_extension":"mkv"}]}}
            """;
        var d = XtreamParser.SeriesDetails(Json(asObject), Account);

        Assert.Equal("Show plot", d.Plot);
        Assert.Equal("http://img/b.jpg", d.BackdropUrl);
        Assert.NotNull(d.Seasons);
        Assert.Equal([1, 2], d.Seasons.Select(s => s.Number));
        Assert.Equal("Pilot season", d.Seasons[0].Name);
        Assert.Equal("Season 2", d.Seasons[1].Name);
        Assert.Equal(["One-one", "One-two"], d.Seasons[0].Episodes.Select(e => e.Title));
        Assert.Equal("http://h/series/u/p/11.mkv", d.Seasons[0].Episodes[0].StreamUrl);
        Assert.Equal("S02E01", d.Seasons[1].Episodes[0].Label);
        Assert.Equal("00:42:00", d.Seasons[1].Episodes[0].Duration);

        const string asArray = """{"episodes":[[{"id":"1","episode_num":1,"season":1,"title":"E1"}]]}""";
        Assert.Single(XtreamParser.SeriesDetails(Json(asArray), Account).Seasons!);
    }
}

public class PlaylistLibraryTests
{
    [Fact]
    public async Task Splits_live_movies_and_series_and_groups_episodes()
    {
        var channels = new[]
        {
            new Channel("News", "http://h/live/u/p/1.ts", "News"),
            new Channel("Plain stream", "http://h/u/p/2"),
            new Channel("Some Film (2021)", "http://h/movie/u/p/3.mkv", "Movies EN", "http://img/3.jpg"),
            new Channel("Great Show S01 E02 The Second", "http://h/series/u/p/5.mkv", "Series EN"),
            new Channel("Great Show S01E01", "http://h/series/u/p/4.mkv", "Series EN", "http://img/show.jpg"),
            new Channel("Great Show - S02E01", "http://h/series/u/p/6.mkv", "Series EN"),
            new Channel("Other Show", "http://h/series/u/p/7.mkv", "Series EN"),
        };

        var (live, library) = PlaylistLibrary.Split(channels);

        Assert.Equal(["News", "Plain stream"], live.Select(c => c.Name));

        var movies = await library.LoadAsync(VodKind.Movie);
        var film = Assert.Single(movies.Items);
        Assert.Equal((2021, "Movies EN", "http://h/movie/u/p/3.mkv"), (film.Year, film.CategoryId, film.StreamUrl));
        Assert.Equal([new VodCategory("Movies EN", "Movies EN")], movies.Categories);

        var series = await library.LoadAsync(VodKind.Series);
        Assert.Equal(["Great Show", "Other Show"], series.Items.Select(s => s.Name));

        var details = await library.GetDetailsAsync(series.Items[0]);
        Assert.NotNull(details.Seasons);
        Assert.Equal([1, 2], details.Seasons.Select(s => s.Number));
        Assert.Equal(["S01E01", "S01E02"], details.Seasons[0].Episodes.Select(e => e.Label));
        Assert.Equal("The Second", details.Seasons[0].Episodes[1].Title);
    }

    [Theory]
    [InlineData("Show.Name.S03E10.Finale", "Show.Name", 3, 10)]
    [InlineData("Show: s1 e5", "Show", 1, 5)]
    [InlineData("Just A Name", "Just A Name", 1, 0)]
    public void ParseEpisode_handles_common_patterns(string name, string show, int season, int episode)
    {
        var p = PlaylistLibrary.ParseEpisode(name);
        Assert.Equal((show, season, episode), (p.Show, p.Season, p.Episode));
    }
}
