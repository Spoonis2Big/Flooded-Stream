using System.Text;
using System.Text.RegularExpressions;

namespace FadedStreamz.Core;

/// <summary>
/// Merges entries a playlist lists more than once: "ESPN FHD", "ESPN HD" and "ESPN 4K" become one channel that
/// plays the preferred version and keeps the others as backups. Movies and series listed in several categories,
/// or in several qualities, become one item too.
/// </summary>
public static partial class Duplicates
{
    /// <summary>Which version plays first: full HD, HD, unmarked, then 4K, 8K and SD. HEVC and raw feeds go last.</summary>
    private static readonly string[] Preference = ["FHD", "HD", "", "4K", "8K", "SD"];

    private static readonly HashSet<string> QualityWords = new(StringComparer.OrdinalIgnoreCase)
    {
        "8K", "4K", "UHD", "FHD", "HD", "SD", "HEVC", "H265", "H.265", "H264", "RAW",
    };

    private static readonly HashSet<string> SlowWords = new(StringComparer.OrdinalIgnoreCase) { "HEVC", "H265", "H.265", "RAW" };

    /// <summary>Empty event slots share names like "No Event Streaming"; they are different channels.</summary>
    [GeneratedRegex(@"\b(no event|no stream|offline|coming soon)", RegexOptions.IgnoreCase)]
    private static partial Regex Placeholder();

    /// <summary>
    /// Merges live channels with the same name in the same group. Groups that differ only by a quality word
    /// ("UK · Entertainment HEVC") are folded into the plain group when the playlist has one.
    /// Channels whose guide ids differ are different channels and are never merged.
    /// </summary>
    public static List<Channel> MergeChannels(IReadOnlyList<Channel> channels)
    {
        var groups = channels.Select(c => c.Group).OfType<string>().ToHashSet(StringComparer.Ordinal);
        var families = new Dictionary<string, string>(StringComparer.Ordinal);
        string? Family(string? group)
        {
            if (group is null) return null;
            if (families.TryGetValue(group, out var f)) return f;
            var plain = WithoutQuality(group);
            return families[group] = plain.Length > 0 && plain != group && groups.Contains(plain) ? plain : group;
        }

        var open = new Dictionary<(string?, string), List<Channel>>();
        var clusters = new List<List<Channel>>();
        foreach (var c in channels)
        {
            var key = Key(c.Name);
            if (key.Length == 0 || Placeholder().IsMatch(c.Name))
            {
                clusters.Add([c]);
                continue;
            }
            var at = (Family(c.Group), key);
            if (open.TryGetValue(at, out var list) && list.All(m => SameGuide(m, c)))
            {
                list.Add(c);
                continue;
            }
            open[at] = list = [c];
            clusters.Add(list);
        }

        return clusters.Select(list =>
        {
            var group = Family(list[0].Group);
            if (list.Count == 1) return list[0].Group == group ? list[0] : list[0] with { Group = group };
            var sorted = list.OrderBy(m => Rank(m.Name)).ToList();
            var best = sorted[0];
            return best with
            {
                Group = group,
                LogoUrl = best.LogoUrl ?? list.Select(m => m.LogoUrl).FirstOrDefault(x => x is not null),
                TvgId = best.TvgId ?? list.Select(m => m.TvgId).FirstOrDefault(x => x is not null),
                TvgName = best.TvgName ?? list.Select(m => m.TvgName).FirstOrDefault(x => x is not null),
                Alternates = [.. best.Alternates ?? [], .. sorted.Skip(1).SelectMany(m => m.StreamUrls)],
            };
        }).ToList();
    }

    /// <summary>
    /// Merges movies (or series) with the same name and year, wherever they are listed. An entry without a year
    /// joins the one with the same name, when only one year is listed for it.
    /// For movies the other versions' stream URLs become <see cref="VodItem.Alternates"/>; for series, their ids.
    /// </summary>
    public static List<VodItem> MergeVod(IReadOnlyList<VodItem> items)
    {
        var byKey = new Dictionary<(string, int?), List<VodItem>>();
        var clusters = new List<List<VodItem>>();
        foreach (var item in items)
        {
            var key = Key(item.Name);
            if (key.Length == 0)
            {
                clusters.Add([item]);
                continue;
            }
            if (!byKey.TryGetValue((key, item.Year), out var list))
            {
                byKey[(key, item.Year)] = list = [];
                clusters.Add(list);
            }
            list.Add(item);
        }

        // A name with no year joins the only dated entry of that name.
        var dated = byKey.Keys.Where(k => k.Item2 is not null).GroupBy(k => k.Item1).Where(g => g.Count() == 1)
            .ToDictionary(g => g.Key, g => byKey[g.Single()]);
        foreach (var (key, list) in byKey.Where(e => e.Key.Item2 is null).ToList())
        {
            if (!dated.TryGetValue(key.Item1, out var target)) continue;
            target.AddRange(list);
            clusters.Remove(list);
        }

        return clusters.Select(Merge).ToList();
    }

