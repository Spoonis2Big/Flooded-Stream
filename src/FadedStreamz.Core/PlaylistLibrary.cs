using System.Text.RegularExpressions;

namespace FadedStreamz.Core;

/// <summary>
/// Movies and series found inside an M3U playlist. Xtream-style playlists put on-demand entries at
/// …/movie/… and …/series/… URLs; episodes are grouped into shows by "S01E02"-style names.
/// </summary>
public sealed partial class PlaylistLibrary : IVodLibrary
{
    [GeneratedRegex(@"^(?<show>.+?)[\s._\-:]*S(?<s>\d{1,2})[\s._\-]*E(?<e>\d{1,3})\b[\s._\-:]*(?<title>.*)$", RegexOptions.IgnoreCase)]
    private static partial Regex EpisodePattern();

    private readonly List<Channel> _movies;
    private readonly List<Channel> _episodes;
    private Dictionary<string, List<Episode>>? _episodesByShow;

    public PlaylistLibrary(IEnumerable<Channel> movies, IEnumerable<Channel> episodes)
    {
        _movies = movies.ToList();
        _episodes = episodes.ToList();
    }

    public bool IsEmpty => _movies.Count == 0 && _episodes.Count == 0;

    /// <summary>Splits a playlist into live channels and on-demand entries. Live channels listed twice are merged.</summary>
    public static (List<Channel> Live, PlaylistLibrary Library) Split(IEnumerable<Channel> channels)
    {
        var live = new List<Channel>();
        var movies = new List<Channel>();
        var episodes = new List<Channel>();
        foreach (var c in channels)
        {
            switch (Classify(c.StreamUrl))
            {
                case VodKind.Movie: movies.Add(c); break;
                case VodKind.Series: episodes.Add(c); break;
                default: live.Add(c); break;
            }
        }
        return (Duplicates.MergeChannels(live), new PlaylistLibrary(movies, episodes));
    }

    public static VodKind? Classify(string url)
    {
        if (!Uri.TryCreate(url, UriKind.Absolute, out var uri)) return null;
        var path = uri.AbsolutePath;
        if (path.Contains("/movie/", StringComparison.OrdinalIgnoreCase)) return VodKind.Movie;
        if (path.Contains("/series/", StringComparison.OrdinalIgnoreCase)) return VodKind.Series;
        return null;
    }

    public Task<VodCatalog> LoadAsync(VodKind kind, CancellationToken ct = default) =>
        Task.FromResult(kind == VodKind.Movie ? MovieCatalog() : SeriesCatalog());

    public Task<VodDetails> GetDetailsAsync(VodItem item, CancellationToken ct = default)
    {
        if (item.Kind == VodKind.Movie) return Task.FromResult(VodDetails.None);

        var seasons = EpisodesByShow().TryGetValue(item.Id, out var eps)
            ? eps.GroupBy(e => e.Season).OrderBy(g => g.Key)
                .Select(g => new Season(g.Key, $"Season {g.Key}", g.OrderBy(e => e.Number).ToList())).ToList()
            : [];
        return Task.FromResult(new VodDetails(Seasons: seasons));
    }

    private VodCatalog MovieCatalog()
    {
        var items = _movies.Select(m => new VodItem(VodKind.Movie, m.StreamUrl, m.Name, m.LogoUrl, m.Group,
            Year: TitleCleaner.Clean(m.OriginalName).Year ?? VodText.Year(m.OriginalName), StreamUrl: m.StreamUrl)).ToList();
        return new VodCatalog(CategoriesOf(_movies), Duplicates.MergeVod(items));
    }

    private VodCatalog SeriesCatalog()
    {
        var shows = _episodes
            .GroupBy(e => ShowKey(e))
            .Select(g =>
            {
                var first = g.First();
                var clean = TitleCleaner.Clean(first.OriginalName);
                var groups = g.Select(e => e.Group).OfType<string>().Distinct().Where(x => x != first.Group).ToList();
                return new VodItem(VodKind.Series, g.Key, ParseEpisode(clean.Title).Show, first.LogoUrl, first.Group,
                    Year: clean.Year ?? VodText.Year(first.OriginalName), MoreCategoryIds: groups.Count > 0 ? groups : null);
            })
            .ToList();
        return new VodCatalog(CategoriesOf(_episodes), shows);
    }

    private Dictionary<string, List<Episode>> EpisodesByShow() => _episodesByShow ??= _episodes
        .Select((c, index) =>
        {
            var (show, season, number, title) = ParseEpisode(TitleCleaner.Clean(c.OriginalName).Title);
            if (number == 0) (number, title) = (index + 1, show); // no "S01E02": a one-episode show, named as it is
            return (Key: ShowKey(c), Episode: new Episode(c.StreamUrl, season, number,
                string.IsNullOrWhiteSpace(title) ? $"Episode {number}" : title, c.StreamUrl, ImageUrl: c.LogoUrl));
        })
        .GroupBy(x => x.Key)
        .ToDictionary(g => g.Key, g => Duplicates.MergeEpisodes(g.Select(x => x.Episode)));

    private static List<VodCategory> CategoriesOf(IEnumerable<Channel> entries) =>
        entries.Select(e => e.Group).OfType<string>().Distinct().Select(g => new VodCategory(g, g)).ToList();

    /// <summary>Episodes are grouped by the cleaned show name, so "EN - Show (2019) S01E01" and "Show S01E02" match.</summary>
    private static string ShowKey(Channel episode) =>
        ParseEpisode(TitleCleaner.Clean(episode.OriginalName).Title).Show.ToLowerInvariant();

    /// <summary>"Show Name S02 E05 Title" → ("Show Name", 2, 5, "Title"). Unmatched names are one-episode shows.</summary>
    public static (string Show, int Season, int Episode, string Title) ParseEpisode(string name)
    {
        var m = EpisodePattern().Match(name.Trim());
        return m.Success
            ? (m.Groups["show"].Value.Trim(' ', '-', '.', '_', ':'), int.Parse(m.Groups["s"].Value), int.Parse(m.Groups["e"].Value), m.Groups["title"].Value.Trim())
            : (name.Trim(), 1, 0, "");
    }
}
