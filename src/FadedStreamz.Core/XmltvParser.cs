using System.Globalization;
using System.Xml;

namespace FadedStreamz.Core;

/// <summary>Everything read from an XMLTV guide.</summary>
public sealed record XmltvGuide(List<GuideChannel> Channels, List<Programme> Programmes);

/// <summary>Streams channels and programmes out of an XMLTV guide file (these can be hundreds of MB).</summary>
public static class XmltvParser
{
    public static List<Programme> Parse(Stream stream) => ParseGuide(stream).Programmes;

    public static XmltvGuide ParseGuide(Stream stream)
    {
        var channels = new List<GuideChannel>();
        var programmes = new List<Programme>();
        var settings = new XmlReaderSettings
        {
            DtdProcessing = DtdProcessing.Ignore,
            IgnoreComments = true,
            IgnoreWhitespace = true,
        };

        using var reader = XmlReader.Create(stream, settings);
        while (reader.Read())
        {
            if (reader.NodeType != XmlNodeType.Element) continue;
            if (reader.Name == "channel") channels.Add(ReadChannel(reader));
            else if (reader.Name == "programme" && ReadProgramme(reader) is { } p) programmes.Add(p);
        }

        return new XmltvGuide(channels, programmes);
    }

    private static GuideChannel ReadChannel(XmlReader reader)
    {
        var id = reader.GetAttribute("id") ?? "";
        var names = new List<string>();
        string? icon = null;
        if (!reader.IsEmptyElement)
        {
            using var sub = reader.ReadSubtree();
            sub.Read();
            while (!sub.EOF)
            {
                if (sub.NodeType == XmlNodeType.Element && sub.Name == "display-name")
                {
                    var name = sub.ReadElementContentAsString().Trim();
                    if (name.Length > 0) names.Add(name);
                }
                else if (sub.NodeType == XmlNodeType.Element && sub.Name == "icon")
                {
                    icon ??= Url(sub.GetAttribute("src"));
                    sub.Read();
                }
                else sub.Read();
            }
        }
        return new GuideChannel(id, names, icon);
    }

    private static Programme? ReadProgramme(XmlReader reader)
    {
        var channel = reader.GetAttribute("channel");
        var start = ParseTime(reader.GetAttribute("start"));
        var stop = ParseTime(reader.GetAttribute("stop"));
        string? title = null, desc = null, subTitle = null, category = null, xmltvNs = null, onscreen = null;
        var isNew = false;

        if (!reader.IsEmptyElement)
        {
            using var sub = reader.ReadSubtree();
            sub.Read(); // positions on <programme>
            while (!sub.EOF)
            {
                if (sub.NodeType != XmlNodeType.Element)
                {
                    sub.Read();
                    continue;
                }
                switch (sub.Name)
                {
                    case "title" when title is null: title = Text(sub); break; // advances past </title>
                    case "desc" when desc is null: desc = Text(sub); break;
                    case "sub-title" when subTitle is null: subTitle = Text(sub); break;
                    case "category" when category is null: category = Text(sub); break;
                    case "episode-num":
                        var system = sub.GetAttribute("system");
                        var value = Text(sub);
                        if (system == "xmltv_ns") xmltvNs ??= value;
                        else if (system == "onscreen") onscreen ??= value;
                        break;
                    case "new" or "premiere":
                        isNew = true;
                        sub.Read();
                        break;
                    default: sub.Read(); break;
                }
            }
        }

        if (channel is null || start is null || stop is null) return null;
        return new Programme(channel, start.Value, stop.Value, title ?? "Untitled", desc,
            subTitle, category, EpisodeLabel(xmltvNs) ?? onscreen, isNew);
    }

    private static string? Text(XmlReader r)
    {
        var s = r.ReadElementContentAsString().Trim();
        return s.Length > 0 ? s : null;
    }

    private static string? Url(string? s) =>
        Uri.TryCreate(s, UriKind.Absolute, out var u) && u.Scheme is "http" or "https" ? s : null;

    /// <summary>
    /// xmltv_ns numbers count from zero, as "season.episode.part", each optionally "n/total":
    /// "1.4.0/1" is "S2 E5". Either half may be missing.
    /// </summary>
    public static string? EpisodeLabel(string? xmltvNs)
    {
        if (string.IsNullOrWhiteSpace(xmltvNs)) return null;
        var parts = xmltvNs.Split('.');
        static int? Number(string part)
        {
            var n = part.Split('/')[0].Trim();
            return int.TryParse(n, NumberStyles.None, CultureInfo.InvariantCulture, out var v) ? v + 1 : null;
        }
        var season = parts.Length > 0 ? Number(parts[0]) : null;
        var episode = parts.Length > 1 ? Number(parts[1]) : null;
        return (season, episode) switch
        {
            (not null, not null) => $"S{season} E{episode}",
            (null, not null) => $"E{episode}",
            (not null, null) => $"S{season}",
            _ => null,
        };
    }

    /// <summary>XMLTV times look like "20261128203000 +0100" (offset optional).</summary>
    public static DateTimeOffset? ParseTime(string? value)
    {
        if (string.IsNullOrWhiteSpace(value) || value.Length < 14) return null;

        if (!DateTime.TryParseExact(value[..14], "yyyyMMddHHmmss", CultureInfo.InvariantCulture,
                DateTimeStyles.None, out var local))
            return null;

        var offset = TimeSpan.Zero;
        var rest = value[14..].Trim();
        if (rest.Length == 5 && (rest[0] == '+' || rest[0] == '-')
            && int.TryParse(rest.AsSpan(1, 2), out var h) && int.TryParse(rest.AsSpan(3, 2), out var m))
        {
            offset = new TimeSpan(h, m, 0);
            if (rest[0] == '-') offset = -offset;
        }

        return new DateTimeOffset(local, offset);
    }
}
