using FadedStreamz.Core;
using System.Windows.Media;
using CommunityToolkit.Mvvm.ComponentModel;

namespace FadedStreamz.App;

/// <summary>A channel as shown in the list, with its live guide info.</summary>
public partial class ChannelItem(Channel channel) : ObservableObject
{
    public Channel Channel { get; } = channel;
    public string Name => Channel.Name;
    public string StreamUrl => Channel.StreamUrl;
    public string? Group => Channel.Group;
    /// <summary>The playlist's logo; else the TV guide's; else the iptv-org directory's, when that's turned on.</summary>
    public string? LogoUrl => Channel.LogoUrl ?? GuideLogoUrl ?? DirectoryLogoUrl;

    /// <summary>Shown on a tile in the channel's own colour until (or unless) its logo loads.</summary>
    public string Initials => ChannelTheme.Initials(Name);

    private Brush? _tileBrush;
    public Brush TileBrush => _tileBrush ??= ThemeBrushes.Tile(Name);

    private (Brush Now, Brush Other)? _guideBrushes;
    internal (Brush Now, Brush Other) GuideBrushes => _guideBrushes ??= ThemeBrushes.Guide(Name);

    [ObservableProperty] private bool _isFavorite;
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(LogoUrl))]
    private string? _guideLogoUrl;
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(LogoUrl))]
    private string? _directoryLogoUrl;

    [ObservableProperty] private string? _nowTitle;
    [ObservableProperty] private string? _nowExtra;
    [ObservableProperty] private string? _nowTime;
    [ObservableProperty] private string? _nowDescription;
    [ObservableProperty] private string? _nextTitle;
    [ObservableProperty] private double _progress;

    private EpgIndex _guide = EpgIndex.Empty;
    private GuideLayout? _layout;
    private Func<Channel, Programme, bool>? _isScheduled;
    private IReadOnlyList<GuideBlockItem>? _blocks;

    /// <summary>
    /// This channel's row in the guide grid. Built lazily, so only rows the guide
    /// actually scrolls into view pay the cost.
    /// </summary>
    public IReadOnlyList<GuideBlockItem> GuideBlocks => _blocks ??= _layout is null
        ? []
        : _layout.Blocks(_guide.For(Channel), DateTimeOffset.Now)
            .Select(b => new GuideBlockItem(this, b, _isScheduled?.Invoke(Channel, b.Programme) ?? false))
            .ToList();

    public void SetGuideLayout(EpgIndex guide, GuideLayout layout, Func<Channel, Programme, bool>? isScheduled)
    {
        _guide = guide;
        _layout = layout;
        _isScheduled = isScheduled;
        _blocks = null;
        OnPropertyChanged(nameof(GuideBlocks));
    }

    public void UpdateGuide(EpgIndex guide, DateTimeOffset now)
    {
        var current = guide.Now(Channel, now);
        var next = guide.Next(Channel, now);

        if (Channel.LogoUrl is null) GuideLogoUrl = guide.LogoFor(Channel);
        NowTitle = current?.Title;
        NowExtra = current?.Extra;
        NowDescription = current?.Description;
        NowTime = current is null ? null : $"{current.Start.LocalDateTime:t} – {current.Stop.LocalDateTime:t}";
        NextTitle = next is null ? null : $"Next: {next.Start.LocalDateTime:t}  {next.Title}";
        Progress = current is null ? 0
            : Math.Clamp((now - current.Start) / (current.Stop - current.Start) * 100, 0, 100);
    }
}

/// <summary>A programme cell in the guide grid, tied to the channel row it belongs to.</summary>
public sealed record GuideBlockItem(ChannelItem Channel, GuideBlock Block, bool IsScheduled)
{
    public string Title => Block.Title;
    public string TimeText => Block.TimeText;
    public string? Description => Block.Programme.Description;

    /// <summary>"New · S2 E5 · The Episode Title · Drama".</summary>
    public string? Extra => Block.Programme.Extra;
    public double Left => Block.Left;
    public double Width => Block.Width;
    public bool IsNow => Block.IsNow;

    /// <summary>Tinted with the channel's colour, a little brighter for the programme on now.</summary>
    public Brush Background => IsNow ? Channel.GuideBrushes.Now : Channel.GuideBrushes.Other;
}

/// <summary>Frozen brushes for the colours <see cref="ChannelTheme"/> derives from a channel name.</summary>
internal static class ThemeBrushes
{
    public static Brush Tile(string name)
    {
        var (start, end) = ChannelTheme.TileColors(name);
        var brush = new LinearGradientBrush(ToColor(start), ToColor(end), new System.Windows.Point(0, 0), new System.Windows.Point(1, 1));
        brush.Freeze();
        return brush;
    }

    public static (Brush Now, Brush Other) Guide(string name)
    {
        var (now, other) = ChannelTheme.GuideColors(name);
        return (Solid(now), Solid(other));
    }

    private static Brush Solid(Rgb c)
    {
        var brush = new SolidColorBrush(ToColor(c));
        brush.Freeze();
        return brush;
    }

    private static Color ToColor(Rgb c) => Color.FromRgb(c.R, c.G, c.B);
}
