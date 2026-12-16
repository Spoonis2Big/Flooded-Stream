using CommunityToolkit.Mvvm.ComponentModel;

namespace FadedStreamz.App;

public enum CategoryKind { All, Favorites, Group, Section }

/// <summary>An entry in a category list (live TV, movies or series).</summary>
/// <param name="group">Live TV: the playlist group it lists. Movies and series: the category id.</param>
/// <param name="key">What the hidden list keeps for it; null when it can't be hidden (All, Favorites, Recently added).</param>
public partial class CategoryItem(CategoryKind kind, string name, string glyph, string? group = null, string? key = null)
    : ObservableObject
{
    public CategoryKind Kind { get; } = kind;
    public string Name { get; } = name;
    public string Glyph { get; } = glyph;
    public string? Group { get; } = group;
    public string? Key { get; } = key;

    /// <summary>A section's playlist groups, in the order they are listed.</summary>
    public IReadOnlyList<string> Groups { get; init; } = group is null ? [] : [group];

    /// <summary>The section a group belongs to, if any (its group pills are shown with it).</summary>
    public CategoryItem? Parent { get; init; }

    /// <summary>A section's groups, for the pills above its channel list.</summary>
    public IReadOnlyList<CategoryItem> Children { get; set; } = [];

    public bool CanHide => Key is not null;
    public string HideText => Kind == CategoryKind.Section ? "Hide this section" : "Hide this category";

    [ObservableProperty] private int _count;
    [ObservableProperty] private bool _isCurrent;

    public bool Includes(ChannelItem channel) => Kind switch
    {
        CategoryKind.All => true,
        CategoryKind.Favorites => channel.IsFavorite,
        _ => Groups.Contains(MainViewModel.GroupOf(channel)),
    };
}

/// <summary>A hidden category in the settings panel.</summary>
public sealed record HiddenCategoryItem(string Label, string Key, bool IsVod);
