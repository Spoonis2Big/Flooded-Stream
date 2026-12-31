using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Net.Http;
using System.Windows;
using System.Windows.Data;
using System.Windows.Threading;
using FadedStreamz.Core;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using LibVLCSharp.Shared;

namespace FadedStreamz.App;

public partial class MainViewModel : ObservableObject, IDisposable
{
    private readonly LibVLC _libVlc = new("--no-video-title-show");
    private readonly HttpClient _http = new() { Timeout = TimeSpan.FromMinutes(3) };
    private readonly SourceLoader _loader;
    private readonly AppSettings _settings = AppSettings.Load();
    private readonly DispatcherTimer _guideTimer = new() { Interval = TimeSpan.FromSeconds(30) };
    private List<ChannelItem> _channels = [];
    private EpgIndex _guide = EpgIndex.Empty;

    public MediaPlayer Player { get; }
    public ObservableCollection<CategoryItem> Categories { get; } = [];
    private readonly CategoryItem _allCategory = new(CategoryKind.All, "All channels", "▦");
    private readonly CategoryItem _favoritesCategory = new(CategoryKind.Favorites, "Favorites", "★");

    /// <summary>True while the sidebar shows the category list; false while it shows a category's channels.</summary>
    [ObservableProperty] private bool _isBrowsingCategories = true;

    /// <summary>The category whose channels are listed (and shown in the guide).</summary>
    [ObservableProperty] private CategoryItem? _activeCategory;

    /// <summary>Bound to the category list's selection; picking one opens it.</summary>
    [ObservableProperty] private CategoryItem? _selectedCategory;

    /// <summary>How the playlist's groups are folded into sections, and which are hidden.</summary>
    private ChannelCatalog _catalog = new([]);

    /// <summary>Above a section's channels (or one of its groups'): the section, then each of its groups.</summary>
    [ObservableProperty] private IReadOnlyList<CategoryItem> _sectionPills = [];

    /// <summary>Hidden categories, for the settings panel.</summary>
    public ObservableCollection<HiddenCategoryItem> HiddenCategories { get; } = [];
    [ObservableProperty] private bool _hasHiddenCategories;

    [ObservableProperty] private ICollectionView? _channelsView;
    [ObservableProperty] private string _playlistSource;
    [ObservableProperty] private string _guideSource;
    [ObservableProperty] private string _xtreamServer = "";
    [ObservableProperty] private string _xtreamUsername = "";
    [ObservableProperty] private string _tmdbKey = "";
    [ObservableProperty] private bool _iptvOrgLogos;
    [ObservableProperty] private string _searchText = "";
    [ObservableProperty] private ChannelItem? _selectedChannel;
    [ObservableProperty] private ChannelItem? _playingChannel;
    [ObservableProperty] private string _status = "Add a playlist to get started.";
    [ObservableProperty] private bool _isSetupOpen;
    [ObservableProperty] private int _volume;
    [ObservableProperty] private bool _isMuted;

    [ObservableProperty]
    [NotifyCanExecuteChangedFor(nameof(LoadCommand))]
    private bool _isBusy;

    // ---------- Guide grid state ----------

