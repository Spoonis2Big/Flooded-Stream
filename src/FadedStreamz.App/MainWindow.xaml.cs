using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using Microsoft.Win32;

namespace FadedStreamz.App;

public partial class MainWindow : Window
{
    private readonly MainViewModel _vm = new();
    private bool _isFullscreen;
    private GridLength _sidebarWidth;
    private WindowState _previousState;

    public MainWindow()
    {
        InitializeComponent();
        DataContext = _vm;

        _tileViews = [TileView0, TileView1, TileView2, TileView3];
        for (var i = 0; i < _tileViews.Length; i++)
        {
            var (view, tile) = (_tileViews[i], _vm.Tiles[i]);
            // A tile's video surface exists only once it has been shown: attach its player then, and only then let
            // it play (see MultiviewTile.SurfaceReady).
            view.Loaded += (_, _) =>
            {
                if (view.MediaPlayer is null) view.MediaPlayer = tile.Player;
                tile.SurfaceReady();
            };
        }
        // Take the tiles out until multiview is opened. This must happen here, before the window loads: a VideoView
        // taken out while the window's Loaded event is still going round gets its own Loaded event out of the window,
        // and LibVLCSharp then fails an assertion that ends the app.
        LayOutTiles();

        Loaded += async (_, _) =>
        {
            // VideoView needs its MediaPlayer after it has been loaded into the visual tree.
            VideoView.MediaPlayer = _vm.Player;
            await _vm.StartAsync(Environment.GetCommandLineArgs().Skip(1).ToList());
        };
        Closed += (_, _) => _vm.Dispose();
        PreviewKeyDown += OnPreviewKeyDown;
        GuideViewport.SizeChanged += (_, e) => _vm.SetGuideViewportWidth(e.NewSize.Width);
        _vm.PropertyChanged += (_, e) =>
        {
            if (e.PropertyName is nameof(MainViewModel.ExpandedTile) or nameof(MainViewModel.IsMultiviewVisible)) LayOutTiles();
        };
    }

    private LibVLCSharp.WPF.VideoView[] _tileViews = [];

    /// <summary>
    /// Multiview: a 2×2 grid, or one tile filling the player. A tile not on screen is taken out of the window, not just
    /// hidden: VideoView draws its overlay in a window of its own that it hides only when the VideoView is unloaded,
    /// so a hidden tile's overlay would stay on top of the app and catch every click. Out of the window, a tile keeps
    /// its video surface and keeps playing (muted), so going back to the grid is instant.
    /// </summary>
    private void LayOutTiles()
    {
        var expanded = _vm.ExpandedTile;
        for (var i = 0; i < _tileViews.Length; i++)
        {
            var view = _tileViews[i];
            var full = expanded == i;
            var shown = _vm.IsMultiviewVisible && (expanded is null || full);
            if (!shown)
            {
                TileGrid.Children.Remove(view);
                continue;
            }
            Grid.SetRow(view, full ? 0 : i / 2);
            Grid.SetColumn(view, full ? 0 : i % 2);
            Grid.SetRowSpan(view, full ? 2 : 1);
            Grid.SetColumnSpan(view, full ? 2 : 1);
            view.Margin = full ? new Thickness(0) : new Thickness(i % 2 == 0 ? 0 : 1, i / 2 == 0 ? 0 : 1, i % 2 == 0 ? 1 : 0, i / 2 == 0 ? 1 : 0);
            if (!TileGrid.Children.Contains(view)) TileGrid.Children.Add(view);
        }
    }

    private void About_Click(object sender, RoutedEventArgs e) => ShowAbout();

    private void ShowAbout() => new AboutWindow { Owner = this }.ShowDialog();

    /// <summary>Shift + wheel scrolls the guide through time; the plain wheel scrolls channels.</summary>
    private void GuideList_PreviewMouseWheel(object sender, MouseWheelEventArgs e)
    {
        if (Keyboard.Modifiers != ModifierKeys.Shift) return;
        _vm.ScrollGuide(-e.Delta);
        e.Handled = true;
    }

    /// <summary>Double-clicking a programme that is on now tunes straight to it.</summary>
    private void GuideBlock_DoubleClick(object sender, MouseButtonEventArgs e)
    {
        if (sender is FrameworkElement { DataContext: GuideBlockItem { IsNow: true } block })
            _vm.WatchChannelCommand.Execute(block.Channel);
    }

