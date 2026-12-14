using System.Collections.Concurrent;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace FadedStreamz.Core;

/// <summary>
/// Channel logos from the iptv-org database (https://github.com/iptv-org/database), for channels that neither the
/// playlist nor the TV guide gives one. The two lists are about 14 MB, so they are downloaded at most once a week
/// and kept as a much smaller file: one line per channel with a usable logo.
/// </summary>
public sealed class LogoDirectory
{
    public const string ChannelsUrl = "https://iptv-org.github.io/api/channels.json";
    public const string LogosUrl = "https://iptv-org.github.io/api/logos.json";
    public static readonly TimeSpan MaxAge = TimeSpan.FromDays(7);

    public static LogoDirectory Empty { get; } = new([]);

    private readonly Dictionary<string, GuideChannel> _channels = new(StringComparer.OrdinalIgnoreCase);
    private readonly ConcurrentDictionary<string, string?> _matches = new();
    private ChannelMatcher? _matcher;

    /// <param name="channels">Channels with their names and logo (<see cref="GuideChannel.IconUrl"/>).</param>
    public LogoDirectory(IEnumerable<GuideChannel> channels)
    {
        foreach (var c in channels)
            if (c.IconUrl is not null) _channels.TryAdd(c.Id, c);
    }

    public int Count => _channels.Count;

    /// <summary>The logo for a channel: by its guide id, else by name in the channel's own country.</summary>
    public string? LogoFor(Channel channel)
    {
        if (_channels.Count == 0) return null;
        if (channel.TvgId is { } id && _channels.TryGetValue(id, out var exact)) return exact.IconUrl;
        var match = _matches.GetOrAdd(channel.StreamUrl + "\n" + channel.EpgKey,
            _ => (_matcher ??= new ChannelMatcher(_channels.Values, strict: true)).Find(channel));
        return match is not null && _channels.TryGetValue(match, out var c) ? c.IconUrl : null;
    }

    // ---------- the iptv-org lists ----------

    private sealed record IptvChannel(
        [property: JsonPropertyName("id")] string? Id,
        [property: JsonPropertyName("name")] string? Name,
        [property: JsonPropertyName("alt_names")] List<string>? AltNames,
        [property: JsonPropertyName("is_nsfw")] bool IsNsfw);

    private sealed record IptvLogo(
        [property: JsonPropertyName("channel")] string? Channel,
        [property: JsonPropertyName("feed")] string? Feed,
        [property: JsonPropertyName("in_use")] bool? InUse,
        [property: JsonPropertyName("width")] double? Width,
        [property: JsonPropertyName("format")] string? Format,
        [property: JsonPropertyName("url")] string? Url);

    /// <summary>Reads iptv-org's channels.json and logos.json. Adult channels are left out.</summary>
    public static LogoDirectory FromIptvOrg(Stream channelsJson, Stream logosJson)
    {
        var logos = (JsonSerializer.Deserialize<List<IptvLogo>>(logosJson) ?? [])
            .Where(l => l.Channel is not null && IsImage(l))
            .GroupBy(l => l.Channel!, StringComparer.OrdinalIgnoreCase)
            .ToDictionary(g => g.Key, g => BestLogo(g).Url!, StringComparer.OrdinalIgnoreCase);
        var channels = (JsonSerializer.Deserialize<List<IptvChannel>>(channelsJson) ?? [])
            .Where(c => c.Id is not null && !c.IsNsfw && logos.ContainsKey(c.Id))
            .Select(c => new GuideChannel(c.Id!,
                new[] { c.Name }.Concat(c.AltNames ?? []).OfType<string>().Where(n => n.Length > 0).ToList(),
                logos[c.Id!]));
        return new LogoDirectory(channels);
    }

    /// <summary>Formats every app can show (not SVG); only web addresses.</summary>
    private static bool IsImage(IptvLogo l) =>
        l.Format?.ToUpperInvariant() is "PNG" or "JPEG" or "JPG"
        && (l.Url?.StartsWith("https://", StringComparison.OrdinalIgnoreCase) == true || l.Url?.StartsWith("http://", StringComparison.OrdinalIgnoreCase) == true);

    /// <summary>The channel's main logo (not one feed's), one still in use, PNG, about 512 px wide.</summary>
    private static IptvLogo BestLogo(IEnumerable<IptvLogo> logos) => logos
        .OrderBy(l => l.Feed is null ? 0 : 1)
        .ThenBy(l => l.InUse == false ? 1 : 0)
        .ThenBy(l => l.Format!.Equals("PNG", StringComparison.OrdinalIgnoreCase) ? 0 : 1)
        .ThenBy(l => Math.Abs((l.Width ?? 0) - 512))
        .First();

    // ---------- the cache file: id, logo, names, tab-separated ----------

    public void Write(TextWriter writer)
    {
        foreach (var c in _channels.Values)
            writer.WriteLine(string.Join('\t', new[] { c.Id, c.IconUrl! }.Concat(c.Names).Select(s => s.Replace('\t', ' '))));
    }

    public static LogoDirectory Read(TextReader reader)
    {
        var channels = new List<GuideChannel>();
        while (reader.ReadLine() is { } line)
        {
            var parts = line.Split('\t');
            if (parts.Length >= 2) channels.Add(new GuideChannel(parts[0], parts[2..], parts[1]));
        }
        return new LogoDirectory(channels);
    }

    /// <summary>
    /// The cached directory when it is under a week old; otherwise a fresh download, saved to the cache. When the
    /// download fails, an old cache is better than none; with no cache at all the error is thrown.
    /// </summary>
    public static async Task<LogoDirectory> LoadAsync(HttpClient http, string cacheFile, CancellationToken ct = default)
    {
        var cached = new FileInfo(cacheFile);
        if (cached.Exists && DateTime.UtcNow - cached.LastWriteTimeUtc < MaxAge) return ReadFile(cacheFile);
        try
        {
            await using var channels = await GetAsync(http, ChannelsUrl, ct);
            await using var logos = await GetAsync(http, LogosUrl, ct);
            var directory = FromIptvOrg(channels, logos);
            Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(cacheFile))!);
            var temp = cacheFile + ".tmp";
            await using (var writer = new StreamWriter(temp, false, new UTF8Encoding(false))) directory.Write(writer);
            File.Move(temp, cacheFile, overwrite: true);
            return directory;
        }
        catch (Exception) when (cached.Exists && !ct.IsCancellationRequested)
        {
            return ReadFile(cacheFile);
        }
    }

    private static LogoDirectory ReadFile(string path)
    {
        using var reader = new StreamReader(path, Encoding.UTF8);
        return Read(reader);
    }

    /// <summary>Downloads to memory: the JSON reader needs the whole list, and 8 MB is fine on a PC.</summary>
    private static async Task<Stream> GetAsync(HttpClient http, string url, CancellationToken ct)
    {
        using var response = await http.GetAsync(url, ct);
        response.EnsureSuccessStatusCode();
        var memory = new MemoryStream();
        await response.Content.CopyToAsync(memory, ct);
        memory.Position = 0;
        return memory;
    }
}
