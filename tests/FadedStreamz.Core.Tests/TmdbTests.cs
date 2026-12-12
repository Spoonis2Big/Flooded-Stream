using System.Net;
using System.Text.Json;
using FadedStreamz.Core;
using Xunit;

namespace FadedStreamz.Core.Tests;

public class TmdbTests
{
    private static JsonElement Sample(string name) =>
        JsonDocument.Parse(File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "tmdb", name))).RootElement;

    [Theory]
    [InlineData("Dune", 1984, 841)]
    [InlineData("Dune", 2021, 438631)]
    [InlineData("Dune", null, 438631)]    // no year: the first with the same title
    [InlineData("Dune", 2000, null)]      // same title, wrong year: not this film
    [InlineData("Dune Part Two", 2024, 693134)]
    [InlineData("Arrival", 2016, null)]   // nothing alike
    public void Picks_the_right_search_result(string query, int? year, int? expected) =>
        Assert.Equal(expected, TmdbParser.BestMatch(Sample("search-movie.json"), query, year));

    [Theory]
    [InlineData("EN - The Office (US) HD", "The Office")]
    [InlineData("Dune (1984) 4K", "Dune")]
    [InlineData("|EN| Glory [1989]", "Glory")]
    public void Searches_for_the_clean_title(string name, string query) => Assert.Equal(query, TmdbParser.Query(name));

    [Fact]
    public void Reads_movie_details()
    {
        var info = TmdbParser.Details(Sample("movie.json"), VodKind.Movie);
        Assert.Equal(841, info.Id);
        Assert.StartsWith("In the year 10,191", info.Plot);
        Assert.Equal("Action, Science Fiction", info.Genre);
        Assert.Equal("Kyle MacLachlan, Francesca Annis, Brad Dourif, José Ferrer, Linda Hunt, Freddie Jones", info.Cast);
        Assert.Equal("David Lynch", info.Director);
        Assert.Equal("2h 17m", info.Duration);
        Assert.Equal("https://image.tmdb.org/t/p/w500/a3nDwAnKAl0jsSmsGaO.jpg", info.PosterUrl);
        Assert.Equal("https://image.tmdb.org/t/p/w1280/pCHV6BntWLO2H6wQOj4LwzAWqpa.jpg", info.BackdropUrl);
        Assert.Equal((6.2, 1984), (info.Rating, info.Year));
    }

    [Fact]
    public void Reads_series_details()
    {
        var info = TmdbParser.Details(Sample("tv.json"), VodKind.Series);
        Assert.Equal(("Comedy", "22m", 2005), (info.Genre, info.Duration, info.Year));
        Assert.Equal("Steve Carell, Rainn Wilson", info.Cast);
        Assert.Null(info.Director);    // crew directors are per episode
        Assert.Null(info.Rating);      // no votes yet
        Assert.Null(info.BackdropUrl);
    }

    [Fact]
    public void Provider_details_win_and_blanks_are_filled()
    {
        var info = TmdbParser.Details(Sample("movie.json"), VodKind.Movie);
        var filled = TmdbParser.Fill(new VodDetails(Plot: "The provider's plot", Seasons: []), info);
        Assert.Equal("The provider's plot", filled.Plot);
        Assert.Equal("David Lynch", filled.Director);
        Assert.Equal(info.PosterUrl, filled.PosterUrl);
        Assert.Same(VodDetails.None, TmdbParser.Fill(VodDetails.None, null));
    }

    [Fact]
    public async Task Looks_up_with_an_api_key_and_remembers()
    {
        var handler = new FakeTmdb();
        var client = new TmdbClient(new HttpClient(handler), " 0123456789abcdef0123456789abcdef ");
        var info = await client.FindAsync(VodKind.Movie, "EN - Dune (1984) [4K]", 1984);
        Assert.Equal("David Lynch", info?.Director);
        await client.FindAsync(VodKind.Movie, "Dune 4K", 1984); // the same search: remembered
        Assert.Equal(2, handler.Requests.Count);
        Assert.Contains("/search/movie?query=Dune&primary_release_year=1984", handler.Requests[0].RequestUri!.ToString());
        Assert.Contains("api_key=0123456789abcdef0123456789abcdef", handler.Requests[0].RequestUri!.ToString());
        Assert.Contains("/movie/841?append_to_response=credits", handler.Requests[1].RequestUri!.ToString());
        Assert.Null(handler.Requests[0].Headers.Authorization);
    }

    [Fact]
    public async Task Read_access_tokens_go_in_a_header()
    {
        var handler = new FakeTmdb();
        var token = "eyJhbGciOiJIUzI1NiJ9." + new string('x', 60);
        await new TmdbClient(new HttpClient(handler), token).FindAsync(VodKind.Series, "The Office (US)", null);
        Assert.Equal(("Bearer", token), (handler.Requests[0].Headers.Authorization!.Scheme, handler.Requests[0].Headers.Authorization!.Parameter));
        Assert.DoesNotContain("api_key", handler.Requests[0].RequestUri!.ToString());
        Assert.Contains("/tv/2316?", handler.Requests[1].RequestUri!.ToString());
    }

    [Fact]
    public async Task A_rejected_key_is_reported_and_tried_again_next_time()
    {
        var handler = new FakeTmdb { Status = HttpStatusCode.Unauthorized };
        var client = new TmdbClient(new HttpClient(handler), "wrong");
        await Assert.ThrowsAsync<TmdbKeyException>(() => client.FindAsync(VodKind.Movie, "Dune", 1984));
        handler.Status = HttpStatusCode.OK;
        Assert.NotNull(await client.FindAsync(VodKind.Movie, "Dune", 1984));
    }

    private sealed class FakeTmdb : HttpMessageHandler
    {
        public HttpStatusCode Status { get; set; } = HttpStatusCode.OK;
        public List<HttpRequestMessage> Requests { get; } = [];

        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct)
        {
            Requests.Add(request);
            var path = request.RequestUri!.AbsolutePath;
            var file = path.Contains("/search/movie") ? "search-movie.json" : path.Contains("/search/tv") ? "search-tv.json"
                : path.Contains("/movie/") ? "movie.json" : "tv.json";
            return Task.FromResult(new HttpResponseMessage(Status)
            {
                Content = new StringContent(File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "tmdb", file))),
            });
        }
    }
}