    private void OnPreviewKeyDown(object sender, KeyEventArgs e)
    {
        var typing = Keyboard.FocusedElement is TextBox or PasswordBox;

        switch (e.Key)
        {
            case Key.F1:
                ShowAbout(); e.Handled = true; break;
            case Key.F11:
                ToggleFullscreen(); e.Handled = true; break;
            case Key.Escape when _isFullscreen:
                ToggleFullscreen(); e.Handled = true; break;
            case Key.Escape when _vm.IsMultiviewVisible:
                _vm.MultiviewBack(); e.Handled = true; break;
            case Key.Escape when SearchBox.IsKeyboardFocused && _vm.IsSearching:
                _vm.SearchText = ""; e.Handled = true; break;
            case Key.V when !typing && Keyboard.Modifiers == ModifierKeys.None && _vm.IsLiveSection:
                if (_vm.IsMultiview) _vm.ExitMultiviewCommand.Execute(null);
                else _vm.StartMultiviewCommand.Execute(null);
                e.Handled = true; break;
            case Key.Escape when _vm.IsLibraryVisible && _vm.SelectedVod is not null:
                _vm.SelectedVod = null; e.Handled = true; break;
            case Key.Escape when _vm.IsPlayerVisible && _vm.IsVodSection:
                _vm.ShowLibrary(); e.Handled = true; break; // back to the movie/series you came from
            case Key.Escape when _vm.IsGuideVisible || _vm.IsRecordingsVisible:
                _vm.IsGuideVisible = _vm.IsRecordingsVisible = false;
                _vm.ShowLibrary();
                e.Handled = true; break;
            case Key.Space when !typing && _vm.IsPlayerVisible && _vm.IsOnDemand:
                _vm.TogglePauseCommand.Execute(null); e.Handled = true; break;
            case Key.Left when !typing && _vm.IsPlayerVisible && _vm.IsOnDemand:
                _vm.SeekBy(-10); e.Handled = true; break;
            case Key.Right when !typing && _vm.IsPlayerVisible && _vm.IsOnDemand:
                _vm.SeekBy(30); e.Handled = true; break;
            case Key.R when !typing && Keyboard.Modifiers == ModifierKeys.None:
                if (_vm.IsPlayerVisible) _vm.RecordNowCommand.Execute(null);
                else _vm.IsRecordingsVisible = !_vm.IsRecordingsVisible;
                e.Handled = true; break;
            case Key.G when !typing:
                if (_isFullscreen) ToggleFullscreen();
                _vm.IsGuideVisible = !_vm.IsGuideVisible; e.Handled = true; break;
            case Key.Left when _vm.IsGuideVisible && !typing:
                _vm.ScrollGuide(-150); e.Handled = true; break;
            case Key.Right when _vm.IsGuideVisible && !typing:
                _vm.ScrollGuide(150); e.Handled = true; break;
            case Key.F when Keyboard.Modifiers == ModifierKeys.Control:
                SearchBox.Focus(); SearchBox.SelectAll(); e.Handled = true; break;
            case Key.PageUp when _vm.IsLiveSection:
                _vm.Zap(-1); e.Handled = true; break;
            case Key.PageDown when _vm.IsLiveSection:
                _vm.Zap(+1); e.Handled = true; break;
            case Key.Back when !typing && _vm.IsLibraryVisible && _vm.SelectedVod is not null:
                _vm.SelectedVod = null; e.Handled = true; break;
            case Key.Back when !typing && _vm.IsSearching:
                _vm.SearchText = ""; e.Handled = true; break;
            case Key.Back when !typing && _vm.IsLiveSection && !_vm.IsBrowsingCategories:
                _vm.BackToCategoriesCommand.Execute(null); e.Handled = true; break;
            case Key.M when !typing:
                _vm.IsMuted = !_vm.IsMuted; e.Handled = true; break;
        }
    }

    private void ToggleFullscreen()
    {
        if (!_isFullscreen)
        {
            _sidebarWidth = SidebarColumn.Width;
            _previousState = WindowState;
            SidebarColumn.Width = new GridLength(0);
            Sidebar.Visibility = Splitter.Visibility = Visibility.Collapsed;
            WindowStyle = WindowStyle.None;
            WindowState = WindowState.Normal; // toggling forces the taskbar to be covered
            WindowState = WindowState.Maximized;
        }
        else
        {
            SidebarColumn.Width = _sidebarWidth;
            Sidebar.Visibility = Splitter.Visibility = Visibility.Visible;
            WindowStyle = WindowStyle.SingleBorderWindow;
            WindowState = _previousState;
        }
        _isFullscreen = !_isFullscreen;
    }

