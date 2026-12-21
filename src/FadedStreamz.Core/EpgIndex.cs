using System.Collections.Concurrent;

namespace FadedStreamz.Core;

/// <summary>
/// Fast lookup of guide data per channel. A channel is matched by its guide id (tvg-id) when the guide has it;
/// otherwise by name, by guide id written another way ("SkyAtlantic.uk" for "Sky Atlantic"), or by a US station's
/// call sign ("(KCAL)"). A fuzzy match is only used when exactly one guide channel fits: no guide is better
/// than another channel's guide.
/// </summary>
public sealed class EpgIndex
{
    private readonly Dictionary<string, List<Programme>> _byChannel;
    private readonly Dictionary<string, GuideChannel> _channels;
    private readonly ConcurrentDictionary<string, string?> _matches = new();
    private ChannelMatcher? _matcher;

    /// <summary>Built the first time a channel needs a fuzzy match. Only guide channels that have programmes count.</summary>
    private ChannelMatcher Matcher => _matcher ??= new ChannelMatcher(_byChannel.Values.Select(list =>
    {
        var id = list[0].ChannelId;
        return _channels.TryGetValue(id, out var c) ? c with { Id = id } : new GuideChannel(id, []);
    }));

    public static EpgIndex Empty { get; } = new([]);

    public EpgIndex(IEnumerable<Programme> programmes, IEnumerable<GuideChannel>? channels = null)
    {
        _byChannel = programmes
            .GroupBy(p => p.ChannelId, StringComparer.OrdinalIgnoreCase)
            .ToDictionary(g => g.Key, g => g.OrderBy(p => p.Start).ToList(), StringComparer.OrdinalIgnoreCase);
        _channels = new Dictionary<string, GuideChannel>(StringComparer.OrdinalIgnoreCase);
        foreach (var c in channels ?? []) _channels.TryAdd(c.Id, c);
    }

    public EpgIndex(XmltvGuide guide) : this(guide.Programmes, guide.Channels) { }

    public int ChannelCount => _byChannel.Count;

    /// <summary>Every programme, grouped by channel (for saving the guide).</summary>
    public IEnumerable<Programme> AllProgrammes => _byChannel.Values.SelectMany(list => list);

    /// <summary>The guide's channels (for saving the guide).</summary>
    public IEnumerable<GuideChannel> GuideChannels => _channels.Values;

    public IReadOnlyList<Programme> For(Channel channel) =>
        GuideId(channel) is { } id && _byChannel.TryGetValue(id, out var list) ? list : [];

    public Programme? Now(Channel channel, DateTimeOffset time) =>
        For(channel).FirstOrDefault(p => p.IsAiringAt(time));

    public Programme? Next(Channel channel, DateTimeOffset time) =>
        For(channel).FirstOrDefault(p => p.Start > time);

    /// <summary>The guide's logo for a channel, for channels the playlist gives none.</summary>
    public string? LogoFor(Channel channel) =>
        GuideId(channel) is { } id && _channels.TryGetValue(id, out var c) ? c.IconUrl : null;

    /// <summary>The guide's id for a channel, or null when it has none that fits.</summary>
    public string? GuideId(Channel channel)
    {
        if (_byChannel.Count == 0) return null;
        foreach (var exact in (string?[])[channel.TvgId, channel.EpgKey, channel.TvgName, channel.OriginalName, channel.Name])
            if (!string.IsNullOrWhiteSpace(exact) && _byChannel.TryGetValue(exact, out var list)) return list[0].ChannelId; // the guide's spelling
        return _matches.GetOrAdd(channel.StreamUrl + "\n" + channel.EpgKey, _ => Matcher.Find(channel));
    }
}
