using System.IO;
using System.Security.Cryptography;
using System.Text.Json;
using FadedStreamz.Core;

namespace FadedStreamz.App;

/// <summary>
/// The live channels last loaded (already tidied and merged), kept between launches in
/// %LocalAppData%\Flooded Stream so the list shows at once while the fresh one downloads. Encrypted with Windows
/// DPAPI like the settings, since stream URLs usually hold the provider password. Only the latest source's list is
/// kept; another login or playlist never sees it.
/// </summary>
internal static class ChannelCache
{
    private static readonly string FilePath = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Flooded Stream", "channels.dat");

    private sealed record Saved(string Source, List<Channel> Channels);

    /// <summary>The channels saved for <paramref name="source"/> (the playlist URL or file), or null.</summary>
    public static List<Channel>? Load(string source)
    {
        try
        {
            if (!File.Exists(FilePath)) return null;
            var json = ProtectedData.Unprotect(File.ReadAllBytes(FilePath), null, DataProtectionScope.CurrentUser);
            var saved = JsonSerializer.Deserialize<Saved>(json);
            return saved is not null && saved.Source == GuideCache.Digest(source) && saved.Channels.Count > 0 ? saved.Channels : null;
        }
        catch (Exception ex) when (ex is IOException or CryptographicException or JsonException or UnauthorizedAccessException or NotSupportedException)
        {
            return null; // unreadable, or written by another Windows user: load as before
        }
    }

    /// <summary>True when the two lists hold the same channels, in the same order.</summary>
    public static bool Same(IReadOnlyList<Channel> a, IReadOnlyList<Channel> b) =>
        a.Count == b.Count && JsonSerializer.SerializeToUtf8Bytes(a).AsSpan().SequenceEqual(JsonSerializer.SerializeToUtf8Bytes(b));

    /// <summary>Replaces what was saved, for any source.</summary>
    public static void Save(List<Channel> channels, string source)
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(FilePath)!);
            var json = JsonSerializer.SerializeToUtf8Bytes(new Saved(GuideCache.Digest(source), channels));
            var temp = FilePath + ".tmp";
            File.WriteAllBytes(temp, ProtectedData.Protect(json, null, DataProtectionScope.CurrentUser));
            File.Move(temp, FilePath, overwrite: true);
        }
        catch (Exception ex) when (ex is IOException or CryptographicException or UnauthorizedAccessException or NotSupportedException)
        {
            // No cache this time: the next launch just loads as before.
        }
    }
}
