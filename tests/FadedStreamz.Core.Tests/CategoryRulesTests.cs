using FadedStreamz.Core;

namespace FadedStreamz.Core.Tests;

public class CategoryRulesTests
{
    /// <summary>The cases in samples/category-cases.tsv, which the iPhone, Android and Roku tests check too.</summary>
    public static IEnumerable<object[]> SharedCases() =>
        File.ReadAllLines(Path.Combine(AppContext.BaseDirectory, "category-cases.tsv"))
            .Where(l => l.Length > 0 && !l.StartsWith('#'))
            .Select(l => l.Split('\t'))
            .Select(f => new object[] { f[0], f[1], f.Length > 2 ? f[2] : "" });

    [Theory]
    [MemberData(nameof(SharedCases))]
    public void SharedCase(string rule, string input, string expected)
    {
        var list = input.Split('|');
        var actual = rule switch
        {
            "plain" => CategoryRules.Plain(input),
            "section" => CategoryRules.Section(input) ?? "",
            "families" => string.Join('|', list.Select(g => CategoryRules.Families(list)[g])),
            "order" => string.Join('|', CategoryRules.SortedAZ(list, g => g)),
            "moved" => Layout(MovedCatalog(list)),
            "targets" => string.Join('|', MovedCatalog(list).MoveTargets(list[0])),
            _ => throw new InvalidOperationException("unknown rule " + rule),
        };
        Assert.Equal(expected, actual);
    }

    /// <summary>"Group>Section" was moved there by hand.</summary>
    private static ChannelCatalog MovedCatalog(string[] list) => new(
        list.Select(g => g.Split('>')[0]),
        moved: list.Where(g => g.Contains('>')).Select(g => g.Split('>')).ToDictionary(p => p[0], p => p[1]));

    private static string Layout(ChannelCatalog c) =>
        string.Join('|', c.TopLevel.Select(e => e.IsSection ? $"{e.Name}: {string.Join(", ", e.Groups)}" : e.Name));

    [Fact]
    public void CategoriesMoveToAnotherSectionAndBack()
    {
        string[] groups = ["UK · Sky Sports", "UK · NFL", "UK · Boxing", "UK · News"];
        var catalog = new ChannelCatalog(groups);
        Assert.True(catalog.CanStandAlone("UK · NFL"));
        Assert.False(catalog.CanStandAlone("UK · News"));

        var one = new ChannelCatalog(groups, moved: catalog.AfterMoving("UK · Sky Sports", "Movies"));
        Assert.Equal("Movies: UK · Sky Sports|UK · News|UK · Sports: UK · Boxing, UK · NFL", Layout(one));
        Assert.True(one.IsMoved("UK · Sky Sports"));
        Assert.False(one.IsMoved("UK · NFL"));
        Assert.Empty(one.AfterMoving("UK · Sky Sports", null));

        var all = new ChannelCatalog(groups, moved: catalog.AfterMoving("section:UK · Sports", "Sports"));
        Assert.Equal("Sports: UK · Boxing, UK · NFL, UK · Sky Sports|UK · News", Layout(all));
        Assert.Empty(all.AfterMoving("section:Sports", null));

        // Hidden sections aren't offered: the group would disappear.
        Assert.DoesNotContain("Movies", new ChannelCatalog(groups, new HashSet<string> { "section:Movies" }).MoveTargets("UK · NFL"));
    }

    [Fact]
    public void CatalogFoldsGroupsIntoSectionsAndHides()
    {
        string[] groups = ["US Locals", "NFL", "NBA", "News", "Relax"];
        var catalog = new ChannelCatalog(groups);
        // Lone groups keep their own names ("US Locals" is the only Local group); NFL and NBA make a Sports section.
        Assert.Equal(["News", "Relax", "Sports", "US Locals"], catalog.TopLevel.Select(e => e.Name));
        var sports = catalog.TopLevel.Single(e => e.Name == "Sports");
        Assert.True(sports.IsSection);
        Assert.Equal(["NBA", "NFL"], sports.Groups);
        Assert.Equal(["News", "Relax", "Sports", "NBA", "NFL", "US Locals"], catalog.Entries(sports.Key).Select(e => e.Name));
        Assert.All(catalog.Entries(sports.Key).Where(e => e.Name.StartsWith('N') && e.Name != "News"), e => Assert.Equal("Sports", e.Parent));

        var hidden = new ChannelCatalog(groups, new HashSet<string> { sports.Key, "News" });
        Assert.Equal(["Relax", "US Locals"], hidden.TopLevel.Select(e => e.Name));
        Assert.Equal(["News", "Sports"], hidden.Hidden.Select(e => e.Name));
        Assert.True(hidden.IsHidden("NFL"));
        Assert.True(hidden.IsHidden("News"));
        Assert.False(hidden.IsHidden("Relax"));

        var oneHidden = new ChannelCatalog(groups, new HashSet<string> { "NFL" });
        Assert.Equal(["NBA"], oneHidden.Children[sports.Key].Select(e => e.Name));
    }

    [Fact]
    public void VodCatalogMergesSortsHidesAndShowsNewestFirst()
    {
        DateTimeOffset D(int s) => DateTimeOffset.FromUnixTimeSeconds(s);
        var catalog = new VodCatalog(
            [new("1", "Action"), new("2", "Action 4K"), new("3", "Comedy"), new("4", "Adventure")],
            [new VodItem(VodKind.Movie, "a", "Old", CategoryId: "2", Added: D(1)),
             new VodItem(VodKind.Movie, "b", "Undated", CategoryId: "1"),
             new VodItem(VodKind.Movie, "c", "New", CategoryId: "1", Added: D(9), MoreCategoryIds: ["2"]),
             new VodItem(VodKind.Movie, "d", "Funny", CategoryId: "3", Added: D(5))]);
        var t = catalog.Tidied(new HashSet<string> { "3" });
        Assert.Equal(["Action", "Adventure"], t.Categories.Select(c => c.Name));
        Assert.Equal(["New", "Old", "Undated"], t.Items.Select(i => i.Name));
        Assert.Equal("1", t.Items[0].CategoryId);
        Assert.Null(t.Items[0].MoreCategoryIds);
        Assert.Equal("1", t.Items[1].CategoryId);
        Assert.Equal(["Comedy"], catalog.HiddenCategories(new HashSet<string> { "3" }).Select(c => c.Name));
    }
}
