using System.Text;
using System.Text.RegularExpressions;

namespace FadedStreamz.Core;

/// <summary>A provider's name split into a clean title and the tags that were around it.</summary>
public sealed record CleanName(string Title, string? Quality = null, int? Year = null, string? Country = null)
{
    /// <summary>What the app shows: the title, plus the quality so that "ESPN HD" and "ESPN 4K" stay apart.</summary>
    public string Display => Quality is null ? Title : $"{Title} {Quality}";
}

/// <summary>
/// Tidies the names IPTV providers send: "|US| ESPN ᴴᴰ ★" becomes "ESPN HD", "EN - The Matrix (1999) [4K]"
/// becomes "The Matrix 4K" (year 1999), "|UK| SPORTS" becomes the group "Sports".
/// It only removes things it recognises: country and language prefixes, quality tags, years in brackets,
/// provider tags like VIP, decorative symbols and superscript letters. Letter case of titles is never changed.
/// Ported to android/core (TitleCleaner.kt) and roku/components/lib/TitleCleaner.brs: keep the three in step.
/// </summary>
public static partial class TitleCleaner
{
    /// <summary>Country, language and region codes providers put in front of names ("US:", "|FR|", "[AR]").</summary>
    private static readonly HashSet<string> Codes = new(StringComparer.Ordinal)
    {
        "US", "USA", "UK", "GB", "CA", "CAN", "AU", "AUS", "NZ", "IE", "IN", "IND", "PK", "BD", "LK", "NP", "AF",
        "AR", "ARA", "ARAB", "EN", "ENG", "FR", "FRA", "DE", "GER", "ES", "ESP", "SP", "IT", "ITA", "PT", "POR", "BR",
        "BRA", "NL", "NED", "BE", "CH", "AT", "PL", "POL", "RO", "HU", "CZ", "SK", "GR", "TR", "TUR", "RU", "RUS",
        "UA", "SE", "SW", "SWE", "NO", "NOR", "DK", "DEN", "FI", "FIN", "IL", "IR", "IQ", "SA", "AE", "UAE", "EG",
        "MA", "DZ", "TN", "LB", "SY", "JO", "KW", "QA", "NG", "ZA", "KE", "GH", "MX", "MEX", "LAT", "LATAM", "LATINO", "NA",
        "CO", "CL", "PE", "VE", "AL", "ALB", "BG", "HR", "RS", "SRB", "BA", "MK", "SI", "EX-YU", "EXYU", "YU", "PH",
        "ID", "MY", "TH", "VN", "CN", "JP", "KR", "KOR", "HK", "TW", "CARIB", "AFR", "ASIA", "EU", "INT", "KU", "KUR",
        "PER", "SO", "SOM", "ET", "SN", "CM", "CI",
    };

    /// <summary>Provider tags that say nothing about the content. Only removed in brackets or as a prefix, in capitals.</summary>
    private static readonly HashSet<string> Noise = new(StringComparer.Ordinal)
    {
        "VIP", "PREMIUM", "BACKUP", "ALT", "MULTI", "MULTISUB", "MULTI-SUB", "SUB", "SUBS", "DUB", "DUBBED", "NEW",
        "RAW", "VOD", "LIVE", "HEVC", "H265", "H.265", "H264", "H.264", "X265", "X264", "HDR", "HDR10", "HQ", "LQ",
        "50FPS", "60FPS", "FPS", "EXCLUSIVE", "NF", "AMZ", "DSNP", "ATVP", "HMAX", // the last ones: streaming-service labels
    };

    /// <summary>Quality tags, upper-cased, and the label shown for each. HEVC and frame rates are in <see cref="Noise"/>.</summary>
    private static readonly Dictionary<string, string> Qualities = new(StringComparer.Ordinal)
    {
        ["8K"] = "8K", ["4320P"] = "8K",
        ["4K"] = "4K", ["UHD"] = "4K", ["2160P"] = "4K",
        ["FHD"] = "FHD", ["1080P"] = "FHD", ["1080I"] = "FHD",
        ["HD"] = "HD", ["720P"] = "HD",
        ["SD"] = "SD", ["480P"] = "SD", ["576P"] = "SD",
    };

    private static readonly string[] QualityRank = ["SD", "HD", "FHD", "4K", "8K"];

