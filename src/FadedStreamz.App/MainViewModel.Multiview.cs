using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;

namespace FadedStreamz.App;

/// <summary>
/// Multiview: up to four live channels at once, in a 2×2 grid. The selected tile (outlined) is where the next channel
/// picked in the list (or with Page Up / Down) goes, and the one heard; when it is empty, the last one heard keeps
/// the sound until a channel is picked for it. Double-clicking a tile fills the player with it
/// while the others keep playing, muted. Leaving goes back to the single player on the heard channel.
/// No cap on the number of tiles: the provider may refuse streams beyond its connection limit.
/// </summary>
public partial class MainViewModel
{
    public const int MultiviewSlots = 4;

    public IReadOnlyList<MultiviewTile> Tiles { get; private set; } = [];
    private int _heard;   // selected: the outlined tile
    private int _audible; // the tile with the sound: the selected one, or the last one heard while that is empty

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsPlayerVisible), nameof(IsMultiviewVisible))]
    private bool _isMultiview;

    /// <summary>The tile filling the player, or null for the grid.</summary>
    [ObservableProperty] private int? _expandedTile;

    public bool IsMultiviewVisible => IsMultiview && !IsGuideVisible && !IsRecordingsVisible && !IsLibraryVisible;

    private void InitMultiview()
    {
        Tiles = Enumerable.Range(0, MultiviewSlots).Select(i => new MultiviewTile(_libVlc, i)
        {
            Selected = SelectTile,
            ExpandToggled = ToggleExpand,
            Removed = RemoveTile,
        }).ToList();
    }

    /// <summary>Opens multiview with the live channel playing (if any) in the first tile.</summary>
    [RelayCommand]
    private void StartMultiview()
    {
        if (IsMultiview) return;
        var current = IsOnDemand ? null : PlayingChannel;
        BeforeMediaChange(onDemandUrl: null);
        ThreadPool.QueueUserWorkItem(_ => Player.Stop());
        PlayingChannel = null;
        IsGuideVisible = IsRecordingsVisible = IsLibraryVisible = false;
        Section = LibrarySection.Live;
        ExpandedTile = null;
        IsMultiview = true;
        // The channel playing carries on in the first tile, heard; the second is selected, ready for the next pick.
        _audible = 0;
        if (current is not null) Tiles[0].Play(current);
        SelectTile(Tiles[current is null ? 0 : 1]);
        Status = "Multiview: click a tile, then a channel in the list. Double-click a tile to fill the player; Esc leaves.";
    }

    /// <summary>Back to the single player, on the channel that was heard.</summary>
    [RelayCommand]
    private void ExitMultiview()
    {
        if (!IsMultiview) return;
        var heard = Tiles[_heard].Channel ?? Tiles[_audible].Channel;
        CloseTiles();
        if (heard is null) { Status = "Left multiview."; return; }
        if (SelectedChannel == heard) Play(heard);
        else SelectedChannel = heard; // plays it
    }

    /// <summary>Stops every tile and leaves multiview, playing nothing (a movie or recording is about to start).</summary>
    private void CloseTiles()
    {
        if (!IsMultiview) return;
        foreach (var t in Tiles) if (!t.IsEmpty) t.Clear();
        ExpandedTile = null;
        IsMultiview = false;
    }

    /// <summary>A channel picked in the list (or the guide, or with Page Up / Down) goes into the heard tile.</summary>
    private void PutInHeardTile(ChannelItem item)
    {
        var tile = Tiles[_heard];
        if (tile.Channel == item) return;
        tile.Play(item);
        _audible = tile.Index;
        ApplyTileSound();
        Status = $"Multiview: {item.Name} in view {tile.Index + 1}.";
    }

    private void SelectTile(MultiviewTile tile)
    {
        _heard = tile.Index;
        if (!tile.IsEmpty) _audible = tile.Index;
        ApplyTileSound();
        // The list shows the heard tile's channel; an empty tile clears it, so any channel can be picked for it.
        SelectedChannel = tile.Channel;
    }

    private void ToggleExpand(MultiviewTile tile)
    {
        if (tile.IsEmpty) return;
        SelectTile(tile);
        ExpandedTile = ExpandedTile == tile.Index ? null : tile.Index;
    }

    private void RemoveTile(MultiviewTile tile)
    {
        tile.Clear();
        if (ExpandedTile == tile.Index) ExpandedTile = null;
        if (tile.Index == _audible || tile.Index == _heard)
        {
            var next = Tiles.FirstOrDefault(t => !t.IsEmpty);
            if (next is not null) _audible = next.Index;
            SelectTile(next ?? tile);
        }
    }

    /// <summary>Esc: from a filled player back to the grid, then out of multiview.</summary>
    public void MultiviewBack()
    {
        if (ExpandedTile is not null) ExpandedTile = null;
        else ExitMultiview();
    }

    private void ApplyTileSound()
    {
        foreach (var t in Tiles) t.SetSound(t.Index == _audible && !t.IsEmpty, t.Index == _heard, Volume, IsMuted);
    }

    partial void OnIsGuideVisibleChanged(bool oldValue, bool newValue) => OnPropertyChanged(nameof(IsMultiviewVisible));
    partial void OnIsRecordingsVisibleChanged(bool oldValue, bool newValue) => OnPropertyChanged(nameof(IsMultiviewVisible));
    partial void OnIsLibraryVisibleChanged(bool oldValue, bool newValue) => OnPropertyChanged(nameof(IsMultiviewVisible));

    private void DisposeMultiview()
    {
        foreach (var t in Tiles) t.Dispose();
    }
}
