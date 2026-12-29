using System.Windows;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using FadedStreamz.Core;
using LibVLCSharp.Shared;

namespace FadedStreamz.App;

/// <summary>
/// One of the four multiview slots: its own libVLC player, the channel in it (null when empty), and whether it is
/// the one being heard. The player is made once and kept, so a VideoView can be attached to it when the window loads.
/// </summary>
public sealed partial class MultiviewTile : ObservableObject, IDisposable
{
    private readonly LibVLC _libVlc;
    private IReadOnlyList<string> _versions = [];
    private int _version;
    private readonly ReconnectPolicy _reconnect = new();
    private int _playback; // goes up whenever the channel changes: a reconnect waiting then is dropped

    public MultiviewTile(LibVLC libVlc, int index)
    {
        _libVlc = libVlc;
        Index = index;
        Player = new MediaPlayer(libVlc) { Mute = true };
        Player.Playing += (_, _) => OnUi(OnPlaying);
        Player.EncounteredError += (_, _) => OnUi(OnError);
        // A live stream isn't meant to end: the server closed it. (The state has moved on if the channel was changed.)
        Player.EndReached += (_, _) => OnUi(() => { if (Player.State == VLCState.Ended) OnError(); });
    }

    public int Index { get; }
    public MediaPlayer Player { get; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsEmpty))]
    private ChannelItem? _channel;

    /// <summary>Has the sound.</summary>
    [ObservableProperty] private bool _isHeard;

    /// <summary>Outlined: where the next channel picked in the list goes.</summary>
    [ObservableProperty] private bool _isTarget;

    /// <summary>Why the channel isn't playing, when every version has failed.</summary>
    [ObservableProperty] private string? _problem;

    public bool IsEmpty => Channel is null;

    // Set by the view model: what clicking the tile and its buttons does.
    internal Action<MultiviewTile>? Selected;
    internal Action<MultiviewTile>? ExpandToggled;
    internal Action<MultiviewTile>? Removed;

    [RelayCommand] private void Select() => Selected?.Invoke(this);
    [RelayCommand] private void Expand() => ExpandToggled?.Invoke(this);
    [RelayCommand] private void Remove() => Removed?.Invoke(this);

    /// <summary>Plays <paramref name="item"/>, trying its other versions if the preferred one fails.</summary>
    public void Play(ChannelItem item)
    {
        _playback++;
        Channel = item;
        Problem = null;
        _versions = item.Channel.StreamUrls;
        _version = -1;
        if (!_hasSurface) return; // starts in SurfaceReady
        if (!PlayNext()) Problem = "This channel's address isn't valid.";
    }

    private bool _hasSurface;

    /// <summary>
    /// Called once the tile's VideoView has its video surface. Until then nothing plays: without one, libVLC would open
    /// a separate video window of its own.
    /// </summary>
    public void SurfaceReady()
    {
        if (_hasSurface) return;
        _hasSurface = true;
        if (Channel is not null && _version < 0 && !PlayNext()) Problem = "This channel's address isn't valid.";
    }

    public void Clear()
    {
        _playback++;
        Channel = null;
        Problem = null;
        _versions = [];
        ThreadPool.QueueUserWorkItem(_ => Player.Stop()); // Stop() can block; keep the UI responsive
    }

    /// <summary>Only the heard tile has sound, at the app's volume (unless everything is muted).</summary>
    public void SetSound(bool heard, bool target, int volume, bool muted)
    {
        IsHeard = heard;
        IsTarget = target;
        Player.Mute = !heard || muted;
        if (heard) Player.Volume = volume;
    }

    private bool PlayNext()
    {
        while (++_version < _versions.Count)
        {
            _reconnect.Reset();
            if (Open()) return true;
        }
        return false;
    }

    private bool Open()
    {
        if (!Uri.TryCreate(_versions[_version], UriKind.Absolute, out var uri)) return false;
        using var media = new Media(_libVlc, uri, ":network-caching=1500");
        Player.Play(media);
        return true;
    }

    private void OnPlaying()
    {
        Problem = null;
        _reconnect.Playing(DateTimeOffset.UtcNow);
    }

    private async Task ReconnectAsync()
    {
        var playback = _playback;
        Problem = "Connection lost. Reconnecting…";
        await Task.Delay(ReconnectPolicy.Delay);
        if (playback == _playback) Open();
    }

    /// <summary>A channel that was playing is reconnected; otherwise its next version is tried.</summary>
    private void OnError()
    {
        if (Channel is null) return;
        if (_reconnect.ShouldReconnect(DateTimeOffset.UtcNow))
        {
            _ = ReconnectAsync();
            return;
        }
        if (PlayNext()) return;
        Problem = "Can't play this channel. It may be offline, or your provider may allow fewer streams at once.";
    }

    private static void OnUi(Action action) => Application.Current?.Dispatcher.BeginInvoke(action);

    public void Dispose()
    {
        _playback++;
        Player.Stop();
        Player.Dispose();
    }
}
