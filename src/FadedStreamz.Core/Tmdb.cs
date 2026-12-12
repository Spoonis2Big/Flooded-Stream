using System.Collections.Concurrent;
using System.Globalization;
using System.Net;
using System.Net.Http.Headers;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace FadedStreamz.Core;

/// <summary>What TMDB knows about a movie or series. Any field can be missing.</summary>
public sealed record TmdbInfo(
    int Id,
    string? Plot = null,
    string? Genre = null,
    string? Cast = null,
    string? Director = null,
    string? Duration = null,
    string? ReleaseDate = null,
    string? PosterUrl = null,
    string? BackdropUrl = null,
    double? Rating = null,
    int? Year = null);

/// <summary>
/// Looks movies and series up on The Movie Database (themoviedb.org) with the user's own free API key.
/// Either kind of key works: the short "API key" or the long "API read access token".
/// Lookups are remembered for as long as the app runs.
/// </summary>
public sealed class TmdbClient(HttpClient http, string key, string language = "en-US")
{
    private const string Api = "https://api.themoviedb.org/3";
    private readonly ConcurrentDictionary<string, Task<TmdbInfo?>> _cache = new();

    public string Key { get; } = key.Trim();

    /// <summary>Finds the best match for a title from the provider, or null when TMDB has no convincing one.</summary>
    public Task<TmdbInfo?> FindAsync(VodKind kind, string name, int? year, CancellationToken ct = default)
    {
        var query = TmdbParser.Query(name);
        if (query.Length == 0) return Task.FromResult<TmdbInfo?>(null);
        return _cache.GetOrAdd($"{kind}|{query}|{year}", cacheKey => RememberAsync(cacheKey, kind, query, year)).WaitAsync(ct);
    }

    /// <summary>Found and not-found are remembered; a failure (no connection, a bad key) is tried again next time.</summary>
    private async Task<TmdbInfo?> RememberAsync(string cacheKey, VodKind kind, string query, int? year)
    {
        await Task.Yield(); // so the task is in the cache before it can fail
        try
        {
            return await LookUpAsync(kind, query, year);
        }
        catch
        {
            _cache.TryRemove(cacheKey, out _);
            throw;
        }
    }

    private async Task<TmdbInfo?> LookUpAsync(VodKind kind, string query, int? year)
    {
        var type = kind == VodKind.Movie ? "movie" : "tv";
        var yearParam = kind == VodKind.Movie ? "primary_release_year" : "first_air_date_year";
        int? id = null;
        if (year is not null)
        {
            using var dated = await GetAsync($"/search/{type}?query={Uri.EscapeDataString(query)}&{yearParam}={year}");
            id = TmdbParser.BestMatch(dated.RootElement, query, year);
        }
        if (id is null)
        {
            using var any = await GetAsync($"/search/{type}?query={Uri.EscapeDataString(query)}");
            id = TmdbParser.BestMatch(any.RootElement, query, year);
        }
        if (id is null) return null;

        using var details = await GetAsync($"/{type}/{id}?append_to_response=credits");
        return TmdbParser.Details(details.RootElement, kind);
    }

    private async Task<JsonDocument> GetAsync(string path)
    {
        var url = $"{Api}{path}{(path.Contains('?') ? '&' : '?')}language={Uri.EscapeDataString(language)}";
        if (!IsReadToken(Key)) url += $"&api_key={Uri.EscapeDataString(Key)}";
        using var request = new HttpRequestMessage(HttpMethod.Get, url);
        if (IsReadToken(Key)) request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", Key);
        using var response = await http.SendAsync(request);
        if (response.StatusCode == HttpStatusCode.Unauthorized)
            throw new TmdbKeyException("TMDB didn't accept the API key. Check it in settings (⚙).");
        response.EnsureSuccessStatusCode();
        await using var stream = await response.Content.ReadAsStreamAsync();
        return await JsonDocument.ParseAsync(stream);
    }

    /// <summary>The "API read access token" is a long JWT ("eyJ…"); the "API key" is 32 hex characters.</summary>
    public static bool IsReadToken(string key) => key.Length > 40 && key.StartsWith("eyJ", StringComparison.Ordinal);
}

public sealed class TmdbKeyException(string message) : Exception(message);

/// <summary>Reads TMDB responses. Kept apart from <see cref="TmdbClient"/> so it can be tested without a network.</summary>
public static partial class TmdbParser
{
    public const string ImageBase = "https://image.tmdb.org/t/p/";

    [GeneratedRegex(@"\s*[\(\[][A-Za-z]{2,3}[\)\]]\s*$")]
    private static partial Regex CountrySuffix();

    /// <summary>What to search for: the cleaned title without quality, year or country ("The Office (US) HD" → "The Office").</summary>
    public static string Query(string name) => CountrySuffix().Replace(TitleCleaner.Clean(name).Title, "").Trim();

