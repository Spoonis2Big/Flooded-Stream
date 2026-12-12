using System.Collections.ObjectModel;
using System.Diagnostics;
using System.IO;
using System.Windows.Data;
using System.Windows.Threading;
using FadedStreamz.Core;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using LibVLCSharp.Shared;

namespace FadedStreamz.App;

/// <summary>DVR: record now, schedule from the guide, and the Recordings page.</summary>
public partial class MainViewModel
{
    private const string RecordingsFile = "recordings.dat";

    /// <summary>"Record now" without guide data records until stopped, up to this long.</summary>
    private static readonly TimeSpan ManualRecordingLimit = TimeSpan.FromHours(4);

    private Recorder _recorder = null!;
    private readonly DispatcherTimer _recordingTimer = new() { Interval = TimeSpan.FromSeconds(5) };
    private HashSet<(string Url, DateTimeOffset Start)> _scheduledProgrammes = [];

    public ObservableCollection<RecordingItem> Recordings { get; } = [];
    public ListCollectionView RecordingsView { get; private set; } = null!;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsPlayerVisible))]
    private bool _isRecordingsVisible;

    [ObservableProperty] private string _recordingsFolder = "";

    public bool IsAnyRecording => Recordings.Any(r => r.IsRecording);

    public bool IsPlayingChannelRecording =>
        PlayingChannel is not null && Recordings.Any(r => r.IsRecording && r.Model.StreamUrl == PlayingChannel.StreamUrl);

    /// <summary>The scheduled or active recording for the programme selected in the guide, if any.</summary>
    public RecordingItem? SelectedBlockRecording => SelectedBlock is null ? null : FindRecording(
        SelectedBlock.Channel.StreamUrl, SelectedBlock.Block.Programme.Start);

    public bool CanRecordSelectedBlock => SelectedBlock is not null && SelectedBlock.Block.Programme.Stop > DateTimeOffset.Now;

    private static string DefaultRecordingsFolder =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyVideos), "Flooded Stream");

    private void InitRecordings()
    {
        _recorder = new Recorder(_libVlc);
        _recorder.Interrupted += (id, reason) => OnUi(() => OnRecordingInterrupted(id, reason));

        RecordingsFolder = string.IsNullOrWhiteSpace(_settings.RecordingsFolder) ? DefaultRecordingsFolder : _settings.RecordingsFolder;

        foreach (var r in SecureStore.Load<List<Recording>>(RecordingsFile) ?? [])
        {
            // Flooded Stream was closed (or crashed) mid-recording last time. If the programme is still on,
            // it will be picked up again (into a new file); otherwise keep whatever was captured.
            if (r.State == RecordingState.Recording)
            {
                if (r.End > DateTimeOffset.Now) r.State = RecordingState.Scheduled;
                else FinishState(r, "Flooded Stream was closed while this was recording.");
            }
            Recordings.Add(new RecordingItem(r));
        }

        RecordingsView = (ListCollectionView)CollectionViewSource.GetDefaultView(Recordings);
        RecordingsView.CustomSort = Comparer<RecordingItem>.Create(RecordingItem.Compare);

        RefreshScheduledProgrammes();
        _recordingTimer.Tick += (_, _) => ProcessSchedule();
        _recordingTimer.Start();
        ProcessSchedule();
    }

    // ---------- Scheduling engine ----------

    private void ProcessSchedule()
    {
        var due = RecordingPlanner.Due(Recordings.Select(r => r.Model), DateTimeOffset.Now);

        foreach (var r in due.Missed) Item(r).State = RecordingState.Missed;
        foreach (var r in due.ToStart) StartRecording(Item(r));
        foreach (var r in due.ToStop) _ = FinishRecordingAsync(Item(r), reason: null);

        foreach (var item in Recordings.Where(r => r.IsRecording)) item.SizeText = FileSizeText(item.Model.FilePath);

        if (!due.IsEmpty) RecordingsChanged();
    }

    private RecordingItem Item(Recording r) => Recordings.First(i => i.Model == r);

    private void StartRecording(RecordingItem item)
    {
        try
        {
            item.Model.FilePath = UniquePath(Path.Combine(RecordingsFolder, RecordingPlanner.FileName(item.Model)));
            _recorder.Start(item.Model);
            item.State = RecordingState.Recording;
            item.Error = null;
            Status = $"Recording “{item.Title}”.";
        }
        catch (Exception ex)
        {
            item.State = RecordingState.Failed;
            item.Error = $"Couldn't start: {ex.Message}";
        }
    }

    /// <summary>Stops the recorder and decides whether the file is a usable recording.</summary>
    private async Task FinishRecordingAsync(RecordingItem item, string? reason)
    {
        if (DateTimeOffset.Now < item.Model.End) item.Model.End = DateTimeOffset.Now; // show when it really stopped
        await _recorder.StopAsync(item.Model.Id);
        FinishState(item.Model, reason);
        item.State = item.Model.State; // raise change notifications
        item.Error = item.Model.Error;
        item.NotifyTimesChanged();
        item.SizeText = FileSizeText(item.Model.FilePath);
        Status = item.IsCompleted ? $"Recorded “{item.Title}”." : $"Recording “{item.Title}” failed.";
        RecordingsChanged();
    }

    private static void FinishState(Recording r, string? reason)
    {
        var hasData = File.Exists(r.FilePath) && new FileInfo(r.FilePath).Length > 0;
        r.State = hasData ? RecordingState.Completed : RecordingState.Failed;
        r.Error = hasData ? reason : reason ?? "No video was received from the stream.";
    }

    private void OnRecordingInterrupted(Guid id, string reason)
    {
        var item = Recordings.FirstOrDefault(r => r.Model.Id == id);
        if (item is null || !item.IsRecording || !_recorder.IsActive(id)) return;
        _ = FinishRecordingAsync(item, $"{reason} Stopped at {DateTime.Now:t}.");
    }

    private void RecordingsChanged()
    {
        SecureStore.Save(RecordingsFile, Recordings.Select(r => r.Model).ToList());
        RecordingsView.Refresh();
        RefreshScheduledProgrammes();
        OnPropertyChanged(nameof(IsAnyRecording));
        OnPropertyChanged(nameof(IsPlayingChannelRecording));
        OnPropertyChanged(nameof(SelectedBlockRecording));
        OnPropertyChanged(nameof(CanRecordSelectedBlock));
    }

    /// <summary>Updates the red "will record" dots in the guide.</summary>
    private void RefreshScheduledProgrammes()
    {
        _scheduledProgrammes = Recordings
            .Where(r => r.Model.IsActive && r.Model.ProgrammeStart is not null)
            .Select(r => (r.Model.StreamUrl, r.Model.ProgrammeStart!.Value))
            .ToHashSet();
        if (_channels.Count > 0) ApplyGuideLayout(GuideLayout, jumpToNow: false);
    }

    private bool IsProgrammeScheduled(Channel channel, Programme programme) =>
        _scheduledProgrammes.Contains((channel.StreamUrl, programme.Start));

    private RecordingItem? FindRecording(string url, DateTimeOffset programmeStart) =>
        Recordings.FirstOrDefault(r => r.Model.IsActive && r.Model.StreamUrl == url && r.Model.ProgrammeStart == programmeStart);

    partial void OnSelectedBlockChanged(GuideBlockItem? value)
    {
        OnPropertyChanged(nameof(SelectedBlockRecording));
        OnPropertyChanged(nameof(CanRecordSelectedBlock));
    }

    partial void OnPlayingChannelChanged(ChannelItem? value) => OnPropertyChanged(nameof(IsPlayingChannelRecording));

    partial void OnIsRecordingsVisibleChanged(bool value)
    {
        if (!value) return;
        IsGuideVisible = false;
        IsLibraryVisible = false;
    }

    partial void OnRecordingsFolderChanged(string value)
    {
        _settings.RecordingsFolder = string.Equals(value, DefaultRecordingsFolder, StringComparison.OrdinalIgnoreCase) ? "" : value;
        _settings.Save();
    }

    // ---------- Commands ----------

    /// <summary>Player button: records the current programme (or up to 4 hours), or stops that recording.</summary>
    [RelayCommand]
    private void RecordNow()
    {
        var channel = PlayingChannel;
        if (channel is null || IsOnDemand)
            return; // nothing live is playing (watching a movie, episode or recording)

        var active = Recordings.FirstOrDefault(r => r.IsRecording && r.Model.StreamUrl == channel.StreamUrl);
        if (active is not null)
        {
            StopRecording(active);
            return;
        }

        var now = DateTimeOffset.Now;
        var current = _guide.Now(channel.Channel, now);
        var recording = current is not null
            ? RecordingPlanner.ForProgramme(channel.Channel, current)
            : new Recording
            {
                ChannelName = channel.Name,
                StreamUrl = channel.StreamUrl,
                Title = channel.Name,
                Start = now,
                End = now + ManualRecordingLimit,
                State = RecordingState.Scheduled,
            };

        var existing = current is null ? null : FindRecording(channel.StreamUrl, current.Start);
        if (existing is not null) Recordings.Remove(existing); // replace a scheduled one with "start now"

        var item = new RecordingItem(recording);
        Recordings.Add(item);
        StartRecording(item);
        RecordingsChanged();
    }

    /// <summary>Guide button: schedule the selected programme, or cancel its recording.</summary>
    [RelayCommand]
    private void ToggleSelectedBlockRecording()
    {
        if (SelectedBlock is not { } block) return;

        var existing = SelectedBlockRecording;
        if (existing is not null)
        {
            if (existing.IsRecording) StopRecording(existing);
            else CancelRecording(existing);
            return;
        }

        if (!CanRecordSelectedBlock) return;
        var item = new RecordingItem(RecordingPlanner.ForProgramme(block.Channel.Channel, block.Block.Programme));
        Recordings.Add(item);
        Status = $"“{item.Title}” will be recorded {item.Model.Start.LocalDateTime:ddd} at {item.Model.Start.LocalDateTime:t}. Keep Flooded Stream open.";
        ProcessSchedule(); // starts it straight away if it's already on
        RecordingsChanged();
    }

    [RelayCommand]
    private void StopRecording(RecordingItem? item)
    {
        if (item is not { IsRecording: true }) return;
        _ = FinishRecordingAsync(item, reason: null);
    }

    [RelayCommand]
    private void CancelRecording(RecordingItem? item)
    {
        if (item is not { IsScheduled: true }) return;
        item.State = RecordingState.Cancelled;
        Status = $"Cancelled recording “{item.Title}”.";
        RecordingsChanged();
    }

    /// <summary>Removes a finished entry from the list. The recorded file is kept.</summary>
    [RelayCommand]
    private void RemoveRecording(RecordingItem? item)
    {
        if (item is not { IsFinished: true }) return;
        Recordings.Remove(item);
        RecordingsChanged();
    }

    [RelayCommand]
    private void PlayRecording(RecordingItem? item)
    {
        if (item is not { IsCompleted: true } || !File.Exists(item.Model.FilePath))
        {
            Status = "That recording's file can't be found.";
            return;
        }

        PlayOnDemand([item.Model.FilePath], $"{item.Title} (recording)");
    }

    [RelayCommand]
    private void ShowRecordingFile(RecordingItem? item)
    {
        if (item is null || !File.Exists(item.Model.FilePath)) { OpenRecordingsFolder(); return; }
        Process.Start("explorer.exe", $"/select,\"{item.Model.FilePath}\"");
    }

    [RelayCommand]
    private void OpenRecordingsFolder()
    {
        Directory.CreateDirectory(RecordingsFolder);
        Process.Start("explorer.exe", $"\"{RecordingsFolder}\"");
    }

    /// <summary>Called when the window closes: stops active recordings and keeps what was captured.</summary>
    private void ShutdownRecordings()
    {
        _recordingTimer.Stop();
        _recorder.Dispose(); // stops and closes every output file
        foreach (var item in Recordings.Where(r => r.IsRecording))
            FinishState(item.Model, "Stopped when Flooded Stream was closed.");
        SecureStore.Save(RecordingsFile, Recordings.Select(r => r.Model).ToList());
    }

    private static string UniquePath(string path)
    {
        if (!File.Exists(path)) return path;
        var dir = Path.GetDirectoryName(path)!;
        var name = Path.GetFileNameWithoutExtension(path);
        var ext = Path.GetExtension(path);
        for (var i = 2; ; i++)
        {
            var candidate = Path.Combine(dir, $"{name} ({i}){ext}");
            if (!File.Exists(candidate)) return candidate;
        }
    }

    private static string? FileSizeText(string path) =>
        File.Exists(path) ? RecordingItem.FormatSize(new FileInfo(path).Length) : null;
}
