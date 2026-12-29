namespace FadedStreamz.Core;

/// <summary>
/// Decides whether a live stream that stopped is opened again: up to <see cref="MaxRetries"/> times in a row. Once it
/// has played steadily for <see cref="Steady"/> the count starts over, so a channel watched all evening can drop any
/// number of times, while one that keeps failing within seconds is given up on.
/// </summary>
public sealed class ReconnectPolicy
{
    public const int MaxRetries = 3;
    public static readonly TimeSpan Steady = TimeSpan.FromSeconds(10);
    public static readonly TimeSpan Delay = TimeSpan.FromSeconds(2);

    private DateTimeOffset? _playingSince;
    private bool _played;

    /// <summary>Reconnects used up since the stream last played steadily.</summary>
    public int Retries { get; private set; }

    /// <summary>Another stream is being opened.</summary>
    public void Reset()
    {
        _playingSince = null;
        _played = false;
        Retries = 0;
    }

    /// <summary>The stream is playing.</summary>
    public void Playing(DateTimeOffset now)
    {
        _played = true;
        _playingSince ??= now;
    }

    /// <summary>
    /// The stream failed or ended. True to open the same one again; false when it never played (it is dead, not
    /// dropped) or has used up its retries.
    /// </summary>
    public bool ShouldReconnect(DateTimeOffset now)
    {
        if (!_played) return false;
        if (_playingSince is { } since && now - since >= Steady) Retries = 0;
        _playingSince = null;
        if (Retries >= MaxRetries) return false;
        Retries++;
        return true;
    }
}
