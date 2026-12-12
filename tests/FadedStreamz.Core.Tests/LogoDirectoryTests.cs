using FadedStreamz.Core;
using Xunit;

namespace FadedStreamz.Core.Tests;

/// <summary>Uses the small iptv-org lists in samples/iptv-org, which the Android tests read too.</summary>
public class LogoDirectoryTests
{
    private static LogoDirectory Load()
    {
        var dir = Path.Combine(AppContext.BaseDirectory, "iptv-org");
        using var channels = File.OpenRead(Path.Combine(dir, "channels.json"));
        using var logos = File.OpenRead(Path.Combine(dir, "logos.json"));
        return LogoDirectory.FromIptvOrg(channels, logos);
    }

    private static readonly LogoDirectory Directory = Load();

    [Theory]
    [InlineData("Sky Atlantic HEVC HD", "UK · Entertainment", null, "https://example.com/sky-atlantic.png")] // main logo, PNG, ~512 wide
    [InlineData("Sky Atlantic", "DE · Entertainment", null, "https://example.com/sky-atlantic-de.png")]
    [InlineData("Sky Atlantic", "Entertainment", null, null)]                       // no country: no guess
    [InlineData("Game Show Central", "US · Entertainment", null, "https://example.com/gsc.png")]
    [InlineData("Game Show Central", "UK · Entertainment", null, null)]             // only a US one exists
    [InlineData("CBS 9 Los Angeles CA (KCAL)", "US · CBS Network", null, "https://example.com/kcal.jpg")] // in use beats unused
    [InlineData("Eurosport 1 FHD", "UK · Sports", "uk.Eurosport 1", null)]          // only a French one exists
    [InlineData("Whatever", "Sports", "eurosport1.fr", "https://example.com/eurosport1.png")] // exact id, any case
    [InlineData("SVG Only", "US · Entertainment", null, null)]                      // no format every app shows
    [InlineData("Adult One", "US · Entertainment", null, null)]                     // adult channels left out
    [InlineData("No Logo", "US · Entertainment", null, null)]
    public void Finds_logos(string name, string group, string? tvgId, string? expected) =>
        Assert.Equal(expected, Directory.LogoFor(new Channel(name, $"http://h/{name}/{group}/{tvgId}", group, TvgId: tvgId)));

    [Fact]
    public void Cache_file_round_trips()
    {
        var writer = new StringWriter();
        Directory.Write(writer);
        var copy = LogoDirectory.Read(new StringReader(writer.ToString()));
        Assert.Equal(5, copy.Count);
        Assert.Equal("https://example.com/kcal.jpg", copy.LogoFor(new Channel("KCAL 9", "u", "US · Local")));
    }

    [Fact]
    public async Task Uses_a_fresh_cache_without_downloading()
    {
        var file = Path.Combine(Path.GetTempPath(), $"logos-{Guid.NewGuid():N}.tsv");
        try
        {
            await File.WriteAllTextAsync(file, "GameShowCentral.us\thttps://example.com/gsc.png\tGame Show Central\n");
            using var http = new HttpClient(new FailingHandler());
            var directory = await LogoDirectory.LoadAsync(http, file);
            Assert.Equal(1, directory.Count);

            File.SetLastWriteTimeUtc(file, DateTime.UtcNow.AddDays(-8)); // stale, and the download fails: still used
            Assert.Equal(1, (await LogoDirectory.LoadAsync(http, file)).Count);

            File.Delete(file); // nothing to fall back on
            await Assert.ThrowsAsync<HttpRequestException>(() => LogoDirectory.LoadAsync(http, file));
        }
        finally { File.Delete(file); }
    }

    private sealed class FailingHandler : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct) =>
            throw new HttpRequestException("offline");
    }
}
