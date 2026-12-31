using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Globalization;
using System.Windows.Data;
using FadedStreamz.Core;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;

namespace FadedStreamz.App;

public enum LibrarySection { Live, Movies, Series }

/// <summary>Movies and Series sections: categories, poster grid, details, seasons and episodes.</summary>
public partial class MainViewModel
{
    private const int RecentlyAddedCount = 100;

    private IVodLibrary? _library;
    private PlaylistLibrary? _playlistLibrary;
    private readonly Dictionary<VodKind, VodCatalog> _catalogs = [];
    private List<VodItem> _libraryItems = [];
    private HashSet<VodItem> _recentlyAdded = [];
    private CancellationTokenSource? _detailsCts;
    private TmdbClient? _tmdb;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsLiveSection), nameof(IsMoviesSection), nameof(IsSeriesSection), nameof(IsVodSection),
        nameof(ShowsLiveList), nameof(ShowsVodCategories), nameof(LibraryTitle))]
    private LibrarySection _section;

    public bool IsLiveSection { get => Section == LibrarySection.Live; set { if (value) Section = LibrarySection.Live; } }
    public bool IsMoviesSection { get => Section == LibrarySection.Movies; set { if (value) Section = LibrarySection.Movies; } }
    public bool IsSeriesSection { get => Section == LibrarySection.Series; set { if (value) Section = LibrarySection.Series; } }
    public bool IsVodSection => Section != LibrarySection.Live;

    public ObservableCollection<CategoryItem> VodCategories { get; } = [];

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(LibraryTitle))]
    private CategoryItem? _activeVodCategory;

    [ObservableProperty] private ICollectionView? _libraryView;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsPlayerVisible))]
    private bool _isLibraryVisible;

    [ObservableProperty] private string? _libraryMessage;
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(SelectedIsMovie), nameof(SelectedIsSeries), nameof(DetailsPosterUrl), nameof(DetailsSubtitle))]
    private VodItem? _selectedVod;

    public bool SelectedIsMovie => SelectedVod?.Kind == VodKind.Movie;
    public bool SelectedIsSeries => SelectedVod?.Kind == VodKind.Series;
    [ObservableProperty] private VodDetails? _vodDetails;
    [ObservableProperty] private bool _isLoadingDetails;
    [ObservableProperty] private Season? _selectedSeason;
    [ObservableProperty] private string _playButtonText = "Play";

    public string LibraryTitle => IsSearching ? $"{SectionName} matching “{SearchText.Trim()}”"
        : ActiveVodCategory?.Name ?? (Section == LibrarySection.Series ? "Series" : "Movies");
    public string SectionName => Section == LibrarySection.Series ? "Series" : "Movies";

    /// <summary>
    /// Called after a playlist loads. An Xtream login gets the full library (posters, plots, seasons)
    /// from the provider's API; otherwise the playlist's own movie/series entries are used.
    /// </summary>
    private void SetupLibrary(PlaylistLibrary playlistLibrary)
    {
        _playlistLibrary = playlistLibrary;
        _library = XtreamAccount.TryParse(PlaylistSource, out var account)
            ? new XtreamLibrary(_http, account)
            : playlistLibrary;
        _catalogs.Clear();
        _catalogLoads.Clear();
        ResetSearchable();
        if (IsVodSection) _ = ShowCatalogAsync();
    }

    partial void OnSectionChanged(LibrarySection value)
    {
        OnPropertyChanged(nameof(SectionName));
        if (!_openingResult)
        {
            _pendingVod = null;
            SearchText = "";
        }
        if (value == LibrarySection.Live)
        {
            IsLibraryVisible = false;
            SelectedVod = null;
            return;
        }

        IsGuideVisible = false;
        IsRecordingsVisible = false;
        IsLibraryVisible = true;
        _ = ShowCatalogAsync();
    }

    /// <summary>Shows the library again (e.g. after watching something, or clicking the section tab again).</summary>
    public void ShowLibrary()
    {
        if (!IsVodSection) return;
        IsGuideVisible = false;
        IsRecordingsVisible = false;
        IsLibraryVisible = true;
    }

    partial void OnIsLibraryVisibleChanged(bool value)
    {
        if (!value) return;
        IsGuideVisible = false;
        IsRecordingsVisible = false;
    }

    private readonly Dictionary<VodKind, Task<VodCatalog>> _catalogLoads = [];

    /// <summary>
    /// All movies or all series, downloaded once (the library page and search ask for the same). The provider's API may
    /// be blocked, empty or not Xtream after all: then the playlist's own entries are used.
    /// </summary>
    private async Task<VodCatalog> CatalogAsync(VodKind kind)
    {
        if (_catalogs.TryGetValue(kind, out var loaded)) return loaded;
        if (!_catalogLoads.TryGetValue(kind, out var load)) _catalogLoads[kind] = load = LoadAsync(_library!, _playlistLibrary);
        try
        {
            var catalog = await load;
            if (_catalogLoads.GetValueOrDefault(kind) == load) _catalogs[kind] = catalog; // not when another playlist was loaded since
            return catalog;
        }
        catch when (_catalogLoads.GetValueOrDefault(kind) == load)
        {
            _catalogLoads.Remove(kind); // tried again next time
            throw;
        }

        async Task<VodCatalog> LoadAsync(IVodLibrary library, PlaylistLibrary? playlist)
        {
            var fallback = library is XtreamLibrary && playlist is { IsEmpty: false } ? playlist : null;
            try
            {
                var catalog = await library.LoadAsync(kind);
                if (catalog.Items.Count > 0 || fallback is null) return catalog;
            }
            catch (Exception) when (fallback is not null) { }
            return await fallback.LoadAsync(kind);
        }
    }

    private async Task ShowCatalogAsync()
    {
        var section = Section;
        var kind = section == LibrarySection.Series ? VodKind.Series : VodKind.Movie;
        var noun = kind == VodKind.Series ? "series" : "movies";

        VodCategories.Clear();
        LibraryView = null;
        SelectedVod = null;
        ActiveVodCategory = null;

        if (_library is null)
        {
            LibraryMessage = "Load a playlist or sign in with an Xtream Codes account (⚙) to see movies and series.";
            return;
        }

        VodCatalog catalog;
        if (!_catalogs.ContainsKey(kind)) LibraryMessage = $"Loading {noun}…";
        try
        {
            catalog = await CatalogAsync(kind);
        }
        catch (Exception ex)
        {
            if (Section == section) LibraryMessage = $"Couldn't load {noun}: {ex.Message}";
            return;
        }

        if (Section != section) return; // the user switched sections while this was loading

        // Look-alike categories merged, A–Z, hidden ones left out, newest first.
        RebuildHiddenList();
        catalog = catalog.Tidied(HiddenVodIds(kind));
        _libraryItems = catalog.Items.ToList();
        _recentlyAdded = _libraryItems.Where(i => i.Added is not null)
            .OrderByDescending(i => i.Added).Take(RecentlyAddedCount).ToHashSet();

        var all = new CategoryItem(CategoryKind.All, $"All {noun}", "▦") { Count = _libraryItems.Count };
        VodCategories.Add(all);
        if (_recentlyAdded.Count > 0)
            VodCategories.Add(new CategoryItem(CategoryKind.Favorites, "Recently added", "✦") { Count = _recentlyAdded.Count });

        var counts = _libraryItems.SelectMany(i => (IEnumerable<string?>)[i.CategoryId, .. i.MoreCategoryIds ?? []]).OfType<string>()
            .GroupBy(id => id).ToDictionary(g => g.Key, g => g.Count());
        foreach (var c in catalog.Categories)
            if (counts.TryGetValue(c.Id, out var n))
                VodCategories.Add(new CategoryItem(CategoryKind.Group, c.Name, Initial(c.Name), c.Id, c.Id) { Count = n });

        var view = new ListCollectionView(_libraryItems) { Filter = VodFilter };
        LibraryView = view;
        ActiveVodCategory = all;
        OpenPendingVod();

        LibraryMessage = _libraryItems.Count > 0 ? null
            : _library is PlaylistLibrary
                ? $"Your playlist doesn't include any {noun}. They appear here when you sign in with an Xtream Codes account (⚙), or when the playlist includes them."
                : $"This account doesn't have any {noun}.";
    }

    private bool VodFilter(object o)
    {
        var item = (VodItem)o;
        if (IsSearching) return MatchesSearch(item); // in every category
        return ActiveVodCategory?.Kind switch
        {
            null or CategoryKind.All => true,
            CategoryKind.Favorites => _recentlyAdded.Contains(item), // "Recently added"
            _ => ActiveVodCategory.Group is { } id && item.InCategory(id),
        };
    }

    partial void OnActiveVodCategoryChanged(CategoryItem? value)
    {
        if (value is null) return;
        SelectedVod = null;
        LibraryView?.Refresh();
        ShowLibrary();
    }

    // ---------- Details ----------

    partial void OnSelectedVodChanged(VodItem? value)
    {
        _detailsCts?.Cancel();
        VodDetails = null;
        SelectedSeason = null;
        if (value is null) return;

        UpdatePlayButton();
        _ = LoadDetailsAsync(value);
    }

    private async Task LoadDetailsAsync(VodItem item)
    {
        var cts = _detailsCts = new CancellationTokenSource();
        IsLoadingDetails = true;
        try
        {
            var lookup = FindOnTmdbAsync(item, cts.Token);
            var details = _library is null ? VodDetails.None : await _library.GetDetailsAsync(item, cts.Token);
            details = TmdbParser.Fill(details, await lookup);
            if (cts.IsCancellationRequested) return;
            VodDetails = details;
            SelectedSeason = details.Seasons?.FirstOrDefault();
        }
        catch (OperationCanceledException) { }
        catch (Exception ex)
        {
            if (!cts.IsCancellationRequested)
            {
                VodDetails = VodDetails.None;
                Status = $"Couldn't load details for “{item.Name}”: {ex.Message}";
            }
        }
        finally
        {
            if (!cts.IsCancellationRequested) IsLoadingDetails = false;
        }
    }

    /// <summary>TMDB's details for an item, when the user has set a key. Failures are shown, never thrown.</summary>
    private async Task<TmdbInfo?> FindOnTmdbAsync(VodItem item, CancellationToken ct)
    {
        var key = TmdbKey.Trim();
        if (key.Length == 0) return null;
        if (_tmdb?.Key != key) _tmdb = new TmdbClient(_http, key, CultureInfo.CurrentUICulture.Name is { Length: > 0 } lang ? lang : "en-US");
        try
        {
            return await _tmdb.FindAsync(item.Kind, item.Name, item.Year, ct);
        }
        catch (OperationCanceledException) { return null; }
        catch (Exception ex)
        {
            if (!ct.IsCancellationRequested) Status = ex is TmdbKeyException ? ex.Message : $"Couldn't reach TMDB: {ex.Message}";
            return null;
        }
    }

    private LogoDirectory? _logoDirectory;

    private static readonly string LogoCacheFile = System.IO.Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Flooded Stream", "iptv-org-logos.tsv");

    partial void OnIptvOrgLogosChanged(bool value)
    {
        _settings.IptvOrgLogos = value;
        _settings.Save();
        if (value) _ = FillDirectoryLogosAsync(_channels);
        else foreach (var c in _channels) c.DirectoryLogoUrl = null;
    }

    /// <summary>Gives channels without a logo one from the iptv-org directory, when that's turned on.</summary>
    private async Task FillDirectoryLogosAsync(IReadOnlyList<ChannelItem> channels)
    {
        if (!IptvOrgLogos || channels.Count == 0) return;
        try
        {
            _logoDirectory ??= await LogoDirectory.LoadAsync(_http, LogoCacheFile);
            var directory = _logoDirectory;
            var found = await Task.Run(() => channels
                .Where(c => c.Channel.LogoUrl is null)
                .Select(c => (Item: c, Url: directory.LogoFor(c.Channel)))
                .Where(x => x.Url is not null)
                .ToList());
            if (!IptvOrgLogos) return; // turned off while loading
            foreach (var (item, url) in found) item.DirectoryLogoUrl = url;
        }
        catch (Exception ex)
        {
            Status = $"Couldn't get channel logos from iptv-org: {ex.Message}";
        }
    }

    partial void OnTmdbKeyChanged(string value)
    {
        _settings.TmdbKey = value.Trim();
        _settings.Save();
    }

    /// <summary>The poster on the details page: the provider's, or TMDB's when the provider has none.</summary>
    public string? DetailsPosterUrl => SelectedVod?.PosterUrl ?? VodDetails?.PosterUrl;

    /// <summary>Year and rating on the details page, with TMDB filling the provider's blanks.</summary>
    public string? DetailsSubtitle => SelectedVod is null ? null
        : (SelectedVod with { Year = SelectedVod.Year ?? VodDetails?.Year, Rating = SelectedVod.Rating ?? VodDetails?.Rating }).Subtitle;

    partial void OnVodDetailsChanged(VodDetails? value)
    {
        OnPropertyChanged(nameof(DetailsPosterUrl));
        OnPropertyChanged(nameof(DetailsSubtitle));
    }

    private void UpdatePlayButton()
    {
        PlayButtonText = SelectedVod?.StreamUrl is { } url && _settings.WatchPositions.TryGetValue(url, out var ms)
            ? $"Resume from {Format(TimeSpan.FromMilliseconds(ms))}"
            : "Play";
    }

    [RelayCommand]
    private void CloseVod() => SelectedVod = null;

    [RelayCommand]
    private void PlayMovie()
    {
        if (SelectedVod is { StreamUrl: not null } movie) PlayOnDemand(movie.StreamUrls, movie.Name);
    }

    [RelayCommand]
    private void PlayEpisode(Episode? episode)
    {
        if (episode is null) return;
        var show = SelectedVod?.Name;
        PlayOnDemand(episode.StreamUrls, show is null ? episode.Title : $"{show} · {episode.Label} {episode.Title}");
    }
}
