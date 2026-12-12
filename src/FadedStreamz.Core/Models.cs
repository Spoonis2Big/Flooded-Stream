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
public sealed record Programme(
    string ChannelId,
    DateTimeOffset Start,
    DateTimeOffset Stop,
    string Title,
    string? Description = null)
{
    public bool IsAiringAt(DateTimeOffset time) => Start <= time && time < Stop;
}
