using FadedStreamz.Core;
using CommunityToolkit.Mvvm.ComponentModel;

namespace FadedStreamz.App;

/// <summary>A heading or a remark in the search results.</summary>
public sealed record SearchNote(string Text, bool IsHeading = false);

/// <summary>The row that lists the rest of a long group of search results. <paramref name="Kind"/> is null for channels.</summary>
public sealed record SearchMore(string Text, VodKind? Kind);

/// <summary>Search: one box that looks through live channels, movies and series, whichever section is open.</summary>
public partial class MainViewModel
{
    /// <summary>How many of each kind are listed before "Show all".</summary>
    private const int SearchLimit = 30;

    /// <summary>The rows shown in the sidebar while there is something in the search box.</summary>
    [ObservableProperty] private IReadOnlyList<object> _searchResults = [];

    public bool IsSearching => !string.IsNullOrWhiteSpace(SearchText);
    public bool ShowsLiveList => IsLiveSection && !IsSearching;
    public bool ShowsVodCategories => IsVodSection && !IsSearching;

    /// <summary>The movies and series that can be found: tidied, without the hidden categories.</summary>
    private readonly Dictionary<VodKind, IReadOnlyList<VodItem>> _searchable = [];
    private readonly Dictionary<VodKind, string> _searchErrors = [];
    private readonly HashSet<VodKind> _searchLoading = [];

    /// <summary>The kinds listed in full, after "Show all" ("channels", or the <see cref="VodKind"/>).</summary>
    private readonly HashSet<string> _searchExpanded = [];

    /// <summary>Set while a result is opened, so that going to its section doesn't empty the search box.</summary>
    private bool _openingResult;

    /// <summary>The found movie or series to open once its section is showing.</summary>
    private VodItem? _pendingVod;

    partial void OnSearchTextChanged(string? oldValue, string newValue)
    {
        OnPropertyChanged(nameof(IsSearching));
        OnPropertyChanged(nameof(ShowsLiveList));
        OnPropertyChanged(nameof(ShowsVodCategories));
        OnPropertyChanged(nameof(LibraryTitle));
        ChannelsView?.Refresh();
        LibraryView?.Refresh();
        _searchExpanded.Clear();
        if (IsSearching && string.IsNullOrWhiteSpace(oldValue)) LoadSearchable();
        UpdateSearchResults();
    }

    /// <summary>Gets the movies and series ready to be searched, the first time something is searched for.</summary>
    private void LoadSearchable()
    {
        _searchErrors.Clear();
        foreach (var kind in new[] { VodKind.Movie, VodKind.Series }) _ = LoadSearchableAsync(kind);
    }

    private async Task LoadSearchableAsync(VodKind kind)
    {
        if (_library is null || _searchable.ContainsKey(kind) || !_searchLoading.Add(kind)) return;
        var library = _library;
        try
        {
            var catalog = await CatalogAsync(kind);
            var hidden = HiddenVodIds(kind);
            var items = (await Task.Run(() => catalog.Tidied(hidden))).Items;
            // Not when another playlist was loaded, or a category hidden, in the meantime.
            if (library == _library && hidden.SetEquals(HiddenVodIds(kind))) _searchable[kind] = items;
        }
        catch (Exception ex)
        {
            if (library == _library) _searchErrors[kind] = ex.Message;
        }
        _searchLoading.Remove(kind);
        if (!IsSearching) return;
        if (!_searchable.ContainsKey(kind) && !_searchErrors.ContainsKey(kind)) await LoadSearchableAsync(kind);
        else UpdateSearchResults();
    }

    /// <summary>The library or its hidden categories changed: what can be found has to be worked out again.</summary>
    private void ResetSearchable()
    {
        _searchable.Clear();
        if (!IsSearching) return;
        LoadSearchable();
        UpdateSearchResults();
    }

    private void UpdateSearchResults()
    {
        if (!IsSearching)
        {
            SearchResults = [];
            return;
        }

        var rows = new List<object>();
        AddResults(rows, "Channels", null, _channels.Where(MatchesSearch).ToList<object>());
        foreach (var (kind, title) in new[] { (VodKind.Movie, "Movies"), (VodKind.Series, "Series") })
        {
            if (_searchable.TryGetValue(kind, out var items))
                AddResults(rows, title, kind, items.Where(MatchesSearch).ToList<object>());
            else if (_searchErrors.TryGetValue(kind, out var error))
                rows.Add(new SearchNote($"Couldn't search {title.ToLowerInvariant()}: {error}"));
            else if (_searchLoading.Contains(kind))
                rows.Add(new SearchNote($"Loading {title.ToLowerInvariant()}…"));
        }
        if (rows.Count == 0) rows.Add(new SearchNote("Nothing found. Try a different search."));
        SearchResults = rows;
    }

    private void AddResults(List<object> rows, string title, VodKind? kind, List<object> found)
    {
        if (found.Count == 0) return;
        rows.Add(new SearchNote($"{title}  ·  {found.Count:N0}", IsHeading: true));
        var all = found.Count <= SearchLimit || _searchExpanded.Contains(title);
        rows.AddRange(all ? found : found.Take(SearchLimit));
        if (!all) rows.Add(new SearchMore($"Show all {found.Count:N0}", kind));
    }

    /// <summary>A channel is found by its name or by the programme on now. Channels of hidden categories aren't.</summary>
    private bool MatchesSearch(ChannelItem item) =>
        !_catalog.IsHidden(GroupOf(item))
        && (item.Name.Contains(SearchText.Trim(), StringComparison.CurrentCultureIgnoreCase)
            || (item.NowTitle?.Contains(SearchText.Trim(), StringComparison.CurrentCultureIgnoreCase) ?? false));

    private bool MatchesSearch(VodItem item) => item.Name.Contains(SearchText.Trim(), StringComparison.CurrentCultureIgnoreCase);

    /// <summary>Plays the channel, opens the movie or series, or lists the rest. The search stays as it is.</summary>
    public void OpenSearchResult(object? result)
    {
        switch (result)
        {
            case ChannelItem channel:
                GoToSection(LibrarySection.Live);
                IsGuideVisible = IsRecordingsVisible = IsLibraryVisible = false;
                // Listed under what is open, so that it stays chosen (and channel up/down works) once the search is cleared.
                if (ActiveCategory?.Includes(channel) != true) ActiveCategory = _allCategory;
                if (SelectedChannel == channel && PlayingChannel != channel) SelectedChannel = null; // so that it starts again
                SelectedChannel = channel;
                break;
            case VodItem item:
                _pendingVod = item;
                GoToSection(item.Kind == VodKind.Series ? LibrarySection.Series : LibrarySection.Movies);
                ShowLibrary();
                OpenPendingVod();
                break;
            case SearchMore more:
                _searchExpanded.Add(more.Kind switch { null => "Channels", VodKind.Series => "Series", _ => "Movies" });
                UpdateSearchResults();
                break;
        }
    }

    private void GoToSection(LibrarySection section)
    {
        _openingResult = true;
        try { Section = section; }
        finally { _openingResult = false; }
    }

    /// <summary>Opens the found movie or series, unless its section is still loading (then it's opened after that).</summary>
    private void OpenPendingVod()
    {
        if (_pendingVod is not { } wanted || LibraryView is null) return;
        _pendingVod = null;
        SelectedVod = _libraryItems.FirstOrDefault(i => i.Kind == wanted.Kind && i.Id == wanted.Id);
    }
}
