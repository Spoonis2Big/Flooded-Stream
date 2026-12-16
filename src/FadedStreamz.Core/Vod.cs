using System.Text.RegularExpressions;

namespace FadedStreamz.Core;

public enum VodKind { Movie, Series }

public sealed record VodCategory(string Id, string Name);

/// <summary>A movie or a series in the on-demand library.</summary>
public sealed record VodItem(
    VodKind Kind,
    string Id,
    string Name,
    string? PosterUrl = null,
    string? CategoryId = null,
    double? Rating = null,
    int? Year = null,
    DateTimeOffset? Added = null,
    string? StreamUrl = null, // movies only; series are played per episode
    IReadOnlyList<string>? Alternates = null, // other versions: stream URLs of a movie, ids of a series
    IReadOnlyList<string>? MoreCategoryIds = null) // other categories a merged movie or series was listed in
{
    public bool InCategory(string categoryId) =>
        CategoryId == categoryId || (MoreCategoryIds?.Contains(categoryId) ?? false);

    /// <summary>A movie's preferred stream first, then its other versions.</summary>
    public IReadOnlyList<string> StreamUrls => StreamUrl is null ? [] : Alternates is { Count: > 0 } a ? [StreamUrl, .. a] : [StreamUrl];

    public string? RatingText => Rating is > 0 ? $"★ {Rating:0.0}" : null;
    public string? Subtitle => (Year, RatingText) switch
    {
        (not null, not null) => $"{Year}  ·  {RatingText}",
        (not null, null) => Year.ToString(),
        (null, not null) => RatingText,
        _ => null,
    };
}

public sealed record VodCatalog(IReadOnlyList<VodCategory> Categories, IReadOnlyList<VodItem> Items)
{
    public static VodCatalog Empty { get; } = new([], []);

    /// <summary>
    /// The catalog as the app shows it: look-alike categories merged (see <see cref="CategoryRules.Families"/>),
    /// categories A–Z, those in <paramref name="hidden"/> (category ids) left out with the items listed only there,
    /// and items newest first.
    /// </summary>
    public VodCatalog Tidied(IReadOnlySet<string>? hidden = null)
    {
        hidden ??= new HashSet<string>();
        var names = CategoryRules.Families(Categories.Select(c => c.Name));
        var canonical = new Dictionary<string, string>(StringComparer.Ordinal); // category id -> the id it is shown under
        var firstOfFamily = new Dictionary<string, string>(StringComparer.Ordinal); // family name -> first id
        var merged = new List<VodCategory>();
        foreach (var c in Categories)
        {
            var name = names.GetValueOrDefault(c.Name, c.Name);
            if (firstOfFamily.TryGetValue(name, out var first))
            {
                canonical[c.Id] = first;
                continue;
            }
            firstOfFamily[name] = c.Id;
            canonical[c.Id] = c.Id;
            merged.Add(new VodCategory(c.Id, name));
        }

        var items = new List<VodItem>(Items.Count);
        foreach (var item in Items)
        {
            var ids = new List<string>();
            if (item.CategoryId is not null) ids.Add(item.CategoryId);
            if (item.MoreCategoryIds is not null) ids.AddRange(item.MoreCategoryIds);
            var before = ids.Count;
            ids = ids.Select(id => canonical.GetValueOrDefault(id, id)).Where(id => !hidden.Contains(id)).Distinct().ToList();
            if (before > 0 && ids.Count == 0) continue; // listed only in hidden categories
            items.Add(item with { CategoryId = ids.FirstOrDefault(), MoreCategoryIds = ids.Count > 1 ? ids.Skip(1).ToList() : null });
        }
        return new VodCatalog(
            CategoryRules.SortedAZ(merged.Where(c => !hidden.Contains(c.Id)), c => c.Name),
            CategoryRules.NewestFirst(items));
    }

    /// <summary>Categories that <see cref="Tidied"/> would leave out, merged and A–Z, for the settings panel.</summary>
    public IReadOnlyList<VodCategory> HiddenCategories(IReadOnlySet<string> hidden) =>
        CategoryRules.SortedAZ((this with { Items = [] }).Tidied().Categories.Where(c => hidden.Contains(c.Id)), c => c.Name);
}

public sealed record Episode(
    string Id,
    int Season,
    int Number,
    string Title,
    string StreamUrl,
    string? Plot = null,
    string? Duration = null,
    string? ImageUrl = null,
    IReadOnlyList<string>? Alternates = null)
{
    public IReadOnlyList<string> StreamUrls => Alternates is { Count: > 0 } a ? [StreamUrl, .. a] : [StreamUrl];
    public string Label => $"S{Season:00}E{Number:00}";
}

public sealed record Season(int Number, string Name, IReadOnlyList<Episode> Episodes);

/// <summary>Extra information loaded when a movie or series is opened.</summary>
public sealed record VodDetails(
    string? Plot = null,
    string? Genre = null,
    string? Cast = null,
    string? Director = null,
    string? Duration = null,
    string? ReleaseDate = null,
    string? BackdropUrl = null,
    IReadOnlyList<Season>? Seasons = null,
    string? PosterUrl = null,  // from TMDB, when the provider has none
    double? Rating = null,     // from TMDB, when the provider has none
    int? Year = null)          // from TMDB, when the provider has none
{
    public static VodDetails None { get; } = new();
}

/// <summary>Where movies and series come from: an Xtream Codes account, or the M3U playlist itself.</summary>
public interface IVodLibrary
{
    Task<VodCatalog> LoadAsync(VodKind kind, CancellationToken ct = default);
    Task<VodDetails> GetDetailsAsync(VodItem item, CancellationToken ct = default);
}

public static partial class VodText
{
    [GeneratedRegex(@"[\(\[](?<y>(19|20)\d\d)[\)\]]")]
    private static partial Regex YearInName();

    /// <summary>Year from a release date ("2019-05-01") or, failing that, from the title ("Movie (2019)").</summary>
    public static int? Year(string? name, string? releaseDate = null)
    {
        if (releaseDate is { Length: >= 4 } && int.TryParse(releaseDate.AsSpan(0, 4), out var y) && y is > 1900 and < 2100)
            return y;
        var m = name is null ? null : YearInName().Match(name);
        return m is { Success: true } ? int.Parse(m.Groups["y"].Value) : null;
    }
}
