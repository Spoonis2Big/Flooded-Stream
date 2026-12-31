namespace FadedStreamz.Core;

/// <summary>A sidebar entry: a section (several playlist groups under one heading) or one group.</summary>
/// <param name="Key">The group's name, or "section:" and the section's name; what the hidden list keeps.</param>
/// <param name="Groups">The playlist groups whose channels it lists (one for a group, A–Z for a section).</param>
/// <param name="Parent">The section a group is listed under, or null for a top-level entry.</param>
public sealed record CategoryEntry(string Key, string Name, IReadOnlyList<string> Groups, string? Parent = null)
{
    public const string SectionPrefix = "section:";
    public bool IsSection => Key.StartsWith(SectionPrefix, StringComparison.Ordinal);
}

/// <summary>
/// Lays out live TV groups the way every Flooded Stream app shows them: groups are folded into sections (see
/// <see cref="CategoryRules"/>) when a section gets two or more, and sections and groups are listed A–Z. Categories
/// in the hidden set (group names, or "section:" keys) are left out.
/// </summary>
public sealed class ChannelCatalog
{
    /// <summary>Top-level entries A–Z, each section followed by nothing: its groups are in <see cref="Children"/>.</summary>
    public IReadOnlyList<CategoryEntry> TopLevel { get; }

    /// <summary>Section key → its shown groups, A–Z.</summary>
    public IReadOnlyDictionary<string, IReadOnlyList<CategoryEntry>> Children { get; }

    /// <summary>Hidden categories this playlist has, A–Z, for the settings panel.</summary>
    public IReadOnlyList<CategoryEntry> Hidden { get; }

    /// <summary>
    /// The groups the user put somewhere else: group name → section name, or "" for on its own. It wins over the keyword
    /// rules, and a section something was moved to shows even with that one group.
    /// </summary>
    public IReadOnlyDictionary<string, string> Moved { get; }

    private readonly HashSet<string> _hiddenGroups;
    private readonly IReadOnlySet<string> _hidden;
    private readonly Dictionary<string, string> _sectionOf;

    /// <param name="groups">The playlist's groups, in playlist order (duplicates are ignored).</param>
    /// <param name="moved">See <see cref="Moved"/>.</param>
    public ChannelCatalog(IEnumerable<string> groups, IReadOnlySet<string>? hidden = null, IReadOnlyDictionary<string, string>? moved = null)
    {
        hidden ??= new HashSet<string>();
        moved ??= new Dictionary<string, string>();
        _hidden = hidden;
        Moved = moved;
        var order = groups.Distinct(StringComparer.Ordinal).ToList();

        var sectionGroups = new Dictionary<string, List<string>>(StringComparer.Ordinal);
        foreach (var g in order)
            if ((moved.TryGetValue(g, out var to) ? to : CategoryRules.Section(g)) is { Length: > 0 } s)
                (sectionGroups.TryGetValue(s, out var list) ? list : sectionGroups[s] = []).Add(g);
        var sections = sectionGroups.Where(p => p.Value.Count > 1 || p.Value.Any(moved.ContainsKey))
            .ToDictionary(p => p.Key, p => p.Value, StringComparer.Ordinal);
        var sectionOf = _sectionOf = new Dictionary<string, string>(StringComparer.Ordinal);
        foreach (var (s, list) in sections)
            foreach (var g in list) sectionOf[g] = s;

        var top = new List<CategoryEntry>();
        var children = new Dictionary<string, IReadOnlyList<CategoryEntry>>(StringComparer.Ordinal);
        var hiddenList = new List<CategoryEntry>();
        _hiddenGroups = new HashSet<string>(StringComparer.Ordinal);

        foreach (var g in order.Where(g => !sectionOf.ContainsKey(g)))
        {
            var entry = new CategoryEntry(g, g, [g]);
            if (hidden.Contains(g))
            {
                hiddenList.Add(entry);
                _hiddenGroups.Add(g);
            }
            else top.Add(entry);
        }
        foreach (var (s, list) in sections)
        {
            var key = CategoryEntry.SectionPrefix + s;
            var sorted = CategoryRules.SortedAZ(list, g => g);
            foreach (var g in sorted.Where(hidden.Contains))
            {
                hiddenList.Add(new CategoryEntry(g, g, [g], s));
                _hiddenGroups.Add(g);
            }
            var shown = sorted.Where(g => !hidden.Contains(g)).Select(g => new CategoryEntry(g, g, [g], s)).ToList();
            var section = new CategoryEntry(key, s, shown.Select(e => e.Name).ToList());
            if (hidden.Contains(key))
            {
                hiddenList.Add(section with { Groups = sorted });
                foreach (var g in list) _hiddenGroups.Add(g);
            }
            else if (shown.Count > 0)
            {
                top.Add(section);
                children[key] = shown;
            }
        }

        TopLevel = CategoryRules.SortedAZ(top, e => e.Name);
        Children = children;
        Hidden = CategoryRules.SortedAZ(hiddenList, e => e.Name);
    }

    /// <summary>The top-level entries A–Z with, when <paramref name="open"/> names a section, its groups under it.</summary>
    public List<CategoryEntry> Entries(string? open = null)
    {
        var list = new List<CategoryEntry>();
        foreach (var e in TopLevel)
        {
            list.Add(e);
            if (e.Key == open && Children.TryGetValue(e.Key, out var kids)) list.AddRange(kids);
        }
        return list;
    }

    // ---------- moving categories ----------

    /// <summary>The groups moved with a category: itself, or the groups shown in a section.</summary>
    private IEnumerable<string> GroupsOf(string key) => Children.TryGetValue(key, out var kids) ? kids.Select(k => k.Key) : [key];

    /// <summary>
    /// The sections a category can be moved to: the broad ones of its own country, the broad ones without a country,
    /// then the others this playlist has, A–Z. The one it is in and hidden ones are left out.
    /// </summary>
    public List<string> MoveTargets(string key)
    {
        var isSection = Children.ContainsKey(key);
        var name = isSection ? key[CategoryEntry.SectionPrefix.Length..] : key;
        var current = isSection ? name : _sectionOf.GetValueOrDefault(key);
        IEnumerable<string> own = CategoryRules.Country(name) is { } country ? CategoryRules.SectionNames.Select(s => $"{country} · {s}") : [];
        return own.Concat(CategoryRules.SectionNames).Concat(TopLevel.Where(e => e.IsSection).Select(e => e.Name))
            .Distinct(StringComparer.Ordinal)
            .Where(s => s != current && !_hidden.Contains(CategoryEntry.SectionPrefix + s))
            .ToList();
    }

    /// <summary>True for a group inside a section, which can be taken out to stand on its own.</summary>
    public bool CanStandAlone(string key) => !Children.ContainsKey(key) && _sectionOf.ContainsKey(key);

    /// <summary>True when the user moved this category (or a group in it), so it can go back to where it was sorted by itself.</summary>
    public bool IsMoved(string key) => GroupsOf(key).Any(Moved.ContainsKey);

    /// <summary><see cref="Moved"/> once a category is moved to <paramref name="section"/> ("": on its own; null: back to where the rules put it).</summary>
    public Dictionary<string, string> AfterMoving(string key, string? section)
    {
        var result = new Dictionary<string, string>(Moved, StringComparer.Ordinal);
        foreach (var g in GroupsOf(key))
        {
            if (section is null) result.Remove(g);
            else result[g] = section;
        }
        return result;
    }

    /// <summary>True when a group's channels are left out (it, or its section, is hidden).</summary>
    public bool IsHidden(string? group) => group is not null && _hiddenGroups.Contains(group);
}
