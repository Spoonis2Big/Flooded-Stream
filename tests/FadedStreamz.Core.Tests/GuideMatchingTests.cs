using FadedStreamz.Core;
using Xunit;

namespace FadedStreamz.Core.Tests;

/// <summary>Uses samples/xmltv/matching.xml, which the Android tests read too.</summary>
public class GuideMatchingTests
{
    private static readonly XmltvGuide Guide;
    private static readonly EpgIndex Index;

    static GuideMatchingTests()
    {
        using var stream = File.OpenRead(Path.Combine(AppContext.BaseDirectory, "xmltv", "matching.xml"));
        Guide = XmltvParser.ParseGuide(stream);
        Index = new EpgIndex(Guide);
    }

    [Theory]
    [InlineData("Sky Atlantic HD", "UK · Entertainment", null, "SkyAtlantic.uk")]      // by name
    [InlineData("ESPN", "UK · Sports", null, "ESPN.uk")]                               // the group's country decides
    [InlineData("ESPN", "US · Sports", null, "ESPN.us")]
    [InlineData("ESPN", "Sports", null, null)]                                          // two ESPNs, no country: no guess
    [InlineData("CBS 9 Los Angeles CA (KCAL)", "CBS Network", null, "KCAL.us")]        // call sign
    [InlineData("FOX 40 Tallahassee FL (WTWC)", "FOX Network", null, "loc.FOX (WTWC-DT2) Tallahassee, FL")] // call sign, then network
    [InlineData("Eurosport 1", "Sports", "Eurosport1.uk", "uk.Eurosport 1")]            // guide id written another way
    [InlineData("Recipe TV", "Entertainment", "RECIPETV-HD", "recipetv-hd")]           // guide id, any case
    [InlineData("Sports", "Entertainment", null, null)]                                 // two "Sports": no guess
    [InlineData("No Shows", "Entertainment", null, null)]                               // in the guide, but nothing on
    [InlineData("Something Else", "Entertainment", null, null)]
    public void Matches_channels_to_the_guide(string name, string group, string? tvgId, string? expected) =>
        Assert.Equal(expected, Index.GuideId(new Channel(name, $"http://h/{name}/{group}/{tvgId}", group, TvgId: tvgId)));

    [Fact]
    public void Reads_episode_details_and_channel_logos()
    {
        var show = Guide.Programmes.Single(p => p.ChannelId == "SkyAtlantic.uk");
        Assert.Equal(("The Heirs of the Dragon", "Drama", "S2 E5", true), (show.SubTitle, show.Category, show.Episode, show.IsNew));
        Assert.Equal("New · S2 E5 · The Heirs of the Dragon · Drama", show.Extra);
        Assert.Equal("Ep. 12", Guide.Programmes.Single(p => p.ChannelId == "recipetv-hd").Episode); // only an on-screen label
        Assert.Null(Guide.Programmes.Single(p => p.ChannelId == "ESPN.us").Extra);

        Assert.Equal(11, Guide.Channels.Count);
        Assert.Equal("https://example.com/recipe.png", Index.LogoFor(new Channel("Recipe TV", "u", TvgId: "recipetv-hd")));
        Assert.Equal("https://example.com/espn.png", Index.LogoFor(new Channel("ESPN", "u", "US · Sports")));
        Assert.Equal("Show KCAL.us", Index.Now(new Channel("CBS 9 (KCAL)", "u"), DateTimeOffset.Parse("2026-12-12T20:30:00Z"))?.Title);
    }

    [Theory]
    [InlineData("1.4.0/1", "S2 E5")]
    [InlineData("0.0.", "S1 E1")]
    [InlineData(".9.", "E10")]
    [InlineData("2..", "S3")]
    [InlineData("", null)]
    public void Reads_xmltv_episode_numbers(string value, string? expected) => Assert.Equal(expected, XmltvParser.EpisodeLabel(value));
}
