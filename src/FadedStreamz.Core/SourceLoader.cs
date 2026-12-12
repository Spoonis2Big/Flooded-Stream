using System.IO.Compression;
using System.Text;

namespace FadedStreamz.Core;

/// <summary>Loads playlists and guides from a URL or a local file path. Handles gzipped guides.</summary>
public sealed class SourceLoader(HttpClient http)
{
    public async Task<List<Channel>> LoadPlaylistAsync(string source, CancellationToken ct = default)
    {
        await using var stream = await OpenAsync(source, ct);
        using var reader = new StreamReader(stream, Encoding.UTF8, detectEncodingFromByteOrderMarks: true);
        var text = await reader.ReadToEndAsync(ct);
        return await Task.Run(() => M3uParser.Parse(text), ct);
    }

    public async Task<EpgIndex> LoadGuideAsync(string source, CancellationToken ct = default)
    {
        await using var stream = await OpenAsync(source, ct);
        return await Task.Run(() => new EpgIndex(XmltvParser.ParseGuide(stream)), ct);
    }

    private async Task<Stream> OpenAsync(string source, CancellationToken ct)
    {
        source = source.Trim();
        Stream raw;
        if (Uri.TryCreate(source, UriKind.Absolute, out var uri) && (uri.Scheme == "http" || uri.Scheme == "https"))
        {
            // Buffer into memory so we can sniff the gzip header.
            var bytes = await http.GetByteArrayAsync(uri, ct);
            raw = new MemoryStream(bytes);
        }
        else
        {
            raw = File.OpenRead(source);
        }

        return await MaybeDecompressAsync(raw, ct);
    }

    private static async Task<Stream> MaybeDecompressAsync(Stream raw, CancellationToken ct)
    {
        if (!raw.CanSeek)
        {
            var copy = new MemoryStream();
            await raw.CopyToAsync(copy, ct);
            await raw.DisposeAsync();
            copy.Position = 0;
            raw = copy;
        }

        var header = new byte[2];
        var read = await raw.ReadAsync(header, ct);
        raw.Position = 0;
        return read == 2 && header[0] == 0x1F && header[1] == 0x8B
            ? new GZipStream(raw, CompressionMode.Decompress)
            : raw;
    }
}
