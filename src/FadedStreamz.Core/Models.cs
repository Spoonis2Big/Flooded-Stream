namespace FadedStreamz.Core;

/// <summary>A single live channel from an M3U playlist.</summary>
/// <param name="Name">The name shown, tidied by <see cref="TitleCleaner"/>.</param>
/// <param name="RawName">The name as the provider sent it, when it differs from <paramref name="Name"/>.</param>
public sealed record Channel(
    string Name,
    string StreamUrl,
    string? Group = null,
    string? LogoUrl = null,
    string? TvgId = null,
    string? TvgName = null,
    string? RawName = null)
{
    public string OriginalName => RawName ?? Name;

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
