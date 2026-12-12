using System.Globalization;
using System.Text.Json;

namespace FadedStreamz.Core;

/// <summary>Movies and series from an Xtream Codes account's player_api.php.</summary>
public sealed class XtreamLibrary(HttpClient http, XtreamAccount account) : IVodLibrary
{
    public async Task<VodCatalog> LoadAsync(VodKind kind, CancellationToken ct = default)
    {
        var (categoriesAction, itemsAction) = kind == VodKind.Movie
            ? ("get_vod_categories", "get_vod_streams")
            : ("get_series_categories", "get_series");

        var categoriesTask = GetJsonAsync(account.ApiUrl(categoriesAction), ct);
        var itemsTask = GetJsonAsync(account.ApiUrl(itemsAction), ct);
        using var categories = await categoriesTask;
        using var items = await itemsTask;

        return new VodCatalog(
            XtreamParser.Categories(categories.RootElement),
            Duplicates.MergeVod(kind == VodKind.Movie
                ? XtreamParser.Movies(items.RootElement, account)
                : XtreamParser.Series(items.RootElement)));
    }

    public async Task<VodDetails> GetDetailsAsync(VodItem item, CancellationToken ct = default)
    {
        if (item.Kind == VodKind.Movie)
        {
            using var doc = await GetJsonAsync(account.ApiUrl("get_vod_info", $"&vod_id={Uri.EscapeDataString(item.Id)}"), ct);
            return XtreamParser.MovieDetails(doc.RootElement);
        }

        // A merged series lists its other versions' ids: use the first one that has episodes.
        VodDetails? first = null;
        foreach (var id in (IEnumerable<string>)[item.Id, .. item.Alternates ?? []])
        {
            try
            {
                using var series = await GetJsonAsync(account.ApiUrl("get_series_info", $"&series_id={Uri.EscapeDataString(id)}"), ct);
                var details = XtreamParser.SeriesDetails(series.RootElement, account);
                if (details.Seasons is { Count: > 0 }) return details;
                first ??= details;
            }
            catch (Exception) when (id != item.Id && !ct.IsCancellationRequested) { } // a backup version failed: keep what we have
        }
        return first ?? VodDetails.None;
    }

    private async Task<JsonDocument> GetJsonAsync(string url, CancellationToken ct)
    {
        await using var stream = await http.GetStreamAsync(url, ct);
        return await JsonDocument.ParseAsync(stream, cancellationToken: ct);
    }
}

/// <summary>
/// Parses Xtream API responses. Panels differ a lot (numbers sent as strings, "" instead of null,
/// arrays instead of objects), so every read is defensive.
/// </summary>
public static class XtreamParser
{
    public static List<VodCategory> Categories(JsonElement root)
    {
        var categories = Array(root)
            .Select(c => (Id: Str(c, "category_id"), Name: Str(c, "category_name") ?? "Other"))
            .Where(c => c.Id is not null)
            .ToList();
        var names = TitleCleaner.CleanGroups(categories.Select(c => c.Name));
        return categories.Select(c => new VodCategory(c.Id!, names[c.Name])).ToList();
    }

    public static List<VodItem> Movies(JsonElement root, XtreamAccount account) =>
        Array(root)
            .Select(m =>
            {
                var id = Str(m, "stream_id");
                if (id is null) return null;
                var name = Str(m, "name") ?? "Untitled";
                var clean = TitleCleaner.Clean(name);
                return new VodItem(VodKind.Movie, id, clean.Display,
                    PosterUrl: Url(Str(m, "stream_icon", "cover")),
                    CategoryId: Str(m, "category_id"),
                    Rating: Num(m, "rating"),
                    Year: VodText.Year(name, Str(m, "year", "releaseDate", "releasedate")) ?? clean.Year,
                    Added: Unix(m, "added"),
                    StreamUrl: account.MovieUrl(id, Str(m, "container_extension")));
            })
            .OfType<VodItem>()
            .ToList();

    public static List<VodItem> Series(JsonElement root) =>
        Array(root)
            .Select(s =>
            {
                var id = Str(s, "series_id");
                if (id is null) return null;
                var name = Str(s, "name") ?? "Untitled";
                var clean = TitleCleaner.Clean(name);
                return new VodItem(VodKind.Series, id, clean.Display,
                    PosterUrl: Url(Str(s, "cover", "stream_icon")),
                    CategoryId: Str(s, "category_id"),
                    Rating: Num(s, "rating"),
                    Year: VodText.Year(name, Str(s, "releaseDate", "release_date", "year")) ?? clean.Year,
                    Added: Unix(s, "last_modified", "added"));
            })
            .OfType<VodItem>()
            .ToList();

    public static VodDetails MovieDetails(JsonElement root)
    {
        var info = Obj(root, "info");
        if (info is not { ValueKind: JsonValueKind.Object } i) return VodDetails.None; // some panels send "info": []
        return new VodDetails(
            Plot: Str(i, "plot", "description"),
            Genre: Str(i, "genre"),
            Cast: Str(i, "cast", "actors"),
            Director: Str(i, "director"),
            Duration: Str(i, "duration"),
            ReleaseDate: Str(i, "releasedate", "release_date", "releaseDate"),
            BackdropUrl: Url(FirstOf(i, "backdrop_path") ?? Str(i, "movie_image", "cover_big")));
    }

