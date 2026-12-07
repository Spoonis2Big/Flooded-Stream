using FadedStreamz.Core;

namespace FadedStreamz.Core.Tests;

/// <summary>The same values the Roku tests check, so all apps tint a channel alike.</summary>
public class ChannelThemeTests
{
    [Fact]
    public void Matches_java_string_hash()
    {
        Assert.Equal(-1907012653, ChannelTheme.JavaHash("BBC One HD"));
        Assert.Equal(428934573, ChannelTheme.JavaHash("Al Jazeera English"));
        Assert.Equal(99, ChannelTheme.Hue("Sky Sports F1"));
    }

    [Fact]
    public void Guide_colours()
    {
        var (now, other) = ChannelTheme.GuideColors("BBC One HD");
        Assert.Equal("#2C4D33", now.ToString());
        Assert.Equal("#243828", other.ToString());
        Assert.Equal("#FFFFFF", ChannelTheme.Hsv(0, 0, 1).ToString());
    }

    [Theory]
    [InlineData("BBC One HD", "BO")]
    [InlineData("Channel 4", "C4")]
    [InlineData("ESPN", "ES")]
    [InlineData("UK: Sky News FHD", "US")]
    [InlineData("HD", "?")]
    public void Initials(string name, string expected) => Assert.Equal(expected, ChannelTheme.Initials(name));
}
