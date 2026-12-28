using FadedStreamz.Core;

namespace FadedStreamz.Core.Tests;

public class ReconnectPolicyTests
{
    private static readonly DateTimeOffset T0 = new(2026, 12, 28, 20, 0, 0, TimeSpan.Zero);
    private static DateTimeOffset At(int seconds) => T0.AddSeconds(seconds);

    [Fact]
    public void A_stream_that_never_played_is_not_reconnected() =>
        Assert.False(new ReconnectPolicy().ShouldReconnect(T0));

    [Fact]
    public void Gives_up_after_three_reconnects_that_fail()
    {
        var p = new ReconnectPolicy();
        p.Playing(T0);
        Assert.True(p.ShouldReconnect(At(60)));
        Assert.True(p.ShouldReconnect(At(62)));
        Assert.True(p.ShouldReconnect(At(64)));
        Assert.False(p.ShouldReconnect(At(66)));
    }

    [Fact]
    public void Playing_only_briefly_does_not_restore_the_retries()
    {
        var p = new ReconnectPolicy();
        for (var i = 0; i < 3; i++)
        {
            p.Playing(At(i * 5));
            Assert.True(p.ShouldReconnect(At(i * 5 + 3)));
        }
        p.Playing(At(15));
        Assert.False(p.ShouldReconnect(At(18)));
    }

    [Fact]
    public void Playing_steadily_restores_the_retries()
    {
        var p = new ReconnectPolicy();
        for (var i = 0; i < 10; i++)
        {
            p.Playing(At(i * 100));
            Assert.True(p.ShouldReconnect(At(i * 100 + 50)));
            Assert.Equal(1, p.Retries);
        }
    }

    [Fact]
    public void Another_stream_starts_afresh()
    {
        var p = new ReconnectPolicy();
        p.Playing(T0);
        p.Reset();
        Assert.False(p.ShouldReconnect(At(60)));
    }
}
