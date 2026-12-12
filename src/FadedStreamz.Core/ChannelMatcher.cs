using System.Text.RegularExpressions;

namespace FadedStreamz.Core;

/// <summary>
/// Finds which of a list of channels (from a TV guide or a channel directory) a playlist channel is: by its id
/// written another way ("SkyAtlantic.uk" for "Sky Atlantic"), by a US station's call sign ("(KCAL)"), or by name.
/// A match is only made when exactly one channel fits, after narrowing by country and network.
/// </summary>
/// <param name="strict">
/// For big, worldwide lists: a match also needs the playlist channel's country to agree with the id's
/// (a channel with no known country gets no match).
/// </param>
public sealed partial class ChannelMatcher
{
    private readonly bool _strict;
    private readonly Dictionary<string, GuideChannel> _channels = new(StringComparer.OrdinalIgnoreCase);
    private readonly Dictionary<string, List<string>> _byIdKey = [];
    private readonly Dictionary<string, List<string>> _byNameKey = [];
    private readonly Dictionary<string, List<string>> _byCallSign = [];

    public ChannelMatcher(IEnumerable<GuideChannel> channels, bool strict = false)
    {
        _strict = strict;
        foreach (var channel in channels)
        {
            if (!_channels.TryAdd(channel.Id, channel)) continue;
            var id = channel.Id;
            Add(_byIdKey, Duplicates.Key(WithoutCountry(id)), id);
            Add(_byNameKey, NameKey(WithoutCountry(id)), id);
            foreach (var sign in CallSigns(id)) Add(_byCallSign, sign, id);
            foreach (var name in channel.Names)
            {
                Add(_byNameKey, NameKey(name), id);
                foreach (var sign in CallSigns(name)) Add(_byCallSign, sign, id);
            }
        }
    }

    /// <summary>The id of the one channel that fits, or null.</summary>
    public string? Find(Channel channel)
    {
        var country = CountryOf(channel);
        var network = FirstWord(channel.Name);
        if (_strict && country is null) return null;
        IEnumerable<string>[] tries =
        [
            channel.TvgId is { } tvgId ? Lookup(_byIdKey, Duplicates.Key(WithoutCountry(tvgId))) : [],
            CallSigns(channel.OriginalName).Concat(CallSigns(channel.TvgId)).SelectMany(s => Lookup(_byCallSign, s)),
            Lookup(_byNameKey, NameKey(channel.OriginalName)).Concat(Lookup(_byNameKey, NameKey(channel.Name))),
            channel.TvgName is { } tvgName ? Lookup(_byNameKey, NameKey(tvgName)) : [],
        ];
        foreach (var ids in tries)
            if (Pick(ids.Distinct(StringComparer.OrdinalIgnoreCase).ToList(), country, network) is { } id)
                return id;
        return null;
    }

    /// <summary>The one candidate, narrowed by country and then by network name ("FOX" in "FOX 40 …") if needed.</summary>
    private string? Pick(List<string> ids, string? country, string? network)
    {
        if (_strict) ids = ids.Where(id => string.Equals(CountryOfId(id), country, StringComparison.OrdinalIgnoreCase)).ToList();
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
        return _channels.TryGetValue(id, out var c) ? c.Names.Prepend(plain) : [plain];
    }

    private static IEnumerable<string> Lookup(Dictionary<string, List<string>> map, string key) =>
        key.Length > 0 && map.TryGetValue(key, out var ids) ? ids : [];

    private static void Add(Dictionary<string, List<string>> map, string key, string id)
    {
        if (key.Length == 0) return;
        if (!map.TryGetValue(key, out var ids)) map[key] = ids = [];
        if (!ids.Contains(id)) ids.Add(id);
    }

    /// <summary>A name as a key: cleaned ("US: ESPN HD" → "ESPN"), then letters and digits only.</summary>
    private static string NameKey(string? name) =>
        string.IsNullOrWhiteSpace(name) ? "" : Duplicates.Key(TitleCleaner.Clean(name).Title);

    /// <summary>"KCAL" in "CBS 9 Los Angeles CA (KCAL)", "loc.FOX (WTWC-DT2) Tallahassee, FL" or "KCAL.us".</summary>
    [GeneratedRegex(@"(?:\(|^|\.)([KW][A-Z]{2,3})(?:-[A-Z0-9]+)?(?:\)|\.[a-z]{2}$|$)")]
    private static partial Regex CallSign();

    private static IEnumerable<string> CallSigns(string? s) =>
        s is null ? [] : CallSign().Matches(s).Select(m => m.Groups[1].Value);

    /// <summary>A two-letter country at either end of an id: "SkyAtlantic.uk", "uk.Eurosport 1".</summary>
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

    /// <summary>From the guide id, the provider's name ("UK| …"), or the group ("UK · Sports"), as ids write it.</summary>
    private static string? CountryOf(Channel channel)
    {
        if (channel.TvgId is { } id && CountryOfId(id) is { } fromId) return fromId;
        if (TitleCleaner.Clean(channel.OriginalName).Country is { } fromName) return TwoLetter(fromName);
        var dot = channel.Group?.IndexOf(" · ", StringComparison.Ordinal) ?? -1;
        return dot is 2 ? TwoLetter(channel.Group![..2]) : null;
    }

    /// <summary>Guide ids use "uk" and two-letter codes; playlists also write "GB", "USA", "CAN" …</summary>
    private static string? TwoLetter(string code) => code.ToUpperInvariant() switch
    {
        "GB" => "UK",
        "USA" => "US",
        "CAN" => "CA",
        "AUS" => "AU",
        "IND" => "IN",
        { Length: 2 } c => c,
        _ => null,
    };

    private static string? FirstWord(string name)
    {
        var word = TitleCleaner.Clean(name).Title.Split(' ', StringSplitOptions.RemoveEmptyEntries).FirstOrDefault();
        return word is null ? null : Duplicates.Key(word) is { Length: > 0 } k ? k : null;
    }
}