    private static readonly TimeSpan GuideSpan = TimeSpan.FromHours(24);
    private const double PixelsPerMinute = 5; // 30 minutes = 150 px
    private double _guideViewportWidth;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsPlayerVisible))]
    private bool _isGuideVisible;

    /// <summary>The video area shows when neither the guide nor the Recordings page is open.</summary>
    public bool IsPlayerVisible => !IsMultiview && !IsGuideVisible && !IsRecordingsVisible && !IsLibraryVisible;
    [ObservableProperty] private GuideLayout _guideLayout = GuideLayout.Around(DateTimeOffset.Now, GuideSpan, PixelsPerMinute);
    [ObservableProperty] private IReadOnlyList<TimeTick> _guideTicks = [];
    [ObservableProperty] private double _guideScrollMax;
    [ObservableProperty] private double _nowLineX;
    [ObservableProperty] private GuideBlockItem? _selectedBlock;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(GuideShift))]
    private double _guideOffset;

    /// <summary>How far the programme strips are shifted left by horizontal scrolling.</summary>
    public double GuideShift => -GuideOffset;

    public bool HasGuide => _guide.ChannelCount > 0;

    public MainViewModel()
    {
        _http.DefaultRequestHeaders.UserAgent.ParseAdd("FloodedStream/0.1");
        _loader = new SourceLoader(_http);

        Player = new MediaPlayer(_libVlc);
        Player.Playing += (_, _) => ThreadPool.QueueUserWorkItem(_ => OnPlayerPlaying());
        Player.Paused += (_, _) => OnUi(() => IsPaused = true);
        Player.Playing += (_, _) => OnUi(OnPlayerStarted);
        Player.EncounteredError += (_, _) => OnUi(OnPlayerError);
        Player.EndReached += (_, _) => OnUi(OnPlayerEnded);

        _playlistSource = _settings.PlaylistSource;
        _guideSource = _settings.GuideSource;
        _volume = _settings.Volume;
        _tmdbKey = _settings.TmdbKey;
        _iptvOrgLogos = _settings.IptvOrgLogos;
        IsSetupOpen = string.IsNullOrWhiteSpace(_playlistSource);

        _guideTimer.Tick += (_, _) => _ = RefreshGuideAsync();
        _guideTimer.Start();

        InitRecordings();
        InitPlayback();
        InitMultiview();
    }

    /// <summary>Called once the window is shown: reloads the saved playlist.</summary>
    public async Task StartAsync(IReadOnlyList<string> args)
    {
        // Optional: FloodedStream.exe --playlist <url|file> --epg <url|file> --show-guide
        for (var i = 0; i < args.Count; i++)
        {
            switch (args[i])
            {
                case "--playlist" when i + 1 < args.Count: PlaylistSource = args[++i]; break;
                case "--epg" when i + 1 < args.Count: GuideSource = args[++i]; break;
                case "--show-guide": IsGuideVisible = true; break;
            }
        }

        if (string.IsNullOrWhiteSpace(PlaylistSource)) return;
        await LoadSourcesAsync(atLaunch: true);
    }

    // ---------- Loading ----------

    private bool CanLoad() => !IsBusy;

    [RelayCommand(CanExecute = nameof(CanLoad))]
    private Task LoadAsync() => LoadSourcesAsync(atLaunch: false);

    private static readonly string GuideCacheFolder = System.IO.Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Flooded Stream", "guide");

    private readonly GuideCache _guideCache = new(GuideCacheFolder);

    /// <summary>
    /// Loads the channels and the guide. The lists saved at the last launch show at once and the fresh ones replace
    /// them when they differ. At launch a guide saved in the last few hours isn't downloaded again; the Load button
    /// always downloads it.
    /// </summary>
    private async Task LoadSourcesAsync(bool atLaunch)
    {
        if (string.IsNullOrWhiteSpace(PlaylistSource))
        {
            Status = "Enter a playlist URL or choose a file.";
            IsSetupOpen = true;
            return;
        }

        IsBusy = true;
        var playlistSource = PlaylistSource.Trim();
        var guideSource = GuideSource.Trim();
        try
        {
            var saved = await Task.Run(() => ChannelCache.Load(playlistSource));
            if (saved is not null)
            {
                ShowChannels(saved, PlaylistLibrary.Split([]).Library, atLaunch);
                Status = $"{_channels.Count:N0} channels. Updating…";
            }
            else
            {
                Status = "Loading playlist…";
            }

            // The guide loads alongside the channels; it isn't needed to watch, so a failure isn't fatal.
            var guideTask = LoadGuideAsync(guideSource, atLaunch);

            string channelNote;
            try
            {
                var all = await _loader.LoadPlaylistAsync(playlistSource);
                // Movies and series in the playlist go to their own sections, not the live channel list.
                var (channels, playlistLibrary) = await Task.Run(() => PlaylistLibrary.Split(all));
                if (saved is null || !await Task.Run(() => ChannelCache.Same(saved, channels)))
                    ShowChannels(channels, playlistLibrary, atLaunch);
                else
                    SetupLibrary(playlistLibrary);
                _ = Task.Run(() => ChannelCache.Save(channels, playlistSource));

                _settings.PlaylistSource = playlistSource;
                _settings.GuideSource = guideSource;
                _settings.Save();
                IsSetupOpen = false;
                channelNote = $"{_channels.Count:N0} channels";
            }
            catch (Exception ex) when (saved is not null)
            {
                // The saved list stays: say so instead of replacing the channels.
                channelNote = $"{_channels.Count:N0} channels (couldn't update the list: {ex.Message})";
            }

            Status = string.IsNullOrWhiteSpace(guideSource) ? channelNote + " loaded." : channelNote + ". Loading TV guide…";
            var guideNote = await guideTask;
            Status = guideNote is null ? channelNote + " loaded." : $"{channelNote} · {guideNote}";
        }
        catch (Exception ex)
        {
            Status = $"Couldn't load: {ex.Message}";
            IsSetupOpen = true;
        }
        finally
        {
            IsBusy = false;
        }
    }

    /// <summary>
    /// Shows <paramref name="channels"/> as the channel list. The channel playing stays playing; at launch, the one
    /// watched last is started.
    /// </summary>
    private void ShowChannels(List<Channel> channels, PlaylistLibrary playlistLibrary, bool atLaunch)
    {
        SetupLibrary(playlistLibrary);

        var favorites = _settings.Favorites.ToHashSet();
        var playingUrl = PlayingChannel?.StreamUrl;
        var selectedUrl = SelectedChannel?.StreamUrl;
        _channels = channels.Select(c => new ChannelItem(c) { IsFavorite = c.StreamUrls.Any(favorites.Contains) }).ToList();

        var view = CollectionViewSource.GetDefaultView(_channels);
        view.Filter = Filter;
        ChannelsView = view;
        RebuildCategories();
        ApplyGuideLayout(GuideLayout.Around(DateTimeOffset.Now, GuideSpan, PixelsPerMinute), jumpToNow: true);
        _ = RefreshGuideAsync();
        _ = FillDirectoryLogosAsync(_channels);

        ChannelItem? Find(string? url) => url is null ? null : _channels.FirstOrDefault(c => c.Channel.StreamUrls.Contains(url));
        if (playingUrl is not null || selectedUrl is not null)
        {
            // The same channel in the new list, without starting it again.
            if (Find(playingUrl) is { } playing) PlayingChannel = playing;
            _reselecting = true;
            try { SelectedChannel = Find(selectedUrl); }
            finally { _reselecting = false; }
        }
        else if (atLaunch && Find(_settings.LastChannelUrl) is { } last)
        {
            SelectedChannel = last;
        }
    }

    /// <summary>
    /// Loads the guide: the copy saved last time shows at once, and is downloaded again when it's a few hours old or
    /// the user asked for a reload. Returns a note for the status line, or null without a guide source.
    /// </summary>
    private async Task<string?> LoadGuideAsync(string source, bool atLaunch)
    {
        if (string.IsNullOrWhiteSpace(source)) return null;
        var saved = await Task.Run(() => _guideCache.Load(source, DateTimeOffset.Now - GuideCache.KeepPast));
        if (saved is not null)
        {
            ShowGuide(saved.Guide);
            if (atLaunch && saved.IsFresh(DateTimeOffset.Now)) return $"guide data for {_guide.ChannelCount:N0}.";
        }
        try
        {
            var guide = await _loader.LoadGuideAsync(source);
            ShowGuide(guide);
            var now = DateTimeOffset.Now;
            _ = Task.Run(() => _guideCache.Save(guide, source, now, now - GuideCache.KeepPast));
            return $"guide data for {_guide.ChannelCount:N0}.";
        }
        catch (Exception ex)
        {
            return saved is not null
                ? $"guide data for {_guide.ChannelCount:N0} (couldn't update the guide: {ex.Message})."
                : $"TV guide couldn't be loaded: {ex.Message}";
        }
    }

    /// <summary>Set while the new list's copy of the selected channel is selected, so it doesn't start again.</summary>
    private bool _reselecting;

    private void ShowGuide(EpgIndex guide)
    {
        _guide = guide;
        OnPropertyChanged(nameof(HasGuide));
        ApplyGuideLayout(GuideLayout.Around(DateTimeOffset.Now, GuideSpan, PixelsPerMinute), jumpToNow: true);
        _ = RefreshGuideAsync();
    }

    /// <summary>Fills the playlist and guide fields from an Xtream Codes login.</summary>
    public void ApplyXtream(string password)
    {
        if (string.IsNullOrWhiteSpace(XtreamServer) || string.IsNullOrWhiteSpace(XtreamUsername))
        {
            Status = "Enter the server address and username.";
            return;
        }

        var server = XtreamServer.Contains("://") ? XtreamServer : "http://" + XtreamServer;
        var account = new XtreamAccount(server, XtreamUsername, password);
        PlaylistSource = account.PlaylistUrl;
        GuideSource = account.GuideUrl;
        LoadCommand.Execute(null);
    }

    public const string Uncategorized = "Uncategorized";

    /// <summary>The group a channel is listed under.</summary>
    public static string GroupOf(ChannelItem channel) => channel.Group ?? Uncategorized;

    /// <summary>
    /// Builds the category list: All, Favorites, then sections and groups A–Z (see <see cref="ChannelCatalog"/>).
    /// Look-alike groups were already merged by <see cref="Duplicates.MergeChannels"/>. Hidden categories are left
    /// out, and so are their channels, except from Favorites. The category that was open stays open.
    /// </summary>
    private void RebuildCategories()
    {
        var openKey = IsBrowsingCategories ? null : ActiveCategory?.Key;
        var openFavorites = !IsBrowsingCategories && ActiveCategory == _favoritesCategory;
        Categories.Clear();

        // A playlist without groups gets no "Uncategorized" category: it would be the same as All channels.
        var groups = _channels.Any(c => c.Group is not null) ? _channels.Select(GroupOf) : Enumerable.Empty<string>();
        _catalog = new ChannelCatalog(groups, _settings.HiddenCategories.ToHashSet(StringComparer.Ordinal), _settings.MovedCategories);
        var counts = _channels.GroupBy(GroupOf).ToDictionary(g => g.Key, g => g.Count(), StringComparer.Ordinal);

        _allCategory.Count = _channels.Count(c => !_catalog.IsHidden(GroupOf(c)));
        _favoritesCategory.Count = _channels.Count(c => c.IsFavorite);
        Categories.Add(_allCategory);
        Categories.Add(_favoritesCategory);

        foreach (var entry in _catalog.TopLevel)
        {
            if (!entry.IsSection)
            {
                Categories.Add(new CategoryItem(CategoryKind.Group, entry.Name, Initial(entry.Name), entry.Name, entry.Key)
                    { Count = counts.GetValueOrDefault(entry.Name) });
                continue;
            }
            var section = new CategoryItem(CategoryKind.Section, entry.Name, "≡", key: entry.Key)
                { Groups = entry.Groups, Count = entry.Groups.Sum(g => counts.GetValueOrDefault(g)) };
            section.Children = _catalog.Children[entry.Key]
                .Select(g => new CategoryItem(CategoryKind.Group, g.Name, Initial(g.Name), g.Name, g.Key)
                    { Parent = section, Count = counts.GetValueOrDefault(g.Name) })
                .ToList();
            Categories.Add(section);
        }

        var open = openFavorites ? _favoritesCategory
            : openKey is null ? null
            : Categories.Concat(Categories.SelectMany(c => c.Children)).FirstOrDefault(c => c.Key == openKey);
        SelectedCategory = null;
        ActiveCategory = open ?? _allCategory;
        IsBrowsingCategories = open is null;
        ChannelsView?.Refresh(); // what is hidden may have changed, even with the same category open
        RebuildHiddenList();
        UpdateSearchResults();
    }

    /// <summary>
    /// Where a live TV category can be moved to: what to call it, and the section for <see cref="MoveCategory"/>.
    /// Empty for movie and series categories, which the provider's categories are kept for.
    /// </summary>
    public IReadOnlyList<(string Label, string? Section)> MoveChoices(CategoryItem item)
    {
        if (item.Key is null || VodCategories.Contains(item)) return [];
        var choices = new List<(string, string?)>();
        if (_catalog.IsMoved(item.Key)) choices.Add(("Back to where it was", null));
        if (_catalog.CanStandAlone(item.Key)) choices.Add(($"On its own, outside {item.Parent?.Name}", ""));
        choices.AddRange(_catalog.MoveTargets(item.Key).Select(s => (s, (string?)s)));
        return choices;
    }

    /// <summary>
    /// Moves a live TV category, or all groups of a section, to another section ("": on its own; null: back to where
    /// it was sorted by itself).
    /// </summary>
    public void MoveCategory(CategoryItem item, string? section)
    {
        if (item.Key is null) return;
        _settings.MovedCategories = _catalog.AfterMoving(item.Key, section);
        _settings.Save();
        RebuildCategories();
        Status = section switch
        {
            null => $"“{item.Name}” is back where it was.",
            "" => $"“{item.Name}” is now on its own in the category list.",
            _ => $"Moved “{item.Name}” to “{section}”.",
        };
    }

    /// <summary>Opens a category from the pills above a section's channels.</summary>
    [RelayCommand]
    private void OpenCategory(CategoryItem? item)
    {
        if (item is null) return;
        ActiveCategory = item;
        IsBrowsingCategories = false;
    }

    /// <summary>Hides a live TV, movie or series category (from its right-click menu).</summary>
    public void HideCategory(CategoryItem item)
    {
        if (item.Key is null) return;
        if (VodCategories.Contains(item))
        {
            var kind = Section == LibrarySection.Series ? VodKind.Series : VodKind.Movie;
            _settings.HiddenVodCategories.Add($"{kind}:{item.Key}");
            _settings.Save();
            ResetSearchable();
            _ = ShowCatalogAsync();
        }
        else
        {
            _settings.HiddenCategories.Add(item.Key);
            _settings.Save();
            RebuildCategories();
        }
        Status = $"Hid “{item.Name}”. Show it again from ⚙ settings › Hidden categories.";
    }

    [RelayCommand]
    private void ShowHiddenCategory(HiddenCategoryItem? item)
    {
        if (item is null) return;
        if (item.IsVod)
        {
            _settings.HiddenVodCategories.Remove(item.Key);
            _settings.Save();
            ResetSearchable();
            if (IsVodSection) _ = ShowCatalogAsync();
            RebuildHiddenList();
        }
        else
        {
            _settings.HiddenCategories.Remove(item.Key);
            _settings.Save();
            RebuildCategories();
        }
    }

    /// <summary>The settings panel's list: live categories, then movies and series.</summary>
    private void RebuildHiddenList()
    {
        HiddenCategories.Clear();
        var known = new HashSet<string>(StringComparer.Ordinal);
        foreach (var e in _catalog.Hidden)
        {
            HiddenCategories.Add(new HiddenCategoryItem(e.IsSection ? $"Live TV · {e.Name} (section)" : $"Live TV · {e.Name}", e.Key, false));
            known.Add(e.Key);
        }
        foreach (var key in _settings.HiddenCategories.Where(k => !known.Contains(k)))
        {
            var name = key.StartsWith(CategoryEntry.SectionPrefix, StringComparison.Ordinal) ? key[CategoryEntry.SectionPrefix.Length..] + " (section)" : key;
            HiddenCategories.Add(new HiddenCategoryItem($"Live TV · {name} (not in this playlist)", key, false));
        }

        foreach (var kind in new[] { VodKind.Movie, VodKind.Series })
        {
            var prefix = kind + ":";
            var noun = kind == VodKind.Series ? "Series" : "Movies";
            var ids = HiddenVodIds(kind);
            var names = _catalogs.TryGetValue(kind, out var catalog)
                ? catalog.HiddenCategories(ids).ToDictionary(c => c.Id, c => c.Name)
                : new Dictionary<string, string>();
            foreach (var id in ids)
                HiddenCategories.Add(new HiddenCategoryItem($"{noun} · {names.GetValueOrDefault(id, "category " + id)}", prefix + id, true));
        }
        HasHiddenCategories = HiddenCategories.Count > 0;
    }

    /// <summary>The hidden movie or series category ids.</summary>
    private HashSet<string> HiddenVodIds(VodKind kind)
    {
        var prefix = kind + ":";
        return _settings.HiddenVodCategories.Where(k => k.StartsWith(prefix, StringComparison.Ordinal))
            .Select(k => k[prefix.Length..]).ToHashSet(StringComparer.Ordinal);
    }

    private static string Initial(string name)
    {
        var letter = name.FirstOrDefault(char.IsLetterOrDigit);
        return letter == default ? "#" : char.ToUpperInvariant(letter).ToString();
    }

    private int _guideRefresh;

    /// <summary>
    /// What's on now and next for every channel. Looked up in the background: with thousands of channels it would hold
    /// up the window twice a minute.
    /// </summary>
    private async Task RefreshGuideAsync()
    {
        var refresh = ++_guideRefresh;
        var (channels, guide, now) = (_channels, _guide, DateTimeOffset.Now);
        var found = await Task.Run(() => channels.Select(c => ChannelGuideInfo.Of(c.Channel, guide, now)).ToList());
        if (refresh != _guideRefresh) return; // a newer list, guide or time is on its way

        // Rows whose programme changed are drawn again, for the "on now" highlight; the others are left alone.
        for (var i = 0; i < channels.Count; i++)
            if (channels[i].Apply(found[i])) channels[i].RefreshGuideBlocks();

        // Slide the grid forward once "now" is well past its left edge, keeping the view where it was.
        var layout = GuideLayout;
        if (now - layout.Start > TimeSpan.FromHours(2))
        {
            var next = GuideLayout.Around(now - TimeSpan.FromMinutes(30), GuideSpan, PixelsPerMinute);
            var shift = layout.X(next.Start);
            ApplyGuideLayout(next, jumpToNow: false);
            GuideOffset = Math.Max(0, GuideOffset - shift);
        }
        else
        {
            UpdateNowLine();
        }
    }

    private void ApplyGuideLayout(GuideLayout layout, bool jumpToNow)
    {
        GuideLayout = layout;
        GuideTicks = layout.Ticks(TimeSpan.FromMinutes(30));
        foreach (var c in _channels) c.SetGuideLayout(_guide, layout, IsProgrammeScheduled);
        UpdateGuideScroll();
        if (jumpToNow) GuideJumpToNow();
        UpdateNowLine();
    }

    /// <summary>Called by the window when the visible width of the guide's programme area changes.</summary>
    public void SetGuideViewportWidth(double width)
    {
        _guideViewportWidth = width;
        UpdateGuideScroll();
    }

    private void UpdateGuideScroll()
    {
        GuideScrollMax = Math.Max(0, GuideLayout.TotalWidth - _guideViewportWidth);
        GuideOffset = Math.Clamp(GuideOffset, 0, GuideScrollMax);
    }

    private void UpdateNowLine() => NowLineX = GuideLayout.X(DateTimeOffset.Now) - GuideOffset;

    partial void OnGuideOffsetChanged(double value) => UpdateNowLine();

    public void ScrollGuide(double pixels) =>
        GuideOffset = Math.Clamp(GuideOffset + pixels, 0, GuideScrollMax);

    [RelayCommand]
    private void GuideJumpToNow() =>
        GuideOffset = Math.Clamp(GuideLayout.X(DateTimeOffset.Now) - 30 * PixelsPerMinute, 0, GuideScrollMax);

    [RelayCommand]
    private void SelectBlock(GuideBlockItem? block) => SelectedBlock = block;

    /// <summary>Tunes to a channel from the guide and switches back to the player.</summary>
    [RelayCommand]
    private void WatchChannel(ChannelItem? item)
    {
        if (item is null) return;
        if (SelectedChannel == item && PlayingChannel == item) { IsGuideVisible = false; return; }
        SelectedChannel = item;
        IsGuideVisible = false;
    }

    partial void OnIsGuideVisibleChanged(bool value)
    {
        if (value)
        {
            IsRecordingsVisible = false;
            Section = LibrarySection.Live; // the guide is for live TV
        }
        if (value && !HasGuide)
            Status = "No TV guide loaded. Add an XMLTV guide in ⚙ settings to fill the grid.";
    }

    // ---------- Filtering ----------

    partial void OnSelectedCategoryChanged(CategoryItem? value)
    {
        if (value is null) return;
        ActiveCategory = value;
        IsBrowsingCategories = false;
    }

    partial void OnActiveCategoryChanged(CategoryItem? value)
    {
        var section = value?.Kind == CategoryKind.Section ? value : value?.Parent;
        SectionPills = section is null ? [] : [section, .. section.Children];
        foreach (var pill in SectionPills) pill.IsCurrent = pill == value;
        ChannelsView?.Refresh();
    }

    [RelayCommand]
    private void BackToCategories()
    {
        SearchText = "";
        SelectedCategory = null; // so the same category can be picked again
        IsBrowsingCategories = true;
    }

    private bool Filter(object o)
    {
        var item = (ChannelItem)o;
        if (IsSearching) return MatchesSearch(item); // in every category
        if (ActiveCategory is not null && !ActiveCategory.Includes(item)) return false;
        return ActiveCategory?.Kind != CategoryKind.All || !_catalog.IsHidden(GroupOf(item));
    }

    [RelayCommand]
    private void ToggleFavorite(ChannelItem? item)
    {
        if (item is null) return;
        item.IsFavorite = !item.IsFavorite;
        if (item.IsFavorite) _settings.Favorites.Add(item.StreamUrl);
        else _settings.Favorites.RemoveAll(item.Channel.StreamUrls.Contains); // saved under any version of the channel
        _settings.Save();
        _favoritesCategory.Count += item.IsFavorite ? 1 : -1;
        if (ActiveCategory == _favoritesCategory) ChannelsView?.Refresh();
    }

    // ---------- Playback ----------

    partial void OnSelectedChannelChanged(ChannelItem? value)
    {
        if (value is null || _reselecting) return;
        if (IsMultiview) PutInHeardTile(value);
        else Play(value);
    }

    private void Play(ChannelItem item)
    {
        BeforeMediaChange(onDemandUrl: null);
        if (!PlayVersions(item.Channel.StreamUrls, ":network-caching=1500"))
        {
            Status = $"“{item.Name}” has an invalid stream address.";
            return;
        }
        PlayingChannel = item;
        Status = $"Playing {item.Name}";
        _settings.LastChannelUrl = item.StreamUrl;
        _settings.Save();
    }

    [RelayCommand]
    private void Stop()
    {
        BeforeMediaChange(onDemandUrl: null);
        ThreadPool.QueueUserWorkItem(_ => Player.Stop()); // Stop() can block; keep the UI responsive
        PlayingChannel = null;
        SelectedChannel = null;
        Status = "Stopped.";
    }

    [RelayCommand]
    private void Mute() => IsMuted = !IsMuted;

    partial void OnIsMutedChanged(bool value)
    {
        Player.Mute = value;
        ApplyTileSound();
    }

    partial void OnVolumeChanged(int value)
    {
        Player.Volume = value;
        _settings.Volume = value;
        ApplyTileSound();
    }

    /// <summary>Moves to the previous/next channel in the current (filtered) list.</summary>
    public void Zap(int direction)
    {
        var visible = ChannelsView?.Cast<ChannelItem>().ToList();
        if (visible is null || visible.Count == 0) return;
        var index = SelectedChannel is null ? -1 : visible.IndexOf(SelectedChannel);
        SelectedChannel = visible[(index + direction + visible.Count) % visible.Count];
    }

    private static void OnUi(Action action) => Application.Current?.Dispatcher.BeginInvoke(action);

    public void Dispose()
    {
        _guideTimer.Stop();
        BeforeMediaChange(onDemandUrl: null); // remembers where a movie/episode was stopped
        ShutdownRecordings();
        _settings.Save();
        DisposeMultiview();
        Player.Stop();
        Player.Dispose();
        _libVlc.Dispose();
        _http.Dispose();
    }
}
