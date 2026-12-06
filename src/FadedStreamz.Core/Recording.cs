namespace FadedStreamz.Core;

public enum RecordingState { Scheduled, Recording, Completed, Failed, Missed, Cancelled }

/// <summary>A scheduled, active or finished DVR recording. Serialized to disk between sessions.</summary>
public sealed class Recording
{
    public Guid Id { get; init; } = Guid.NewGuid();
    public string ChannelName { get; init; } = "";
    public string StreamUrl { get; init; } = "";
    public string Title { get; init; } = "";

    /// <summary>Start time of the guide programme this was scheduled from (null for "record now" without a guide).</summary>
    public DateTimeOffset? ProgrammeStart { get; init; }

    public DateTimeOffset Start { get; set; }
    public DateTimeOffset End { get; set; }
    public string FilePath { get; set; } = "";
    public RecordingState State { get; set; }
    public string? Error { get; set; }

    public bool IsActive => State is RecordingState.Scheduled or RecordingState.Recording;
}

/// <summary>Pure scheduling rules for the DVR, kept free of I/O so they can be unit tested.</summary>
public static class RecordingPlanner
{
    /// <summary>Guide times are rarely exact, so recordings start a little early and run a little late.</summary>
    public static readonly TimeSpan PaddingBefore = TimeSpan.FromMinutes(1);
    public static readonly TimeSpan PaddingAfter = TimeSpan.FromMinutes(2);

    public static Recording ForProgramme(Channel channel, Programme programme) => new()
    {
        ChannelName = channel.Name,
        StreamUrl = channel.StreamUrl,
        Title = programme.Title,
        ProgrammeStart = programme.Start,
        Start = programme.Start - PaddingBefore,
        End = programme.Stop + PaddingAfter,
        State = RecordingState.Scheduled,
    };

    public sealed record DueWork(IReadOnlyList<Recording> ToStart, IReadOnlyList<Recording> ToStop, IReadOnlyList<Recording> Missed)
    {
        public bool IsEmpty => ToStart.Count == 0 && ToStop.Count == 0 && Missed.Count == 0;
    }

    /// <summary>What has to happen at <paramref name="now"/>.</summary>
    public static DueWork Due(IEnumerable<Recording> recordings, DateTimeOffset now)
    {
        var start = new List<Recording>();
        var stop = new List<Recording>();
        var missed = new List<Recording>();

        foreach (var r in recordings)
        {
            switch (r.State)
            {
                case RecordingState.Scheduled when r.End <= now:
                    missed.Add(r); // its whole window passed while Flooded Stream wasn't running
                    break;
                case RecordingState.Scheduled when r.Start <= now:
                    start.Add(r);  // also catches up on a programme already in progress
                    break;
                case RecordingState.Recording when r.End <= now:
                    stop.Add(r);
                    break;
            }
        }

        return new DueWork(start, stop, missed);
    }

    /// <summary>"Title - Channel - 2026-11-28 2030.ts", safe for Windows and for libVLC's output options.</summary>
    public static string FileName(Recording r)
    {
        var when = (r.ProgrammeStart ?? r.Start).LocalDateTime;
        return $"{Clean(r.Title)} - {Clean(r.ChannelName)} - {when:yyyy-MM-dd HHmm}.ts";
    }

    private static string Clean(string text)
    {
        var bad = Path.GetInvalidFileNameChars().Concat(['\'', '"', '{', '}', ',', '=', '#']).ToHashSet();
        var cleaned = new string(text.Select(c => bad.Contains(c) ? '_' : c).ToArray()).Trim(' ', '.');
        if (cleaned.Length == 0) cleaned = "Recording";
        return cleaned.Length > 80 ? cleaned[..80].TrimEnd() : cleaned;
    }
}