    /// <summary>Capitalised words that stay in capitals when a SHOUTING name is tidied ("CBS 9 LOS ANGELES" → "CBS 9 Los Angeles").</summary>
    private static readonly HashSet<string> Acronyms = new(StringComparer.Ordinal)
    {
        "FHD", "UHD", "HDR", "HEVC", "PPV", "VIP", "ABC", "CBS", "NBC", "PBS", "FOX", "CNN", "BBC", "BBCI", "ITV", "STV",
        "RTE", "HBO", "AMC", "TNT", "TBS", "TLC", "MTV", "BET", "CMT", "GSN", "QVC", "HSN", "TCM", "IFC", "FXX", "USA",
        "NFL", "NBA", "MLB", "NHL", "MLS", "NCAA", "NCAAF", "NCAAB", "UFC", "WWE", "AEW", "PGA", "ATP", "WTA", "ESPN",
        "ESPNU", "CNBC", "MSNBC", "HGTV", "DIY", "EPIX", "DAZN", "UEFA", "FIFA", "EFL", "EPL", "SPL", "GAA", "IMDB",
        "MXGP", "ALLBLK", "TVNZ", "SBS", "CBC", "CTV", "TSN", "RDS", "NHK", "CCTV", "RAI", "ZDF", "ARD", "ORF", "TVP",
        "TVE", "RTL", "SVT", "NRK", "TRT", "MBC", "OSN", "TMZ", "AXS", "OWN", "NASA", "NASCAR", "WNBA", "CBBC", "AFC",
        "NFC", "SEC", "ACC", "XFL", "UFL", "PFL", "AFCON", "CONCACAF",
    };

    /// <summary>Two-letter words that are not acronyms ("NO EVENT" → "No Event"); other short words stay as they are.</summary>
    private static readonly HashSet<string> ShortWords = new(StringComparer.Ordinal)
    {
        "NO", "OF", "ON", "TO", "AT", "GO", "UP", "BY", "AN", "AS", "SO", "DO", "WE", "BE", "FI",
    };

    /// <summary>Brands written their own way.</summary>
    private static readonly Dictionary<string, string> Spellings = new(StringComparer.Ordinal)
    {
        ["VS"] = "vs", ["BEIN"] = "beIN", ["MOTOGP"] = "MotoGP", ["LALIGA"] = "LaLiga",
    };

    private static readonly string[] Months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

    // The same patterns are used on Android and Roku, so they stay plain: no named groups, no lookbehind.

    // A bracketed tag anywhere: "(1999)", "[4K]", "{VIP}".
    [GeneratedRegex(@"[\[\(\{]\s*([^\[\]\(\)\{\}]{1,20}?)\s*[\]\)\}]")]
    private static partial Regex BracketRegex();

    // A tag wrapped in bars or brackets at the start: "|US| ", "[EN] ".
    [GeneratedRegex(@"^\s*[\|\[\(\{]\s*([^\|\[\]\(\)\{\}]{1,12}?)\s*[\|\]\)\}]\s*")]
    private static partial Regex WrappedPrefixRegex();

    // A capitalised tag then ":" or "|" at the start: "US: ", "UK| ", "4K : ", "UK-NOWTV| ".
    [GeneratedRegex(@"^\s*([A-Z0-9][A-Z0-9+.]{1,5}(-[A-Z0-9+]{2,6})?)\s*([:\|])\s*")]
    private static partial Regex CodePrefixRegex();

    // A capitalised tag then a dash at the start: "EN - ", "EN- ", "EN -".
    [GeneratedRegex(@"^\s*([A-Z0-9][A-Z0-9+.]{1,5}(-[A-Z]{2,4})?)(\s+-\s*|\s*-\s+)")]
    private static partial Regex DashPrefixRegex();

    // A country and a provider's slot at the start of an event: "US (Peacock 077) | ", "US (P+) ".
    [GeneratedRegex(@"^\s*([A-Z]{2,3})\s*\(([^()]{1,20})\)\s*\|?\s*")]
    private static partial Regex EventPrefixRegex();

    // An event's date and time: "(2026-12-12 10:50:00)".
    [GeneratedRegex(@"\(\s*(19|20)\d\d-(\d\d)-(\d\d)[ T](\d\d?):(\d\d)(:\d\d)?\s*\)")]
    private static partial Regex EventDateRegex();

    // A year, or years, in brackets with anything after it: "Glory 4K (1989) DENZEL WASHINGTON", "Friends (1994–2004) S02 E17".
    [GeneratedRegex(@"^(.*?\S)\s*[\(\[]((19|20)\d\d)(\s*[-–]\s*((19|20)\d\d)?)?\s*[\)\]](.*)$")]
    private static partial Regex YearAndNotesRegex();

    // A country in brackets: "(US)".
    [GeneratedRegex(@"[\(\[]\s*([A-Z]{2,3})\s*[\)\]]")]
    private static partial Regex CountryBracketRegex();

