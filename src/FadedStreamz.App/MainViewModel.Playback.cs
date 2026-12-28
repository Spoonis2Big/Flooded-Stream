using System.Windows.Threading;
using FadedStreamz.Core;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using LibVLCSharp.Shared;

namespace FadedStreamz.App;

/// <summary>On-demand playback: seek bar, pause, skip and resume-where-you-left-off.</summary>
public partial class MainViewModel
{
    private static readonly TimeSpan MinResumePoint = TimeSpan.FromMinutes(1);
    private static readonly TimeSpan EndCredits = TimeSpan.FromMinutes(3);

    private readonly DispatcherTimer _positionTimer = new() { Interval = TimeSpan.FromMilliseconds(500) };
    private string? _onDemandUrl;   // set while a movie, episode or recording is playing
    private long _pendingResumeMs;  // applied once libVLC reports Playing
    private bool _updatingPosition;
    private IReadOnlyList<string> _versions = []; // what is playing: the preferred stream, then its backups
    private int _version;
    private string _mediaOptions = "";
    private readonly ReconnectPolicy _reconnect = new();
    private int _playback; // goes up whenever something else plays or playback stops: a reconnect waiting then is dropped

    /// <summary>True while a movie, episode or recording is playing (seek bar instead of record button).</summary>
    [ObservableProperty] private bool _isOnDemand;
    [ObservableProperty] private bool _isPaused;
    [ObservableProperty] private double _position;     // 0..1
    [ObservableProperty] private string _timeText = "";

    private void InitPlayback()
    {
        _positionTimer.Tick += (_, _) => UpdatePosition();
        _positionTimer.Start();
    }

    /// <summary>
    /// Plays a movie, episode or recording file, resuming where it was last stopped. <paramref name="urls"/> lists
    /// the preferred version first; the others are tried if it fails. The resume point is kept under the first.
    /// </summary>
    private void PlayOnDemand(IReadOnlyList<string> urls, string title)
    {
        if (urls.Count == 0) return;
        CloseTiles(); // one thing at a time: multiview is for live channels
        var url = urls[0];
        BeforeMediaChange(url);
        _settings.WatchPositions.TryGetValue(url, out _pendingResumeMs);

        if (!PlayVersions(urls, ":network-caching=3000"))
        {
            BeforeMediaChange(null);
            Status = $"“{title}” has an invalid address.";
            return;
        }

        SelectedChannel = null;
        PlayingChannel = new ChannelItem(new Channel(title, url));
        IsLibraryVisible = false;
        IsRecordingsVisible = false;
        IsGuideVisible = false;
        Status = _pendingResumeMs > 0 ? $"Resuming “{title}” at {Format(TimeSpan.FromMilliseconds(_pendingResumeMs))}." : $"Playing “{title}”.";
    }

    /// <summary>Starts the first playable stream of <paramref name="urls"/>. False if none is a valid address.</summary>
    private bool PlayVersions(IReadOnlyList<string> urls, string options)
    {
        _versions = urls;
        _version = -1;
        _mediaOptions = options;
        return PlayNextVersion();
    }

    private bool PlayNextVersion()
    {
        while (++_version < _versions.Count)
        {
            _reconnect.Reset();
            if (OpenVersion()) return true;
        }
        return false;
    }

    private bool OpenVersion()
    {
        if (!Uri.TryCreate(_versions[_version], UriKind.Absolute, out var uri)) return false;
        using var media = new Media(_libVlc, uri, _mediaOptions);
        Player.Play(media);
        return true;
    }

    /// <summary>UI thread: a live stream isn't meant to end, so the server closed it. Movies and recordings do end.</summary>
    private void OnPlayerEnded()
    {
        // The state has moved on when another channel was picked in the meantime.
        if (!IsOnDemand && Player.State == VLCState.Ended) OnPlayerError();
    }

    /// <summary>UI thread, after a pause: opens the dropped live stream again, unless something else plays by now.</summary>
    private async Task ReconnectAsync()
    {
        var playback = _playback;
        Status = $"Connection lost. Reconnecting… ({_reconnect.Retries} of {ReconnectPolicy.MaxRetries})";
        await Task.Delay(ReconnectPolicy.Delay);
        if (playback == _playback) OpenVersion();
    }

