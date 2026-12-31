namespace FadedStreamz.App;

/// <summary>User settings, stored encrypted in %AppData%\Flooded Stream\settings.dat.</summary>
public sealed class AppSettings
{
    private const string FileName = "settings.dat";

    public string PlaylistSource { get; set; } = "";
    public string GuideSource { get; set; } = "";
    public List<string> Favorites { get; set; } = [];
    public string? LastChannelUrl { get; set; }

    /// <summary>Hidden live TV categories: group names, and "section:" keys for whole sections.</summary>
    public List<string> HiddenCategories { get; set; } = [];

    /// <summary>Live TV groups the user moved: group name → the section it's in now ("": on its own).</summary>
    public Dictionary<string, string> MovedCategories { get; set; } = [];

    /// <summary>Hidden movie and series categories: "Movie:&lt;id&gt;" or "Series:&lt;id&gt;".</summary>
    public List<string> HiddenVodCategories { get; set; } = [];
    public int Volume { get; set; } = 80;

    /// <summary>The user's own TMDB API key or read access token, for movie and series details. Empty: not used.</summary>
    public string TmdbKey { get; set; } = "";

    /// <summary>Fill missing channel logos from the iptv-org channel database (downloaded weekly, about 14 MB).</summary>
    public bool IptvOrgLogos { get; set; }

    /// <summary>Where DVR recordings are saved. Empty means Videos\Flooded Stream.</summary>
    public string RecordingsFolder { get; set; } = "";

    /// <summary>Resume points for movies, episodes and recordings: stream URL → milliseconds.</summary>
    public Dictionary<string, long> WatchPositions { get; set; } = [];

    public static AppSettings Load() => SecureStore.Load<AppSettings>(FileName) ?? new AppSettings();

    public void Save() => SecureStore.Save(FileName, this);
}