    // An episode number and whatever follows it: "S02 E17 The Title".
    [GeneratedRegex(@"\bS\d{1,2}\s*E\d{1,3}\b.*$", RegexOptions.IgnoreCase)]
    private static partial Regex EpisodeTailRegex();

    [GeneratedRegex(@"[A-Za-z0-9]+")]
    private static partial Regex WordRegex();

    // The last word: "ESPN HD" → "HD".
    [GeneratedRegex(@"[\s\|\-:]+([A-Za-z0-9.+]+)\s*$")]
    private static partial Regex LastWordRegex();

    [GeneratedRegex(@"^(19|20)\d\d$")]
    private static partial Regex YearRegex();

    [GeneratedRegex(@"[\[\(\{]\s*[\]\)\}]")]
    private static partial Regex EmptyBracketsRegex();

    [GeneratedRegex(@"(\s*\|\s*){2,}")]
    private static partial Regex RepeatedBarsRegex();

    [GeneratedRegex(@"\s+")]
    private static partial Regex SpacesRegex();

    private const string TrimChars = " |-:_,/";

    public static CleanName Clean(string? raw)
    {
        var original = raw?.Trim() ?? "";
        if (original.Length == 0) return new CleanName("");

        string? quality = null;
        int? year = null;
        string? country = null;

        var s = Decorations(original.Replace('`', '\''));

        // Event times: "(2026-12-12 10:50:00)" → "· Dec 12 10:50".
        s = EventDateRegex().Replace(s, m =>
            $" · {Months[int.Parse(m.Groups[2].Value) - 1]} {int.Parse(m.Groups[3].Value)} {int.Parse(m.Groups[4].Value):00}:{m.Groups[5].Value}");

        // A year in brackets ends the title: what follows is the provider's notes ("(FRENCH ENG-SUB)", "VAN DAMME"),
        // except an episode number, a country in brackets ("Shameless (US)") and a quality.
        var notes = YearAndNotesRegex().Match(s);
        if (notes.Success)
        {
            year = int.Parse(notes.Groups[2].Value);
            var rest = notes.Groups[7].Value;
            var episode = EpisodeTailRegex().Match(rest);
            var before = episode.Success ? rest[..episode.Index] : rest;
            var kept = notes.Groups[1].Value;
            foreach (Match c in CountryBracketRegex().Matches(before))
                if (Codes.Contains(c.Groups[1].Value)) kept += $" ({c.Groups[1].Value})";
            foreach (Match w in WordRegex().Matches(before))
                if (Qualities.TryGetValue(w.Value.ToUpperInvariant(), out var q)) quality = Best(quality, q);
            s = episode.Success ? $"{kept} {episode.Value}" : kept;
        }

        // Bracketed years, quality and provider tags, anywhere.
        s = BracketRegex().Replace(s, m =>
        {
            var tag = m.Groups[1].Value.Trim();
            if (YearRegex().IsMatch(tag))
            {
                year ??= int.Parse(tag);
                return " ";
            }
            return IsTagList(tag, ref quality) ? " " : m.Value;
        });

        // Prefixes, possibly several: "|EN| VIP | The Matrix", "PRIME| ", "US (Peacock 077) | ".
        for (var i = 0; i < 4; i++)
        {
            var m = WrappedPrefixRegex().Match(s);
            if (m.Success && TryPrefixTag(m.Groups[1].Value.Trim(), label: true, ref quality, ref country))
            {
                s = s[m.Length..];
                continue;
            }
            m = EventPrefixRegex().Match(s);
            if (m.Success && Codes.Contains(m.Groups[1].Value))
            {
                country ??= m.Groups[1].Value;
                s = s[m.Length..];
                continue;
            }
            m = CodePrefixRegex().Match(s);
            var label = m.Success && m.Groups[3].Value == "|"; // "PRIME| ": before a bar, any short tag is a label
            if (!m.Success) m = DashPrefixRegex().Match(s);
            if (m.Success && TryPrefixTag(m.Groups[1].Value, label, ref quality, ref country))
            {
                s = s[m.Length..];
                continue;
            }
            break;
        }

        // Parts between bars that are only tags: "… | 8K EXCLUSIVE | …" (marketing, so not taken as the quality).
        if (s.Contains('|'))
        {
            var parts = s.Split('|').Select(p => p.Trim()).ToList();
            string? ignored = null;
            for (var i = parts.Count - 1; i >= 0; i--)
                if (parts[i].Length > 0 && IsTagList(parts[i], ref ignored)) parts.RemoveAt(i);
            s = string.Join(" | ", parts);
        }

        // Quality words at the end: "ESPN FHD", "Movie 1080p".
        for (var i = 0; i < 3; i++)
        {
            var m = LastWordRegex().Match(s);
            if (!m.Success || !Qualities.TryGetValue(m.Groups[1].Value.ToUpperInvariant(), out var q)) break;
            quality = Best(quality, q);
            s = s[..m.Index];
        }

        s = EmptyBracketsRegex().Replace(s, " ");
        s = RepeatedBarsRegex().Replace(s, " | ");
        s = SpacesRegex().Replace(s, " ").Trim(TrimChars.ToCharArray());

        if (s.Length == 0) return new CleanName(country ?? original); // nothing but tags: keep what was there
        return new CleanName(s, quality, year, country);
    }