    /// <summary>
    /// Picks a search result: the first whose title (or original title) is the same as the query, preferring the
    /// right year. With no title match, a result of the right year in the top three will do. Otherwise none:
    /// showing nothing is better than showing another film's plot.
    /// </summary>
    public static int? BestMatch(JsonElement search, string query, int? year)
    {
        if (!search.TryGetProperty("results", out var results) || results.ValueKind != JsonValueKind.Array) return null;
        var key = Duplicates.Key(query);
        int? best = null;
        var bestScore = 0;
        var index = 0;
        foreach (var r in results.EnumerateArray())
        {
            if (Int(r, "id") is not { } id) continue;
            var sameTitle = new[] { "title", "name", "original_title", "original_name" }
                .Any(p => Str(r, p) is { } t && Duplicates.Key(t) == key);
            var resultYear = YearOf(Str(r, "release_date") ?? Str(r, "first_air_date"));
            var yearScore = year is null || resultYear is null ? 0 : Math.Abs(year.Value - resultYear.Value) switch
            {
                0 => 2,
                1 => 1,
                _ => -10,
            };
            var score = sameTitle ? 3 + yearScore : yearScore == 2 && index < 3 ? 1 : 0;
            if (score > bestScore)
            {
                (best, bestScore) = (id, score);
                if (score >= 5) break;
            }
            index++;
        }
        return best;
    }

    public static TmdbInfo Details(JsonElement d, VodKind kind)
    {
        var genres = Names(d, "genres");
        var cast = d.TryGetProperty("credits", out var credits) ? Names(credits, "cast", 6) : [];
        var directors = kind == VodKind.Movie && credits.ValueKind == JsonValueKind.Object && credits.TryGetProperty("crew", out var crew) && crew.ValueKind == JsonValueKind.Array
            ? crew.EnumerateArray().Where(c => Str(c, "job") == "Director").Select(c => Str(c, "name")).OfType<string>().Distinct().ToList()
            : [];
        var minutes = kind == VodKind.Movie ? Int(d, "runtime")
            : d.TryGetProperty("episode_run_time", out var times) && times.ValueKind == JsonValueKind.Array && times.GetArrayLength() > 0 && times[0].TryGetInt32(out var t) ? t : null;
        var date = Str(d, kind == VodKind.Movie ? "release_date" : "first_air_date");
        var votes = Int(d, "vote_count") ?? 0;
        var rating = votes > 0 && d.TryGetProperty("vote_average", out var v) && v.TryGetDouble(out var r) && r > 0 ? Math.Round(r, 1) : (double?)null;
        return new TmdbInfo(
            Int(d, "id") ?? 0,
            Plot: Str(d, "overview"),
            Genre: genres.Count > 0 ? string.Join(", ", genres) : null,
            Cast: cast.Count > 0 ? string.Join(", ", cast) : null,
            Director: directors.Count > 0 ? string.Join(", ", directors) : null,
            Duration: minutes is > 0 ? Minutes(minutes.Value) : null,
            ReleaseDate: date,
            PosterUrl: Image(Str(d, "poster_path"), "w500"),
            BackdropUrl: Image(Str(d, "backdrop_path"), "w1280"),
            Rating: rating,
            Year: YearOf(date));
    }

    /// <summary>The provider's details, with the blanks filled in from TMDB. The provider's own values win.</summary>
    public static VodDetails Fill(VodDetails details, TmdbInfo? info) => info is null ? details : details with
    {
        Plot = details.Plot ?? info.Plot,
        Genre = details.Genre ?? info.Genre,
        Cast = details.Cast ?? info.Cast,
        Director = details.Director ?? info.Director,
        Duration = details.Duration ?? info.Duration,
        ReleaseDate = details.ReleaseDate ?? info.ReleaseDate,
        BackdropUrl = details.BackdropUrl ?? info.BackdropUrl,
        PosterUrl = details.PosterUrl ?? info.PosterUrl,
        Rating = details.Rating ?? info.Rating,
        Year = details.Year ?? info.Year,
    };

    /// <summary>"1h 52m", "45m".</summary>
    public static string Minutes(int minutes) => minutes >= 60 ? $"{minutes / 60}h {minutes % 60:00}m" : $"{minutes}m";

    private static string? Image(string? path, string size) => string.IsNullOrEmpty(path) ? null : ImageBase + size + path;

    private static int? YearOf(string? date) =>
        date is { Length: >= 4 } && int.TryParse(date.AsSpan(0, 4), NumberStyles.None, CultureInfo.InvariantCulture, out var y) && y > 1800 ? y : null;

    private static List<string> Names(JsonElement e, string property, int max = int.MaxValue) =>
        e.ValueKind == JsonValueKind.Object && e.TryGetProperty(property, out var list) && list.ValueKind == JsonValueKind.Array
            ? list.EnumerateArray().Select(x => Str(x, "name")).OfType<string>().Take(max).ToList()
            : [];

    private static string? Str(JsonElement e, string name) =>
        e.ValueKind == JsonValueKind.Object && e.TryGetProperty(name, out var v) && v.ValueKind == JsonValueKind.String
        && v.GetString() is { Length: > 0 } s ? s.Trim() : null;

    private static int? Int(JsonElement e, string name) =>
        e.ValueKind == JsonValueKind.Object && e.TryGetProperty(name, out var v) && v.ValueKind == JsonValueKind.Number && v.TryGetInt32(out var i) ? i : null;
}