    private void Fullscreen_Click(object sender, RoutedEventArgs e) => ToggleFullscreen();
    private void Prev_Click(object sender, RoutedEventArgs e) => _vm.Zap(-1);
    private void Next_Click(object sender, RoutedEventArgs e) => _vm.Zap(+1);

    /// <summary>Clicking the Movies/Series tab again (e.g. while watching) goes back to the library.</summary>
    private void SectionTab_Click(object sender, RoutedEventArgs e) => _vm.ShowLibrary();

    /// <summary>Clicking a category (even the current one) shows its poster grid.</summary>
    private void VodCategoryList_Click(object sender, MouseButtonEventArgs e)
    {
        _vm.SelectedVod = null;
        _vm.ShowLibrary();
    }

    private void HideCategory_Click(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.DataContext is CategoryItem item) _vm.HideCategory(item);
    }

    /// <summary>Fills the "Move to" menu with the places this category can go; movie and series categories have none.</summary>
    private void CategoryMenu_Opened(object sender, RoutedEventArgs e)
    {
        if (sender is not ContextMenu { DataContext: CategoryItem item } menu) return;
        while (menu.Items.Count > 1) menu.Items.RemoveAt(1); // keep "Hide"
        var choices = _vm.MoveChoices(item);
        if (choices.Count == 0) return;

        var move = new MenuItem { Header = item.Kind == CategoryKind.Section ? "Move all its groups to" : "Move to" };
        foreach (var (label, section) in choices)
        {
            // A TextBlock: in a plain header an underscore in a name would become a shortcut key.
            var choice = new MenuItem { Header = new TextBlock { Text = label } };
            choice.Click += (_, _) => _vm.MoveCategory(item, section);
            move.Items.Add(choice);
        }
        menu.Items.Add(move);
    }

    /// <summary>Clicking a search result, or pressing Enter on it, opens it.</summary>
    private void SearchResults_Click(object sender, MouseButtonEventArgs e)
    {
        if (e.OriginalSource is DependencyObject source
            && ItemsControl.ContainerFromElement((ItemsControl)sender, source) is ListBoxItem row) _vm.OpenSearchResult(row.Content);
    }

    private void SearchResults_KeyDown(object sender, KeyEventArgs e)
    {
        if (e.Key != Key.Enter || e.OriginalSource is not ListBoxItem row) return;
        _vm.OpenSearchResult(row.Content);
        e.Handled = true;
    }

    private void Xtream_Click(object sender, RoutedEventArgs e) => _vm.ApplyXtream(XtreamPassword.Password);

    private void BrowsePlaylist_Click(object sender, RoutedEventArgs e)
    {
        var path = PickFile("Playlists (*.m3u;*.m3u8)|*.m3u;*.m3u8|All files|*.*");
        if (path is not null) _vm.PlaylistSource = path;
    }

    private void BrowseGuide_Click(object sender, RoutedEventArgs e)
    {
        var path = PickFile("TV guides (*.xml;*.xml.gz;*.gz)|*.xml;*.gz|All files|*.*");
        if (path is not null) _vm.GuideSource = path;
    }

    private void BrowseRecordingsFolder_Click(object sender, RoutedEventArgs e)
    {
        var dialog = new OpenFolderDialog { Title = "Save recordings to", InitialDirectory = _vm.RecordingsFolder };
        if (dialog.ShowDialog() == true) _vm.RecordingsFolder = dialog.FolderName;
    }

    /// <summary>Closing stops any recording in progress, so check first.</summary>
    protected override void OnClosing(System.ComponentModel.CancelEventArgs e)
    {
        if (_vm.IsAnyRecording)
        {
            var answer = MessageBox.Show(this,
                "A recording is in progress. Closing Flooded Stream will stop it (what's been recorded so far is kept).\n\nClose anyway?",
                "Flooded Stream", MessageBoxButton.YesNo, MessageBoxImage.Warning);
            if (answer != MessageBoxResult.Yes) e.Cancel = true;
        }
        base.OnClosing(e);
    }

    private static string? PickFile(string filter)
    {
        var dialog = new OpenFileDialog { Filter = filter };
        return dialog.ShowDialog() == true ? dialog.FileName : null;
    }
}
