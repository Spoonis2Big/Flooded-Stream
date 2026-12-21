using System.IO.Compression;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace FadedStreamz.Core;

/// <summary>
/// The TV guide last loaded, kept between launches so the guide shows at once instead of waiting for the whole XMLTV
/// file again. A guide saved less than <see cref="FreshFor"/> ago is used as it is; an older one shows while the fresh
/// one downloads. Only the latest guide source's copy is kept, and only programmes that haven't ended yet.
/// </summary>
public sealed class GuideCache(string directory)
{
    /// <summary>A guide saved this recently isn't downloaded again at start-up.</summary>
    public static readonly TimeSpan FreshFor = TimeSpan.FromHours(4);

    /// <summary>Programmes that ended longer ago than this are dropped (the guide grid starts 2 hours back).</summary>
    public static readonly TimeSpan KeepPast = TimeSpan.FromHours(2);

    /// <summary>A saved guide and when it was downloaded.</summary>
    public sealed record Saved(EpgIndex Guide, DateTimeOffset SavedAt)
    {
        public bool IsFresh(DateTimeOffset now) => now - SavedAt >= TimeSpan.Zero && now - SavedAt <= FreshFor;
    }

    private sealed record Stored(string Source, long SavedAt, List<StoredChannel> Channels, List<StoredProgramme> Programmes);

    private sealed record StoredChannel(string Id, List<string> Names, string? Icon);

    private sealed record StoredProgramme(
        string Channel, long Start, long Stop, string Title, string? Description, string? SubTitle, string? Category,
        string? Episode, bool IsNew);

    private static readonly JsonSerializerOptions Json = new() { DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingDefault };

    /// <summary>The guide saved for <paramref name="source"/> (its URL or file), without programmes that ended before <paramref name="keepFrom"/>; or null.</summary>
    public Saved? Load(string source, DateTimeOffset keepFrom)
    {
        try
        {
            var path = FileFor(source);
            if (!File.Exists(path)) return null;
            Stored? stored;
            using (var gzip = new GZipStream(File.OpenRead(path), CompressionMode.Decompress))
                stored = JsonSerializer.Deserialize<Stored>(gzip, Json);
            if (stored is null || stored.Source != Digest(source)) return null;

            var programmes = stored.Programmes
                .Where(p => DateTimeOffset.FromUnixTimeSeconds(p.Stop) > keepFrom)
                .Select(p => new Programme(p.Channel, DateTimeOffset.FromUnixTimeSeconds(p.Start).ToLocalTime(),
                    DateTimeOffset.FromUnixTimeSeconds(p.Stop).ToLocalTime(), p.Title, p.Description, p.SubTitle,
                    p.Category, p.Episode, p.IsNew))
                .ToList();
            if (programmes.Count == 0) return null;
            var channels = stored.Channels.Select(c => new GuideChannel(c.Id, c.Names ?? [], c.Icon));
            return new Saved(new EpgIndex(programmes, channels), DateTimeOffset.FromUnixTimeSeconds(stored.SavedAt));
        }
        catch (Exception ex) when (ex is IOException or InvalidDataException or JsonException or UnauthorizedAccessException or NotSupportedException)
        {
            return null; // unreadable: the guide is just downloaded as before
        }
    }

    /// <summary>
    /// Replaces what was saved, for any source. Programmes that ended before <paramref name="keepFrom"/> aren't kept.
    /// </summary>
    public void Save(EpgIndex guide, string source, DateTimeOffset savedAt, DateTimeOffset keepFrom)
    {
        if (guide.ChannelCount == 0) return;
        try
        {
            Directory.CreateDirectory(directory);
            foreach (var old in Directory.EnumerateFiles(directory, "guide-*.json.gz")) File.Delete(old);
            var stored = new Stored(
                Digest(source),
                savedAt.ToUnixTimeSeconds(),
                guide.GuideChannels.Select(c => new StoredChannel(c.Id, c.Names.ToList(), c.IconUrl)).ToList(),
                guide.AllProgrammes.Where(p => p.Stop > keepFrom)
                    .Select(p => new StoredProgramme(p.ChannelId, p.Start.ToUnixTimeSeconds(), p.Stop.ToUnixTimeSeconds(), p.Title,
                        p.Description, p.SubTitle, p.Category, p.Episode, p.IsNew))
                    .ToList());
            var path = FileFor(source);
            var temp = path + ".tmp";
            using (var gzip = new GZipStream(File.Create(temp), CompressionLevel.Fastest))
                JsonSerializer.Serialize(gzip, stored, Json);
            File.Move(temp, path, overwrite: true); // never leave a half-written file behind
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or NotSupportedException)
        {
            // No cache this time: the next launch just downloads the guide as before.
        }
    }

    private string FileFor(string source) => Path.Combine(directory, $"guide-{Digest(source)}.json.gz");

    /// <summary>A file name for the source that doesn't show its password (the URL usually holds it).</summary>
    public static string Digest(string source) =>
        Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(source.Trim()))[..12]).ToLowerInvariant();
}
