using System.Text.RegularExpressions;

namespace FadedStreamz.Core;

/// <summary>Parses extended M3U / M3U8 IPTV playlists.</summary>
public static partial class M3uParser
{
    [GeneratedRegex(@"([\w-]+)\s*=\s*""([^""]*)""", RegexOptions.CultureInvariant)]
    private static partial Regex AttributeRegex();

    public static List<Channel> Parse(string text)
    {
        var channels = new List<Channel>();
        string? pendingInfo = null;
        string? pendingGroup = null;

        using var reader = new StringReader(text.TrimStart('﻿'));
        string? raw;
        while ((raw = reader.ReadLine()) is not null)
        {
            var line = raw.Trim();
            if (line.Length == 0) continue;

            if (line.StartsWith("#EXTINF", StringComparison.OrdinalIgnoreCase))
            {
                pendingInfo = line;
                pendingGroup = null;
            }
            else if (line.StartsWith("#EXTGRP:", StringComparison.OrdinalIgnoreCase))
            {
                pendingGroup = line["#EXTGRP:".Length..].Trim();
            }
            else if (line.StartsWith('#'))
            {
                // #EXTM3U header, #EXTVLCOPT, etc. — ignored for now.
            }
            else
            {
                channels.Add(BuildChannel(pendingInfo, pendingGroup, line));
                pendingInfo = null;
                pendingGroup = null;
            }
        }

        return Tidy(channels);
    }

    /// <summary>
    /// Clean channel and group names (see <see cref="TitleCleaner"/>); the original name is kept for guide matching.
    /// Live TV, movies and series are tidied separately, so that "|EN|" movie groups lose their prefix even when
    /// live TV mixes US and UK groups. Live channel names in capitals are tidied too ("FOX NEWS" → "FOX News").
    /// </summary>
    public static List<Channel> Tidy(List<Channel> channels)
    {
        var groups = channels
            .GroupBy(c => PlaylistLibrary.Classify(c.StreamUrl))
            .SelectMany(kind => TitleCleaner.CleanGroups(kind.Select(c => c.Group)).Select(g => (Kind: kind.Key, g.Key, g.Value)))
            .ToDictionary(g => (g.Kind, g.Key), g => g.Value);
        return channels.Select(c =>
        {
            var kind = PlaylistLibrary.Classify(c.StreamUrl);
            var name = TitleCleaner.Clean(c.Name).Display;
            if (kind is null) name = TitleCleaner.FixCaps(name);
            if (name.Length == 0) name = c.Name;
            return c with
            {
                Name = name,
                RawName = name == c.Name ? null : c.Name,
                Group = c.Group is null ? null : groups[(kind, c.Group)],
            };
        }).ToList();
    }

    private static Channel BuildChannel(string? info, string? extGroup, string url)
    {
        if (info is null)
            return new Channel(url, url, extGroup);

        var comma = FindTitleComma(info);
        var header = comma >= 0 ? info[..comma] : info;
        var name = comma >= 0 ? info[(comma + 1)..] : string.Empty;

        var attributes = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        foreach (Match m in AttributeRegex().Matches(header))
            attributes[m.Groups[1].Value] = m.Groups[2].Value;

        attributes.TryGetValue("tvg-name", out var tvgName);
        if (string.IsNullOrWhiteSpace(name)) name = tvgName ?? url;

        attributes.TryGetValue("group-title", out var group);
        attributes.TryGetValue("tvg-logo", out var logo);
        attributes.TryGetValue("tvg-id", out var tvgId);

        return new Channel(
            name.Trim(),
            url,
            NullIfEmpty(group) ?? NullIfEmpty(extGroup),
            NullIfEmpty(logo),
            NullIfEmpty(tvgId),
            NullIfEmpty(tvgName));
    }

    /// <summary>The display title is everything after the first comma that is not inside quotes.</summary>
    private static int FindTitleComma(string info)
    {
        var inQuotes = false;
        for (var i = 0; i < info.Length; i++)
        {
            var c = info[i];
            if (c == '"') inQuotes = !inQuotes;
            else if (c == ',' && !inQuotes) return i;
        }
        return -1;
    }

    private static string? NullIfEmpty(string? s) => string.IsNullOrWhiteSpace(s) ? null : s;
}
