using System.Text;

namespace FadedStreamz.Core;

/// <summary>
/// How categories are scaled back and ordered, the same in every Flooded Stream app (tested against
/// samples/category-cases.tsv, like CategoryRules.swift, CategoryRules.kt and Categories.brs):
/// <list type="bullet">
/// <item><b>Look-alikes merge.</b> Groups that differ only by tags like HD, 4K, HEVC, Backup or VIP ("Sports",
/// "Sports HD", "Sports (Backup)") become one, named after the plain one when the playlist has it. A group with
/// no look-alike keeps its name.</item>
/// <item><b>Sections.</b> Live TV groups are folded by keyword into broad sections (Sports, News, Kids…). With several
/// countries the country stays in front ("US · Sports"). A group that matches no keyword stands on its own.</item>
/// <item><b>A–Z.</b> Categories sort by name, ignoring case and a leading "The", with numbers in number order.</item>
/// </list>
/// </summary>
public static class CategoryRules
{
    /// <summary>Tags that don't make a category different. Compared without surrounding brackets.</summary>
    private static readonly HashSet<string> NoiseWords = new(StringComparer.OrdinalIgnoreCase)
    {
        "8K", "4K", "UHD", "FHD", "HD", "SD", "HEVC", "H265", "H.265", "H264", "H.264", "RAW",
        "BACKUP", "BACKUPS", "VIP", "PREMIUM", "ALT", "MULTI", "HQ", "LQ", "50FPS", "60FPS", "FPS",
    };

    private static readonly HashSet<string> TrailingSeparators = ["-", "|", "/", "·", ":"];