    /// <summary>
    /// Clean names for a playlist's groups, keyed by the provider's name. Country prefixes are dropped when the
    /// groups all come from one country, and kept as "US · Sports" when there are several, so that the US and UK
    /// sports groups don't merge into one.
    /// </summary>
    public static Dictionary<string, string> CleanGroups(IEnumerable<string?> groups)
    {
        var cleaned = groups.OfType<string>().Distinct().ToDictionary(g => g, g => Clean(g));
        var several = cleaned.Values.Select(c => c.Country).OfType<string>().Distinct().Skip(1).Any();
        return cleaned.ToDictionary(p => p.Key, p =>
        {
            var c = p.Value;
            var name = FixCaps(c.Display);
            return several && c.Country is not null ? $"{c.Country} · {name}" : name;
        });
    }

    /// <summary>An episode title without the show name and number: "Show - S01E02 - Pilot" → "Pilot".</summary>
    public static string EpisodeTitle(string? raw, int number)
    {
        var title = Clean(raw).Title;
        var parsed = PlaylistLibrary.ParseEpisode(title);
        if (parsed.Episode == 0) return title.Length > 0 ? title : $"Episode {number}";
        return parsed.Title.Length > 0 ? parsed.Title : $"Episode {number}";
    }

    /// <summary>
    /// Tidies a SHOUTING name: "CBS 9 LOS ANGELES CA (KCAL)" → "CBS 9 Los Angeles CA (KCAL)", "UK| SPORTS" → "Sports".
    /// Acronyms in <see cref="Acronyms"/>, other two-letter words and anything in brackets stay in capitals.
    /// Names with any small letter, or any letter beyond ASCII, are left as they are.
    /// </summary>
    public static string FixCaps(string s)
    {
        if (s.Any(c => c > 127 || char.IsAsciiLetterLower(c)) || !s.Any(char.IsAsciiLetterUpper)) return s;
        var sb = new StringBuilder(s.Length);
        var depth = 0;
        for (var i = 0; i < s.Length;)
        {
            var c = s[i];
            if (!char.IsAsciiLetterUpper(c))
            {
                if (c == '(') depth++;
                else if (c == ')' && depth > 0) depth--;
                sb.Append(c);
                i++;
                continue;
            }
            var start = i;
            while (i < s.Length && char.IsAsciiLetterUpper(s[i])) i++;
            var word = s[start..i];
            if (depth > 0) sb.Append(word);
            else if (start > 0 && s[start - 1] == '\'') sb.Append(word.ToLowerInvariant()); // DON'T → Don't
            else if (Spellings.TryGetValue(word, out var spelled)) sb.Append(spelled);
            else if (word.Length <= 2 && !ShortWords.Contains(word) || Acronyms.Contains(word)) sb.Append(word);
            else sb.Append(word[0]).Append(word[1..].ToLowerInvariant());
        }
        return sb.ToString();
    }

    /// <summary>"[4K]", "(VIP)", "[HEVC 4K]": all words are tags. Records the best quality among them.</summary>
    private static bool IsTagList(string tag, ref string? quality)
    {
        var words = tag.Split([' ', '/', ',', '|'], StringSplitOptions.RemoveEmptyEntries);
        if (words.Length == 0) return false;
        string? found = null;
        foreach (var w in words)
        {
            if (Qualities.TryGetValue(w.ToUpperInvariant(), out var q)) found = Best(found, q);
            else if (!Noise.Contains(w.ToUpperInvariant())) return false;
        }
        if (found is not null) quality = Best(quality, found);
        return true;
    }

