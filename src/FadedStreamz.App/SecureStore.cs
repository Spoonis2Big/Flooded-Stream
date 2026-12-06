using System.IO;
using System.Security.Cryptography;
using System.Text.Json;

namespace FadedStreamz.App;

/// <summary>
/// Reads and writes JSON files under %AppData%\Flooded Stream, encrypted with Windows DPAPI so only the
/// current Windows user can read them (stream URLs often contain provider passwords).
/// </summary>
internal static class SecureStore
{
    private static readonly string Folder = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Flooded Stream");

    /// <summary>The app's folders under its earlier names, newest first.</summary>
    private static readonly string[] OldFolders =
    [
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Faded Streamz"),
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Airwave"),
    ];

    private static bool _migrated;

    /// <summary>
    /// One-time copy of settings, favorites, resume points and the recording schedule from the folder
    /// of an earlier name (Faded Streamz, or before that Airwave). Files already in the new folder are never
    /// overwritten, so the newest name wins; the old folders are left as they are.
    /// </summary>
    private static void MigrateOldData()
    {
        if (_migrated) return;
        _migrated = true;
        try
        {
            foreach (var oldFolder in OldFolders)
            {
                if (!Directory.Exists(oldFolder)) continue;
                Directory.CreateDirectory(Folder);
                foreach (var file in Directory.EnumerateFiles(oldFolder, "*.dat"))
                {
                    var target = Path.Combine(Folder, Path.GetFileName(file));
                    if (!File.Exists(target)) File.Copy(file, target);
                }
            }
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            // Not fatal: the app just starts with default settings.
        }
    }

    public static T? Load<T>(string fileName)
    {
        MigrateOldData();
        try
        {
            var path = Path.Combine(Folder, fileName);
            if (!File.Exists(path)) return default;
            var json = ProtectedData.Unprotect(File.ReadAllBytes(path), null, DataProtectionScope.CurrentUser);
            return JsonSerializer.Deserialize<T>(json);
        }
        catch (Exception ex) when (ex is IOException or CryptographicException or JsonException or UnauthorizedAccessException)
        {
            return default; // corrupt, or written by another Windows user: start fresh
        }
    }

    public static void Save<T>(string fileName, T value)
    {
        try
        {
            Directory.CreateDirectory(Folder);
            var json = JsonSerializer.SerializeToUtf8Bytes(value);
            var path = Path.Combine(Folder, fileName);
            var temp = path + ".tmp";
            File.WriteAllBytes(temp, ProtectedData.Protect(json, null, DataProtectionScope.CurrentUser));
            File.Move(temp, path, overwrite: true); // never leave a half-written file behind
        }
        catch (Exception ex) when (ex is IOException or CryptographicException or UnauthorizedAccessException)
        {
            // Non-fatal: the data just won't persist this time.
        }
    }
}