    public static VodDetails SeriesDetails(JsonElement root, XtreamAccount account)
    {
        var info = Obj(root, "info") is { ValueKind: JsonValueKind.Object } o ? o : (JsonElement?)null;
        var seasonNames = Array(Obj(root, "seasons") ?? default)
            .Select(s => (Number: (int?)Num(s, "season_number"), Name: Str(s, "name")))
            .Where(s => s.Number is not null)
            .GroupBy(s => s.Number!.Value)
            .ToDictionary(g => g.Key, g => g.First().Name);

        // "episodes" is usually { "1": [...], "2": [...] } but some panels send [[...], [...]].
        var episodeLists = new List<JsonElement>();
        if (Obj(root, "episodes") is { } eps)
        {
            if (eps.ValueKind == JsonValueKind.Object) episodeLists.AddRange(eps.EnumerateObject().Select(p => p.Value));
            else if (eps.ValueKind == JsonValueKind.Array) episodeLists.AddRange(eps.EnumerateArray());
        }

        var episodes = episodeLists.SelectMany(Array).Select(e =>
        {
            var id = Str(e, "id");
            if (id is null) return null;
            var epInfo = Obj(e, "info");
            var season = (int)(Num(e, "season") ?? 1);
            var number = (int)(Num(e, "episode_num") ?? 0);
            return new Episode(id, season, number,
                Title: TitleCleaner.EpisodeTitle(Str(e, "title"), number),
                StreamUrl: account.EpisodeUrl(id, Str(e, "container_extension")),
                Plot: epInfo is { } p1 ? Str(p1, "plot") : null,
                Duration: epInfo is { } p2 ? Str(p2, "duration") : null,
                ImageUrl: epInfo is { } p3 ? Url(Str(p3, "movie_image")) : null);
        }).OfType<Episode>();

        var seasons = episodes
            .GroupBy(e => e.Season)
            .OrderBy(g => g.Key)
            .Select(g => new Season(g.Key,
                seasonNames.TryGetValue(g.Key, out var n) && !string.IsNullOrWhiteSpace(n) ? n! : $"Season {g.Key}",
                g.OrderBy(e => e.Number).ToList()))
            .ToList();

        return new VodDetails(
            Plot: info is { } i1 ? Str(i1, "plot") : null,
            Genre: info is { } i2 ? Str(i2, "genre") : null,
            Cast: info is { } i3 ? Str(i3, "cast") : null,
            Director: info is { } i4 ? Str(i4, "director") : null,
            ReleaseDate: info is { } i5 ? Str(i5, "releaseDate", "release_date") : null,
            BackdropUrl: info is { } i6 ? Url(FirstOf(i6, "backdrop_path") ?? Str(i6, "cover")) : null,
            Seasons: seasons);
    }

    // ---------- tolerant JSON helpers ----------

    private static IEnumerable<JsonElement> Array(JsonElement e) =>
        e.ValueKind == JsonValueKind.Array ? e.EnumerateArray() : [];

    private static JsonElement? Obj(JsonElement e, string name) =>
        e.ValueKind == JsonValueKind.Object && e.TryGetProperty(name, out var v) && v.ValueKind is JsonValueKind.Object or JsonValueKind.Array
            ? v : null;

    private static string? Str(JsonElement e, params string[] names)
    {
        if (e.ValueKind != JsonValueKind.Object) return null;
        foreach (var name in names)
        {
            if (!e.TryGetProperty(name, out var v)) continue;
            var s = v.ValueKind switch
            {
                JsonValueKind.String => v.GetString(),
                JsonValueKind.Number => v.GetRawText(),
                _ => null,
            };
            if (!string.IsNullOrWhiteSpace(s)) return s.Trim();
        }
        return null;
    }

    private static double? Num(JsonElement e, string name) =>
        double.TryParse(Str(e, name), NumberStyles.Float, CultureInfo.InvariantCulture, out var d) ? d : null;

    private static DateTimeOffset? Unix(JsonElement e, params string[] names) =>
        long.TryParse(Str(e, names), out var s) && s > 0 ? DateTimeOffset.FromUnixTimeSeconds(s) : null;

    /// <summary>backdrop_path is an array of URLs on most panels, a plain string on some.</summary>
    private static string? FirstOf(JsonElement e, string name)
    {
        if (e.ValueKind != JsonValueKind.Object || !e.TryGetProperty(name, out var v)) return null;
        if (v.ValueKind == JsonValueKind.Array)
            return v.EnumerateArray().Where(x => x.ValueKind == JsonValueKind.String).Select(x => x.GetString()).FirstOrDefault(s => !string.IsNullOrWhiteSpace(s));
        return v.ValueKind == JsonValueKind.String ? v.GetString() : null;
    }

    private static string? Url(string? s) =>
        Uri.TryCreate(s, UriKind.Absolute, out var u) && u.Scheme is "http" or "https" ? s : null;
}
