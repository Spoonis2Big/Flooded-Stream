using FadedStreamz.Core;

namespace FadedStreamz.Core.Tests;

public sealed class GuideCacheTests : IDisposable
{
    private readonly string _dir = Path.Combine(Path.GetTempPath(), "guide-" + Guid.NewGuid().ToString("N"));
    private static readonly DateTimeOffset Now = new(2026, 12, 21, 20, 0, 0, TimeSpan.Zero);
    private const string Source = "http://example.com/xmltv.php?username=me&password=secret";
    private static readonly Channel BbcOne = new("BBC One", "http://s/1", TvgId: "bbc1.uk");

    private static readonly EpgIndex Guide = new(
        [
            new Programme("bbc1.uk", Now.AddHours(-5), Now.AddHours(-4), "Long gone"),
            new Programme("bbc1.uk", Now.AddMinutes(-30), Now.AddMinutes(30), "News", "Headlines", "Late", "News", "S1 E2", IsNew: true),
            new Programme("bbc1.uk", Now.AddMinutes(30), Now.AddHours(1), "Weather"),
        ],
        [new GuideChannel("bbc1.uk", ["BBC One"], "http://logo/bbc1.png")]);

    public void Dispose()
    {
        if (Directory.Exists(_dir)) Directory.Delete(_dir, recursive: true);
    }

    [Fact]
    public void SavedGuideComesBackWithoutEndedProgrammes()
    {
        new GuideCache(_dir).Save(Guide, Source, Now, Now - GuideCache.KeepPast);
        var saved = new GuideCache(_dir).Load(Source, Now - GuideCache.KeepPast)!;
        Assert.Equal(["News", "Weather"], saved.Guide.For(BbcOne).Select(p => p.Title));
        Assert.Equal(Guide.For(BbcOne)[1], saved.Guide.Now(BbcOne, Now));
        Assert.Equal("http://logo/bbc1.png", saved.Guide.LogoFor(BbcOne));
        Assert.Equal(Now, saved.SavedAt);
    }

    [Fact]
    public void OnlyARecentGuideIsFresh()
    {
        new GuideCache(_dir).Save(Guide, Source, Now, Now);
        var saved = new GuideCache(_dir).Load(Source, Now)!;
        Assert.True(saved.IsFresh(Now.AddHours(3)));
        Assert.False(saved.IsFresh(Now.AddHours(5)));
    }

    [Fact]
    public void AnotherSourceSeesNothingAndTheFileNameHidesThePassword()
    {
        new GuideCache(_dir).Save(Guide, Source, Now, Now);
        Assert.Null(new GuideCache(_dir).Load("http://other/guide.xml", Now));
        Assert.DoesNotContain(Directory.GetFiles(_dir), f => f.Contains("secret"));
        new GuideCache(_dir).Save(Guide, "http://other/guide.xml", Now, Now);
        Assert.Null(new GuideCache(_dir).Load(Source, Now)); // only the latest source is kept
    }

    [Fact]
    public void NothingWhenEveryProgrammeIsOver()
    {
        new GuideCache(_dir).Save(Guide, Source, Now, Now);
        Assert.Null(new GuideCache(_dir).Load(Source, Now.AddDays(1)));
    }
}
