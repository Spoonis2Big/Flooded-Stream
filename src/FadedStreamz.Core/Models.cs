namespace FadedStreamz.Core;

/// <summary>A single live channel from an M3U playlist.</summary>
/// <param name="Name">The name shown, tidied by <see cref="TitleCleaner"/>.</param>
/// <param name="RawName">The name as the provider sent it, when it differs from <paramref name="Name"/>.</param>
/// <param name="Alternates">Other versions of the same channel (another quality, a backup feed), tried in order when <paramref name="StreamUrl"/> fails.</param>
public sealed record Channel(
    string Name,
    string StreamUrl,
    string? Group = null,
    string? LogoUrl = null,
    string? TvgId = null,
    string? TvgName = null,
    string? RawName = null,
    IReadOnlyList<string>? Alternates = null)
{
    public string OriginalName => RawName ?? Name;

    /// <summary>The preferred stream first, then the other versions.</summary>
    public IReadOnlyList<string> StreamUrls => Alternates is { Count: > 0 } a ? [StreamUrl, .. a] : [StreamUrl];

    /// <summary>Key used to match this channel against XMLTV guide data.</summary>
    public string EpgKey => !string.IsNullOrWhiteSpace(TvgId) ? TvgId! : (TvgName ?? OriginalName);
}

/// <summary>One programme (show) from XMLTV guide data.</summary>
/// <param name="SubTitle">The episode's own title ("The One with the Thumb").</param>
/// <param name="Episode">"S2 E5", or the guide's own label.</param>
/// <param name="IsNew">A first showing (XMLTV &lt;new/&gt; or &lt;premiere&gt;).</param>
public sealed record Programme(
    string ChannelId,
    DateTimeOffset Start,
    DateTimeOffset Stop,
    string Title,
    string? Description = null,
    string? SubTitle = null,
    string? Category = null,
    string? Episode = null,
    bool IsNew = false)
{
    public bool IsAiringAt(DateTimeOffset time) => Start <= time && time < Stop;

    /// <summary>"New · S2 E5 · The One with the Thumb · Sitcom", or null when the guide has none of these.</summary>
    public string? Extra
    {
        get
        {
            var parts = new[] { IsNew ? "New" : null, Episode, SubTitle, Category }.Where(p => !string.IsNullOrWhiteSpace(p)).ToList();
            return parts.Count > 0 ? string.Join(" · ", parts) : null;
        }
    }
}

/// <summary>A channel as the XMLTV guide describes it: its id, the names it goes by, and its logo.</summary>
public sealed record GuideChannel(string Id, IReadOnlyList<string> Names, string? IconUrl = null);