    private static VodItem Merge(List<VodItem> list)
    {
        if (list.Count == 1) return list[0];
        var sorted = list.OrderBy(i => Rank(i.Name)).ToList();
        var best = sorted[0];
        var others = best.Kind == VodKind.Movie
            ? sorted.SelectMany(i => i.StreamUrls).Where(u => u != best.StreamUrl)
            : sorted.Skip(1).Select(i => i.Id).Concat(sorted.SelectMany(i => i.Alternates ?? []));
        var categories = sorted.SelectMany(i => (IEnumerable<string?>)[i.CategoryId, .. i.MoreCategoryIds ?? []])
            .OfType<string>().Distinct().Where(c => c != best.CategoryId).ToList();
        return best with
        {
            PosterUrl = best.PosterUrl ?? list.Select(i => i.PosterUrl).FirstOrDefault(x => x is not null),
            CategoryId = best.CategoryId ?? categories.FirstOrDefault(),
            Rating = best.Rating ?? list.Select(i => i.Rating).FirstOrDefault(x => x is not null),
            Year = best.Year ?? list.Select(i => i.Year).FirstOrDefault(x => x is not null),
            Added = list.Max(i => i.Added),
            Alternates = others.Distinct().ToList(),
            MoreCategoryIds = categories.Where(c => c != (best.CategoryId ?? categories.FirstOrDefault())).ToList(),
        };
    }

    /// <summary>Keeps one episode per season and number; the others become its backup streams.</summary>
    public static List<Episode> MergeEpisodes(IEnumerable<Episode> episodes)
    {
        var result = new List<Episode>();
        var seen = new Dictionary<(int, int), int>();
        foreach (var e in episodes)
        {
            if (e.Number > 0 && seen.TryGetValue((e.Season, e.Number), out var at))
            {
                var kept = result[at];
                result[at] = kept with { Alternates = [.. kept.Alternates ?? [], .. e.StreamUrls] };
                continue;
            }
            if (e.Number > 0) seen[(e.Season, e.Number)] = result.Count;
            result.Add(e);
        }
        return result;
    }

    /// <summary>
    /// What makes two names the same: letters and digits, ignoring case, spacing, punctuation and quality words.
    /// "+" is kept, so "Channel 4 +1" stays apart from "Channel 4".
    /// </summary>
    public static string Key(string name)
    {
        var sb = new StringBuilder(name.Length);
        foreach (var word in name.Split(' ', StringSplitOptions.RemoveEmptyEntries))
        {
            if (QualityWords.Contains(word.Trim('[', ']', '(', ')'))) continue;
            foreach (var c in word)
                if (char.IsLetterOrDigit(c) || c == '+') sb.Append(char.ToLowerInvariant(c));
        }
        return sb.ToString();
    }

    private static string WithoutQuality(string group) =>
        string.Join(' ', group.Split(' ', StringSplitOptions.RemoveEmptyEntries).Where(w => !QualityWords.Contains(w)));

    private static bool SameGuide(Channel a, Channel b) =>
        a.TvgId is null || b.TvgId is null || string.Equals(a.TvgId, b.TvgId, StringComparison.OrdinalIgnoreCase);

    /// <summary>Lower plays first. Judged on the name's quality words.</summary>
    private static int Rank(string name)
    {
        var quality = "";
        var slow = false;
        foreach (var word in name.Split(' ', StringSplitOptions.RemoveEmptyEntries))
        {
            var w = word.Trim('[', ']', '(', ')').ToUpperInvariant();
            if (SlowWords.Contains(w)) slow = true;
            else if (w is "UHD") quality = "4K";
            else if (w.Length > 0 && Array.IndexOf(Preference, w) >= 0) quality = w;
        }
        return Array.IndexOf(Preference, quality) * 2 + (slow ? 1 : 0);
    }
}
