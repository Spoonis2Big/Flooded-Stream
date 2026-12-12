using System.Collections.Concurrent;
using System.Text.RegularExpressions;

namespace FadedStreamz.Core;

/// <summary>
/// Fast lookup of guide data per channel. A channel is matched by its guide id (tvg-id) when the guide has it;
/// otherwise by name, by guide id written another way ("SkyAtlantic.uk" for "Sky Atlantic"), or by a US station's
/// call sign ("(KCAL)"). A fuzzy match is only used when exactly one guide channel fits: no guide is better
/// than another channel's guide.
/// </summary>
public sealed partial class EpgIndex
{
    private readonly Dictionary<string, List<Programme>> _byChannel;
    private readonly Dictionary<string, GuideChannel> _channels;
    private readonly ConcurrentDictionary<string, string?> _matches = new();
    private Matcher? _matcher;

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
        return _matches.GetOrAdd(channel.StreamUrl + "\n" + channel.EpgKey, _ => (_matcher ??= new Matcher(this)).Find(channel));
    }

    /// <summary>The indexes for fuzzy matching, built the first time a channel needs one.</summary>
    private sealed class Matcher
    {
        private readonly EpgIndex _index;
        private readonly Dictionary<string, List<string>> _byIdKey = [];
        private readonly Dictionary<string, List<string>> _byNameKey = [];
        private readonly Dictionary<string, List<string>> _byCallSign = [];

        public Matcher(EpgIndex index)
        {
            _index = index;
            foreach (var id in index._byChannel.Keys) // only channels that have programmes
            {
                Add(_byIdKey, Duplicates.Key(WithoutCountry(id)), id);
                Add(_byNameKey, NameKey(WithoutCountry(id)), id);
                foreach (var sign in CallSigns(id)) Add(_byCallSign, sign, id);
                if (!index._channels.TryGetValue(id, out var channel)) continue;
                foreach (var name in channel.Names)
                {
                    Add(_byNameKey, NameKey(name), id);
                    foreach (var sign in CallSigns(name)) Add(_byCallSign, sign, id);
                }
            }
        }

        public string? Find(Channel channel)
        {
            var country = CountryOf(channel);
            var network = FirstWord(channel.Name);
            IEnumerable<IEnumerable<string>> tries =
            [
                channel.TvgId is { } tvgId ? Lookup(_byIdKey, Duplicates.Key(WithoutCountry(tvgId))) : [],
                CallSigns(channel.OriginalName).Concat(CallSigns(channel.TvgId)).SelectMany(s => Lookup(_byCallSign, s)),
                Lookup(_byNameKey, NameKey(channel.OriginalName)).Concat(Lookup(_byNameKey, NameKey(channel.Name))),
                channel.TvgName is { } tvgName ? Lookup(_byNameKey, NameKey(tvgName)) : [],
            ];
            foreach (var candidates in tries)
                if (Pick(candidates.Distinct(StringComparer.OrdinalIgnoreCase).ToList(), country, network) is { } id)
                    return id;
            return null;
        }

        /// <summary>The one candidate, narrowed by country and then by network name ("FOX" in "FOX 40 …") if needed.</summary>
        private string? Pick(List<string> ids, string? country, string? network)
        {
            if (ids.Count <= 1) return ids.FirstOrDefault();
            if (country is not null)
            {
                var local = ids.Where(id => string.Equals(CountryOfId(id), country, StringComparison.OrdinalIgnoreCase)).ToList();
                if (local.Count == 1) return local[0];
                if (local.Count > 1) ids = local;
            }
            if (network is not null)
            {
                var named = ids.Where(id => NamesOf(id).Any(n => FirstWord(n) == network)).ToList();
                if (named.Count == 1) return named[0];
            }
            return null;
        }

        private IEnumerable<string> NamesOf(string id)
        {
            var plain = IdPrefix().Replace(WithoutCountry(id), ""); // "loc.FOX (WTWC-DT2) …" → "FOX (WTWC-DT2) …"
            return _index._channels.TryGetValue(id, out var c) ? c.Names.Prepend(plain) : [plain];
        }

        private static IEnumerable<string> Lookup(Dictionary<string, List<string>> map, string key) =>
            key.Length > 0 && map.TryGetValue(key, out var ids) ? ids : [];

        private static void Add(Dictionary<string, List<string>> map, string key, string id)
        {
            if (key.Length == 0) return;
            if (!map.TryGetValue(key, out var ids)) map[key] = ids = [];
            if (!ids.Contains(id)) ids.Add(id);
        }
    }

    /// <summary>A name as a key: cleaned ("US: ESPN HD" → "ESPN"), then letters and digits only.</summary>
    private static string NameKey(string? name) =>
        string.IsNullOrWhiteSpace(name) ? "" : Duplicates.Key(TitleCleaner.Clean(name).Title);

    /// <summary>"KCAL" in "CBS 9 Los Angeles CA (KCAL)", "loc.FOX (WTWC-DT2) Tallahassee, FL" or "KCAL.us".</summary>
    [GeneratedRegex(@"(?:\(|^|\.)([KW][A-Z]{2,3})(?:-[A-Z0-9]+)?(?:\)|\.[a-z]{2}$|$)")]
    private static partial Regex CallSign();

    private static IEnumerable<string> CallSigns(string? s) =>
        s is null ? [] : CallSign().Matches(s).Select(m => m.Groups[1].Value);

    /// <summary>A two-letter country at either end of a guide id: "SkyAtlantic.uk", "uk.Eurosport 1".</summary>
    [GeneratedRegex(@"^([a-zA-Z]{2})\.|\.([a-zA-Z]{2})$")]
    private static partial Regex IdCountry();

    private static string WithoutCountry(string id) => IdCountry().Replace(id, "");

    /// <summary>A provider's own lower-case prefix on a guide id: "loc." in "loc.FOX (WTWC-DT2) Tallahassee, FL".</summary>
    [GeneratedRegex(@"^[a-z]{2,4}\.")]
    private static partial Regex IdPrefix();

    private static string? CountryOfId(string id)
    {
        var m = IdCountry().Match(id);
        return !m.Success ? null : m.Groups[1].Success ? m.Groups[1].Value : m.Groups[2].Value;
    }

    /// <summary>From the guide id, the provider's name ("UK| …"), or the group ("UK · Sports").</summary>
    private static string? CountryOf(Channel channel)
    {
        if (channel.TvgId is { } id && CountryOfId(id) is { } fromId) return fromId;
        if (TitleCleaner.Clean(channel.OriginalName).Country is { } fromName) return fromName;
        var dot = channel.Group?.IndexOf(" · ", StringComparison.Ordinal) ?? -1;
        return dot is 2 ? channel.Group![..2] : null;
    }

    private static string? FirstWord(string name)
    {
        var word = TitleCleaner.Clean(name).Title.Split(' ', StringSplitOptions.RemoveEmptyEntries).FirstOrDefault();
        return word is null ? null : Duplicates.Key(word) is { Length: > 0 } k ? k : null;
    }
}
