using FadedStreamz.Core;
using Xunit;

namespace FadedStreamz.Core.Tests;

public class DuplicatesTests
{
    private static Channel Ch(string name, string url, string? group = "Sports", string? tvgId = null) =>
        new(name, url, group, TvgId: tvgId);

    [Fact]
    public void Qualities_of_one_channel_become_one_entry_that_prefers_full_hd()
    {
        var merged = Duplicates.MergeChannels([
            Ch("ESPN 4K", "u1"), Ch("ESPN HD", "u2"), Ch("Fox Sports", "u3"), Ch("ESPN FHD", "u4", tvgId: "espn.us"), Ch("ESPN", "u5"),
        ]);
        Assert.Equal(["ESPN FHD", "Fox Sports"], merged.Select(c => c.Name));
        Assert.Equal(["u4", "u2", "u5", "u1"], merged[0].StreamUrls);
        Assert.Equal("espn.us", merged[0].TvgId);
    }

    [Fact]
    public void Hevc_and_sd_versions_are_backups()
    {
        var merged = Duplicates.MergeChannels([Ch("Sky Atlantic SD", "sd"), Ch("Sky Atlantic HEVC HD", "hevc"), Ch("Sky Atlantic HD", "hd")]);
        Assert.Equal(["hd", "hevc", "sd"], Assert.Single(merged).StreamUrls);
    }

    [Fact]
    public void Different_channels_stay_apart()
    {
        var merged = Duplicates.MergeChannels([
            Ch("Channel 4", "a"), Ch("Channel 4 +1", "b"),                        // timeshift
            Ch("ESPN", "c", group: "US · Sports"), Ch("ESPN", "d", group: "UK · Sports"), // other group
            Ch("FOX", "e", tvgId: "kdfw"), Ch("FOX", "f", tvgId: "kttv"),          // different guide ids
            Ch("No Event Streaming", "g"), Ch("No Event Streaming", "h"),          // empty event slots
        ]);
        Assert.Equal(8, merged.Count);
    }

    [Fact]
    public void Quality_groups_fold_into_the_plain_group()
    {
        var merged = Duplicates.MergeChannels([
            Ch("Sky Atlantic HD", "a", group: "UK · Entertainment"),
            Ch("Sky Atlantic HEVC", "b", group: "UK · Entertainment HEVC"),
            Ch("Gold HEVC", "c", group: "UK · Entertainment HEVC"),
            Ch("Relax", "d", group: "4K Relax"), // no plain group to fold into
        ]);
        Assert.Equal(["UK · Entertainment", "UK · Entertainment", "4K Relax"], merged.Select(c => c.Group));
        Assert.Equal(["a", "b"], merged[0].StreamUrls);
    }

    [Fact]
    public void Movies_merge_across_categories_and_years_must_agree()
    {
        var merged = Duplicates.MergeVod([
            new VodItem(VodKind.Movie, "1", "Glory 4K", CategoryId: "uhd", Year: 1989, StreamUrl: "g4k"),
            new VodItem(VodKind.Movie, "2", "Glory", PosterUrl: "p", CategoryId: "war", Year: 1989, StreamUrl: "g"),
            new VodItem(VodKind.Movie, "3", "Glory", CategoryId: "drama", StreamUrl: "g2"), // no year: joins 1989
            new VodItem(VodKind.Movie, "4", "Dune", Year: 1984, StreamUrl: "d84"),
            new VodItem(VodKind.Movie, "5", "Dune", Year: 2021, StreamUrl: "d21"),
            new VodItem(VodKind.Movie, "6", "Dune", StreamUrl: "d"), // no year, two dated: stays alone
        ]);
        Assert.Equal(4, merged.Count);
        var glory = merged[0];
        Assert.Equal(("Glory", "p", "war"), (glory.Name, glory.PosterUrl, glory.CategoryId));
        Assert.Equal(["g", "g2", "g4k"], glory.StreamUrls);
        Assert.True(glory.InCategory("uhd") && glory.InCategory("drama"));
    }

    [Fact]
    public void Series_keep_other_ids_to_try()
    {
        var merged = Duplicates.MergeVod([
            new VodItem(VodKind.Series, "10", "The Office", Year: 2005),
            new VodItem(VodKind.Series, "11", "The Office HD", Year: 2005),
        ]);
        var series = Assert.Single(merged);
        Assert.Equal("11", series.Id);
        Assert.Equal(["10"], series.Alternates!);
    }

    [Fact]
    public void Playlists_merge_channels_movies_and_episodes()
    {
        var (live, library) = PlaylistLibrary.Split(M3uParser.Parse("""
            #EXTM3U
            #EXTINF:-1 group-title="UK| SPORTS",UK| SKY SPORTS F1 FHD
            http://h/u/p/1
            #EXTINF:-1 group-title="UK| SPORTS",UK| SKY SPORTS F1 HD
            http://h/u/p/2
            #EXTINF:-1 group-title="|EN| WAR",EN - Glory (1989)
            http://h/movie/u/p/3.mkv
            #EXTINF:-1 group-title="|EN| 4K MOVIES",EN - Glory (1989) 4K
            http://h/movie/u/p/4.mkv
            #EXTINF:-1 group-title="|EN| COMEDY",EN - The Office S01 E01
            http://h/series/u/p/5.mkv
            #EXTINF:-1 group-title="|EN| COMEDY",EN - The Office S01 E01 4K
            http://h/series/u/p/6.mkv
            """));
        Assert.Equal(["http://h/u/p/1", "http://h/u/p/2"], Assert.Single(live).StreamUrls);
        var movie = Assert.Single(library.LoadAsync(VodKind.Movie).Result.Items);
        Assert.Equal(["http://h/movie/u/p/3.mkv", "http://h/movie/u/p/4.mkv"], movie.StreamUrls);
        var show = Assert.Single(library.LoadAsync(VodKind.Series).Result.Items);
        var episode = Assert.Single(library.GetDetailsAsync(show).Result.Seasons!.Single().Episodes);
        Assert.Equal(["http://h/series/u/p/5.mkv", "http://h/series/u/p/6.mkv"], episode.StreamUrls);
    }
}