    /// <summary>
    /// Whether a prefix is a tag: a country or language code, a quality, a provider tag, or, where
    /// <paramref name="label"/> (between bars, or before one), any short capitalised word ("|NF|", "PRIME|").
    /// </summary>
    private static bool TryPrefixTag(string tag, bool label, ref string? quality, ref string? country)
    {
        if (Codes.Contains(tag))
        {
            country ??= tag;
            return true;
        }
        if (Qualities.TryGetValue(tag.ToUpperInvariant(), out var q))
        {
            quality = Best(quality, q);
            return true;
        }
        if (Noise.Contains(tag)) return true;
        if (!label || tag.Length > 8) return false;
        // (Letters are judged as on Roku: a-z, A-Z, or anything beyond ASCII.)
        if (!tag.Any(c => c > 127 || char.IsAsciiLetter(c)) || tag.Any(char.IsAsciiLetterLower)) return false;
        var dash = tag.IndexOf('-'); // "UK-NOWTV": a country, then the provider's label
        if (dash > 0 && Codes.Contains(tag[..dash])) country ??= tag[..dash];
        return true;
    }

    private static string? Best(string? a, string b) =>
        a is null || Array.IndexOf(QualityRank, b) > Array.IndexOf(QualityRank, a) ? b : a;

    /// <summary>
    /// Superscript tags become bracketed words ("ESPN ᴴᴰ" → "ESPN [HD]"), bar-like symbols become "|", and other
    /// symbols and emoji (★ ● ⚽ 🔴) become spaces. Letters of every script are kept.
    /// </summary>
    private static string Decorations(string s)
    {
        if (s.All(c => c < 128)) return s;
        var sb = new StringBuilder(s.Length + 4);
        var inRun = false;
        foreach (var c in s)
        {
            if (Superscript(c) is { } letter)
            {
                if (!inRun) sb.Append(" [");
                sb.Append(letter);
                inRun = true;
                continue;
            }
            if (inRun)
            {
                sb.Append("] ");
                inRun = false;
            }
            if (c is '│' or '┃' or '║' or '¦' or '•' or '·' or '●') sb.Append('|');
            else if (IsSymbol(c)) sb.Append(' ');
            else sb.Append(c);
        }
        if (inRun) sb.Append(']');
        return sb.ToString();
    }

    private static bool IsSymbol(int c) =>
        c is >= 0x2190 and <= 0x21FF // arrows
            or >= 0x2300 and <= 0x23FF // technical
            or >= 0x2460 and <= 0x27BF // enclosed letters, boxes, shapes, symbols, dingbats
            or >= 0x2900 and <= 0x297F
            or >= 0x2B00 and <= 0x2BFF // ⭐
            or >= 0xD800 and <= 0xDFFF // emoji (as surrogate pairs)
            or >= 0xE000 and <= 0xF8FF // private use
            or >= 0xFE00 and <= 0xFE0F // variation selectors
            or >= 0x200B and <= 0x200D or 0x2060 or 0xFEFF; // invisible joiners

    /// <summary>The capital a superscript or small-capital letter stands for: ᴴ → H, ⁴ → 4, ᶠᵖˢ → FPS.</summary>
    private static char? Superscript(char c) => c switch
    {
        'ᴬ' or 'ᵃ' => 'A', 'ᴮ' or 'ᵇ' => 'B', 'ᶜ' => 'C', 'ᴰ' or 'ᵈ' or 'ᴅ' => 'D', 'ᴱ' or 'ᵉ' => 'E', 'ᶠ' or 'ꜰ' => 'F',
        'ᴳ' or 'ᵍ' => 'G', 'ᴴ' or 'ʰ' or 'ʜ' => 'H', 'ᴵ' or 'ⁱ' => 'I', 'ᴶ' or 'ʲ' => 'J', 'ᴷ' or 'ᵏ' or 'ᴋ' => 'K',
        'ᴸ' or 'ˡ' => 'L', 'ᴹ' or 'ᵐ' => 'M', 'ᴺ' or 'ⁿ' => 'N', 'ᴼ' or 'ᵒ' => 'O', 'ᴾ' or 'ᵖ' => 'P', 'ᴿ' or 'ʳ' => 'R',
        'ˢ' or 'ꜱ' => 'S', 'ᵀ' or 'ᵗ' => 'T', 'ᵁ' or 'ᵘ' or 'ᴜ' => 'U', 'ⱽ' => 'V', 'ᵂ' or 'ʷ' => 'W', 'ˣ' => 'X',
        'ʸ' => 'Y', 'ᶻ' => 'Z', '⁰' => '0', '⁴' => '4', '⁵' => '5', '⁶' => '6',
        '⁷' => '7', '⁸' => '8', '⁹' => '9', '⁺' => '+',
        _ => null,
    };
}