    /// <summary>The name without its tags: "Sports HD (Backup)" → "Sports". Empty when it is all tags.</summary>
    public static string Plain(string name)
    {
        var words = name.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries)
            .Where(w => !NoiseWords.Contains(w.Trim('[', ']', '(', ')', '{', '}')))
            .ToList();
        while (words.Count > 0 && TrailingSeparators.Contains(words[^1])) words.RemoveAt(words.Count - 1);
        return string.Join(' ', words);
    }

    private static string FamilyKey(string name)
    {
        var p = Plain(name);
        return (p.Length == 0 ? name : p).ToLowerInvariant();
    }

    /// <summary>
    /// The name each group is shown under once look-alikes are merged, keyed by the group's own name.
    /// Groups without a look-alike map to themselves.
    /// </summary>
    public static Dictionary<string, string> Families(IEnumerable<string> groups)
    {
        var members = new Dictionary<string, List<string>>(StringComparer.Ordinal);
        var order = new List<string>();
        foreach (var g in groups)
        {
            var key = FamilyKey(g);
            if (!members.TryGetValue(key, out var list))
            {
                members[key] = list = [];
                order.Add(key);
            }
            if (!list.Contains(g)) list.Add(g);
        }

        var result = new Dictionary<string, string>(StringComparer.Ordinal);
        foreach (var key in order)
        {
            var list = members[key];
            if (list.Count == 1)
            {
                result[list[0]] = list[0];
                continue;
            }
            // The plain one if the playlist has it, else the first one without its tags.
            var plain = Plain(list[0]);
            var name = list.FirstOrDefault(g => Plain(g) == g) ?? (plain.Length > 0 ? plain : list[0]);
            foreach (var g in list) result[g] = name;
        }
        return result;
    }

    /// <summary>Section names and the words that put a group in them, checked in this order.</summary>
    private static readonly (string Name, HashSet<string> Words)[] Sections =
    [
        ("Kids", ["kids", "kid", "children", "childrens", "cartoon", "cartoons", "junior", "family", "infantil"]),
        ("Sports", ["sport", "sports", "nfl", "nba", "mlb", "nhl", "mls", "wnba", "ncaa", "ncaaf", "ncaab", "football", "soccer",
                    "basketball", "baseball", "hockey", "golf", "tennis", "cricket", "rugby", "boxing", "ufc", "wwe", "aew",
                    "mma", "racing", "motorsport", "motorsports", "f1", "nascar", "ppv", "epl", "laliga", "bundesliga",
                    "espn", "bein", "dazn", "olympics", "deportes", "deporte"]),
        ("News", ["news", "weather", "business", "politics", "noticias"]),
        ("Movies", ["movie", "movies", "cinema", "film", "films", "hbo", "cinemax", "showtime", "starz", "epix", "mgm",
                    "peliculas", "cine"]),
        ("Music", ["music", "radio", "mtv", "musica"]),
        ("Documentaries", ["documentary", "documentaries", "docs", "nature", "history", "science", "discovery", "education",
                           "educational"]),
        ("Local", ["local", "locals", "regional", "abc", "cbs", "nbc", "fox", "pbs", "cw"]),
        ("Religion", ["religion", "religious", "faith", "christian", "islamic", "gospel"]),
        ("Entertainment", ["entertainment", "general", "variety", "drama", "comedy", "lifestyle", "reality", "shows", "24/7"]),
    ];

    /// <summary>The broad sections, without a country, in the order they are offered.</summary>
    public static IReadOnlyList<string> SectionNames { get; } = Sections.Select(s => s.Name).ToList();

    /// <summary>The country in front of a group or section ("UK" for "UK · Sports"), or null.</summary>
    public static string? Country(string name) =>
        name.IndexOf(" · ", StringComparison.Ordinal) is > 0 and var dot ? name[..dot] : null;

    /// <summary>
    /// The section a live TV group belongs in ("Sports", or "US · Sports" when the group has a country in front),
    /// or null when no keyword matches.
    /// </summary>
    public static string? Section(string group)
    {
        string? country = null;
        var body = group;
        var dot = group.IndexOf(" · ", StringComparison.Ordinal);
        if (dot >= 0)
        {
            country = group[..dot];
            body = group[(dot + 3)..];
        }
        var lower = body.ToLowerInvariant();
        var words = new HashSet<string>(StringComparer.Ordinal);
        var word = new StringBuilder();
        foreach (var c in lower + " ")
        {
            if (char.IsLetterOrDigit(c))
            {
                word.Append(c);
                continue;
            }
            if (word.Length > 0) words.Add(word.ToString());
            word.Clear();
        }
        if (lower.Contains("24/7")) words.Add("24/7");
        foreach (var (name, keywords) in Sections)
            if (keywords.Overlaps(words)) return country is null ? name : $"{country} · {name}";
        return null;
    }

    /// <summary>Sort key for A–Z: case ignored, a leading "The " ignored, numbers compared as numbers.</summary>
    public static string SortKey(string name)
    {
        var s = name.Trim().ToLowerInvariant();
        if (s.StartsWith("the ", StringComparison.Ordinal)) s = s[4..];
        var sb = new StringBuilder(s.Length + 8);
        var digits = new StringBuilder();
        void Flush()
        {
            if (digits.Length == 0) return;
            if (digits.Length < 8) sb.Append('0', 8 - digits.Length);
            sb.Append(digits);
            digits.Clear();
        }
        foreach (var c in s)
        {
            if (c is >= '0' and <= '9')
            {
                digits.Append(c);
                continue;
            }
            Flush();
            sb.Append(c);
        }
        Flush();
        return sb.ToString();
    }

    /// <summary><paramref name="items"/> A–Z by name; ties keep their order.</summary>
    public static List<T> SortedAZ<T>(IEnumerable<T> items, Func<T, string> name) =>
        items.OrderBy(i => SortKey(name(i)), StringComparer.Ordinal).ToList(); // OrderBy is stable

    /// <summary>Movies and series newest first; those without a date keep their order after the dated ones.</summary>
    public static List<VodItem> NewestFirst(IEnumerable<VodItem> items) =>
        items.OrderBy(i => i.Added is null).ThenByDescending(i => i.Added ?? DateTimeOffset.MinValue).ToList();
}
