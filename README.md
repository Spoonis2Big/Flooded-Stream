# Flooded Stream

*(formerly Faded Streamz; the projects and code namespaces still use that name)*

An IPTV player for Windows (with a [Roku app](roku/README.md) and an [Android app for phones and TVs](android/README.md)): load an M3U playlist (or an Xtream Codes login), browse channels with
logos and what's on now, and watch them in the built-in player.

## Run it

```powershell
dotnet run --project src/FadedStreamz.App
```

Try it with the public test streams in `samples/test-streams.m3u`: click ⚙, choose the file with **…**, then **Load**.
For guide data, run `samples/make-test-guide.ps1` (it writes `samples/test-guide.xml` around the current time) and
choose that file as the TV guide. Or do it all from the command line:

```powershell
dotnet run --project src/FadedStreamz.App -- --playlist samples/test-streams.m3u --epg samples/test-guide.xml --show-guide
```

## Get the .exe

Every push builds Flooded Stream on GitHub (see `.github/workflows/windows-build.yml`). Open the **Actions** tab,
pick the latest **Windows build** run and download **FloodedStream-win-x64** under *Artifacts*. Unzip it and run
`FloodedStream.exe`; no .NET install is needed. Keep the whole folder together, because the player needs the DLLs and the
`libvlc` folder next to the `.exe`. Pushing a tag such as `v0.1.0` also attaches the zip to a GitHub Release.

To build it yourself on Windows:

```powershell
dotnet publish src/FadedStreamz.App -c Release -r win-x64 --self-contained true -o publish
```

## Features

- M3U / M3U8 playlists from a URL or a local file (`tvg-id`, `tvg-logo`, `group-title`, `#EXTGRP`)
- Xtream Codes login, converted to the provider's M3U and XMLTV URLs
- XMLTV TV guide, plain or `.gz`: what's on now, a progress bar and what's next for each channel
- **TV guide grid** (button or **G**): channels × time over a 24-hour window, programmes on now highlighted,
  a now-line, programme details on click, double-click a current programme or click a channel name to watch.
  Scroll time with **Shift+wheel**, **←/→** or the bottom scrollbar; **Now** jumps back to the current time.
  It shows the category chosen in the sidebar and follows the search. Audio keeps playing while the guide is open.
- **Categories first**: the sidebar opens on All channels, Favorites and each playlist group (with counts, in the
  provider's order). Pick one to see its channels; **‹** or **Backspace** goes back. Searching from the category
  list searches every channel.
- **DVR recording** (no extra software needed; uses libVLC):
  - **Record now**: the ● button in the player (or **R**) records the current programme, from 1 min before to
    2 min after its guide times. Without guide data it records until you stop it (max 4 hours).
  - **Schedule**: select a programme in the TV guide and choose **Record**; scheduled programmes get a red dot.
  - **Recordings** page (button or **R** from the guide): recording, scheduled and finished items, with
    Stop / Cancel / Play / Show file. ✕ removes an entry but keeps the file.
  - Files are saved as `.ts` in `Videos\Flooded Stream` (change it in ⚙ settings). The schedule is saved encrypted in
    `%AppData%\Flooded Stream\recordings.dat`.
  - Flooded Stream must be running for scheduled recordings to happen. If it was closed during a programme, the rest of
    the programme is recorded when it's reopened. Closing Flooded Stream while recording asks first.
  - Many providers allow one stream at a time, so recording one channel while watching another may fail.
- **Movies and Series** (tabs at the top of the sidebar):
  - With an Xtream Codes login (or a playlist URL like `…/get.php?username=…&password=…`), the full library
    comes from the provider's API: categories, posters, ratings, plots, cast, and seasons with episodes.
  - With a plain M3U playlist, entries at `…/movie/…` and `…/series/…` URLs are used instead; episodes are grouped
    into shows from names like `Show S01E02`. These entries no longer clutter the Live TV list.
  - Categories include **Recently added**; search filters the poster grid.
  - The player gets a seek bar, pause/play and skip buttons (**Space**, **←** 10 s, **→** 30 s), and resumes movies,
    episodes and recordings where you left off ("Resume from 12:34"). **Esc** returns to the library.
  - No provider to test with? Run `python samples/mock-xtream.py` and sign in with server
    `http://127.0.0.1:8765`, username `demo`, password `demo`.
- Search (by channel or programme) and favorites
- Playback via libVLC (HLS, MPEG-TS and most other formats)
- Keyboard: **PgUp/PgDn** change channel, **G** guide, **R** record / recordings, **F11** full screen, **Esc** exit full screen/guide, **M** mute, **Ctrl+F** search
- Command line: `--playlist <url|file>`, `--epg <url|file>`, `--show-guide`
- Settings are saved to `%AppData%\Flooded Stream\settings.dat`, encrypted with Windows DPAPI because playlist URLs often contain passwords
  (settings from an earlier version under `Faded Streamz` are copied over the first time it runs)

## Look

The same theme as the Android and Roku apps, adapted to a mouse and keyboard: true black with layered greys and
one blue accent, rounded cards and capsule buttons, a white outline on hovered posters, and guide programmes
tinted with each channel's own colour. Channels without a logo get their initials on that colour. The colours come
from `ChannelTheme` in Core, which uses the same formula as the other apps so a channel looks alike everywhere.

## Layout

| Path | Contents |
|---|---|
| `src/FadedStreamz.Core` | Playlist and guide parsing, no UI (`M3uParser`, `XmltvParser`, `EpgIndex`, `SourceLoader`, `XtreamAccount`, `ChannelTheme`) |
| `src/FadedStreamz.App` | WPF app (`MainWindow`, `MainViewModel`, `ChannelItem`, `AppSettings`) |
| `tests/FadedStreamz.Core.Tests` | xUnit tests for the parsers (`dotnet test`) |
| `roku/` | Roku version (BrightScript/SceneGraph), early stage: see [roku/README.md](roku/README.md) |

## Ideas for next steps

- Guide: a day picker to jump ahead, and reminders
- DVR: series recording ("record every episode"), automatic reconnect if a stream drops, a disk-space check,
  and waking the PC / running in the tray for scheduled recordings
- Catch-up / timeshift for providers that support it
- VOD: "Continue watching" row, next-episode autoplay, favourites for movies/series, subtitle/audio track picker
- Multiple playlists and profiles
- Picture-in-picture or multi-view
