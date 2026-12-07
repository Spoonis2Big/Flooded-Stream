using System.Text.RegularExpressions;

namespace FadedStreamz.Core;

/// <summary>An sRGB colour, 0–255 per channel.</summary>
public readonly record struct Rgb(byte R, byte G, byte B)
{
    public override string ToString() => $"#{R:X2}{G:X2}{B:X2}";
}

/// <summary>
/// Colours and initials derived from a channel's name. The same formulas run in the Android and Roku apps
/// (including Java's String.hashCode), so a channel gets the same tint on every device.
/// </summary>
public static partial class ChannelTheme
{
    /// <summary>Java / Kotlin <c>String.hashCode()</c>.</summary>
    public static int JavaHash(string s)
    {
        var h = 0;
        unchecked
        {
            foreach (var c in s) h = 31 * h + c;
        }
        return h;
    }

    /// <summary>Hue in degrees, 0–359.</summary>
    public static int Hue(string name) => (int)(Math.Abs((long)JavaHash(name)) % 360);

    /// <summary>Guide cells: the programme on now, and every other programme.</summary>
    public static (Rgb Now, Rgb Other) GuideColors(string name)
    {
        var hue = Hue(name);
        return (Hsv(hue, 0.42, 0.30), Hsv(hue, 0.36, 0.22));
    }

    /// <summary>The two stops of the gradient behind a channel's initials when it has no logo.</summary>
    public static (Rgb Start, Rgb End) TileColors(string name)
    {
        var hue = Hue(name);
        return (Hsv(hue, 0.45, 0.42), Hsv((hue + 25) % 360, 0.55, 0.26));
    }

    /// <summary>"BBC One HD" → "BO", "Channel 4" → "C4", "ESPN" → "ES".</summary>
    public static string Initials(string name)
    {
        var words = Noise().Replace(name, " ").Split(' ', StringSplitOptions.RemoveEmptyEntries);
        return words.Length switch
        {
            0 => "?",
            1 => Take(words[0], 2).ToUpperInvariant(),
            _ => (Take(words[0], 1) + Take(words[1], 1)).ToUpperInvariant(),
        };
    }

    /// <summary>HSV to RGB, rounding half up like Android's Color.hsv.</summary>
    public static Rgb Hsv(double hue, double saturation, double value)
    {
        var c = value * saturation;
        var h = hue / 60.0;
        var x = c * (1 - Math.Abs(h % 2 - 1));
        var (r, g, b) = (int)Math.Floor(h) switch
        {
            0 => (c, x, 0.0),
            1 => (x, c, 0.0),
            2 => (0.0, c, x),
            3 => (0.0, x, c),
            4 => (x, 0.0, c),
            _ => (c, 0.0, x),
        };
        var m = value - c;
        return new Rgb(ToByte(r + m), ToByte(g + m), ToByte(b + m));
    }

    private static byte ToByte(double v) => (byte)Math.Clamp((int)Math.Floor(v * 255 + 0.5), 0, 255);

    private static string Take(string s, int n) => s.Length <= n ? s : s[..n];

    [GeneratedRegex(@"\b(HD|FHD|UHD|4K|SD)\b|[|:\-_()\[\]]")]
    private static partial Regex Noise();
}