    /// <summary>
    /// UI thread: a stream failed. A live one that was playing is reconnected; otherwise, try the next version of the
    /// same channel, movie or episode.
    /// </summary>
    private void OnPlayerError()
    {
        if (PlayingChannel is null) return; // stopped in the meantime
        if (!IsOnDemand && _reconnect.ShouldReconnect(DateTimeOffset.UtcNow))
        {
            _ = ReconnectAsync();
            return;
        }
        var left = _versions.Count - _version - 1;
        if (left > 0)
        {
            if (_onDemandUrl is not null) _settings.WatchPositions.TryGetValue(_onDemandUrl, out _pendingResumeMs);
            Status = $"That version didn't play. Trying another one ({left} left)…";
            if (PlayNextVersion()) return;
        }
        Status = _versions.Count > 1
            ? "None of the versions would play. The channel may be offline."
            : "Stream failed to play. The channel may be offline.";
    }

    /// <summary>Remembers the resume point of whatever on-demand item was playing, then switches mode.</summary>
    private void BeforeMediaChange(string? onDemandUrl)
    {
        _playback++;
        if (_onDemandUrl is not null)
        {
            var length = Player.Length;
            var time = Player.Time;
            if (length > 0 && time > MinResumePoint.TotalMilliseconds && time < length - EndCredits.TotalMilliseconds)
                _settings.WatchPositions[_onDemandUrl] = time;
            else if (length > 0)
                _settings.WatchPositions.Remove(_onDemandUrl); // finished (or barely started)
            _settings.Save();
        }

        _onDemandUrl = onDemandUrl;
        _pendingResumeMs = 0;
        IsOnDemand = onDemandUrl is not null;
        IsPaused = false;
        Position = 0;
        TimeText = "";
    }

    /// <summary>UI thread: the stream plays (again).</summary>
    private void OnPlayerStarted()
    {
        IsPaused = false;
        if (!IsOnDemand && _reconnect.Retries > 0 && PlayingChannel is not null) Status = $"Playing {PlayingChannel.Name}";
        _reconnect.Playing(DateTimeOffset.UtcNow);
    }

    /// <summary>libVLC thread: restore volume and jump to the resume point.</summary>
    private void OnPlayerPlaying()
    {
        Player.Volume = Volume;
        var resume = Interlocked.Exchange(ref _pendingResumeMs, 0);
        if (resume > 0) Player.Time = resume;
    }

    private void UpdatePosition()
    {
        if (!IsOnDemand) return;
        var length = Player.Length;
        if (length <= 0) return;

        _updatingPosition = true;
        Position = Math.Clamp(Player.Position, 0, 1);
        _updatingPosition = false;
        TimeText = $"{Format(TimeSpan.FromMilliseconds(Math.Max(0, Player.Time)))} / {Format(TimeSpan.FromMilliseconds(length))}";
    }

    partial void OnPositionChanged(double value)
    {
        if (_updatingPosition || !IsOnDemand || !Player.IsSeekable) return;
        Player.Position = (float)value; // the user dragged or clicked the seek bar
    }

    [RelayCommand]
    private void TogglePause()
    {
        if (!IsOnDemand) return;
        Player.SetPause(!IsPaused);
    }

    /// <summary>Skips forward or back (← / → in the player).</summary>
    public void SeekBy(int seconds)
    {
        if (!IsOnDemand || !Player.IsSeekable || Player.Length <= 0) return;
        Player.Time = Math.Clamp(Player.Time + seconds * 1000L, 0, Player.Length - 1000);
        UpdatePosition();
    }

    [RelayCommand] private void SkipBack() => SeekBy(-10);
    [RelayCommand] private void SkipForward() => SeekBy(30);

    private static string Format(TimeSpan t) => t.TotalHours >= 1 ? t.ToString(@"h\:mm\:ss") : t.ToString(@"m\:ss");
}
