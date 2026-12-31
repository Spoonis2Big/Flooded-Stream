# Flooded Stream

*(formerly Faded Streamz; the projects and code namespaces still use that name)*

An IPTV player for Windows (with a [Roku app](roku/README.md), an [Android app for phones and TVs](android/README.md) and an [iPhone and iPad app](ios/README.md)): load an M3U playlist (or an Xtream Codes login), browse channels with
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
pick the latest **Windows build** run and download **FloodedStream-win-x64** under *Artifacts*. Pushing a tag such as
`v0.1.0` also attaches `FloodedStream-win-x64.zip` (plus the Android APK, see `android/README.md`; the iPhone `.ipa` is built on a Mac, see `ios/README.md`) to a GitHub Release, which anyone can download without a GitHub account.

To build the zip yourself on Windows (needs the .NET 8 SDK):

```powershell
powershell -ExecutionPolicy Bypass -File tools\package-windows.ps1
```

That writes `dist\FloodedStream-win-x64.zip` (about 110 MB). To run it on another PC:

1. Unzip it somewhere (right-click → *Extract All*). Running it from inside the zip doesn't work.
2. Open the folder and run `FloodedStream.exe`. No .NET or VLC install is needed; keep the whole folder together.
3. The app isn't code-signed, so Windows SmartScreen may say it "protected your PC": click *More info* → *Run anyway*.

## Features

- M3U / M3U8 playlists from a URL or a local file (`tvg-id`, `tvg-logo`, `group-title`, `#EXTGRP`)
- **Tidy names** (all apps): provider clutter is removed from channel, movie, series, episode and group names.
  `|US| ESPN ᴴᴰ ★` shows as `ESPN HD`, `EN - The Matrix (1999) [4K]` as `The Matrix 4K` (with 1999 as its year), and
  the group `|UK| SPORTS` as `Sports`. Country prefixes on groups are kept (`US · Sports`) only when the playlist
  has several countries. The quality stays in the name so HD and 4K copies can be told apart; the provider's name
  is still used to match the TV guide. The rules are in `TitleCleaner` (C#, Kotlin, Swift and BrightScript), and all four
  are tested against `samples/title-cleaner-cases.tsv`; add a line there when a name comes out wrong.
- **One entry per channel** (all apps): a channel listed in several qualities ("ESPN FHD", "ESPN HD", "ESPN 4K") is shown once. It plays full HD first, and if that stream fails, the next version plays by itself. Movies and series listed more than once are merged the same way, and a movie listed in several categories appears in each of them.
- **Fewer, tidier categories** (all apps): look-alike groups ("Sports", "Sports HD", "Sports (Backup)")
  merge into one. Live TV groups fold into broad sections (Sports, News, Kids, Movies, Music, Documentaries, Local,
  Religion, Entertainment, keeping the country in front: `US · Sports`) when a section would hold two or more;
  open a section to pick one of its groups. Categories are listed A–Z under All channels and Favorites, channels
  stay in the provider's order and movies and series are newest first. Hide a category you never watch (touch and
  hold it on the phone, hold OK on Android TV, **\*** on Roku, right-click on Windows); Settings lists hidden ones to
  show again.
- **Sort live categories your way** (all apps): the same menu that hides a live TV category also moves it. Take
  "UK · Sky Sports" out of `UK · Sports` and put it in any other broad section (`UK · Entertainment`, `Movies`…), or
  leave it on its own; moving a section moves all its groups. **Back to where it was** undoes it. Whole groups move,
  not single channels, and each device remembers its own moves. The rules are in `CategoryRules` (C#, Kotlin, Swift) and `Categories.brs`, tested against
  `samples/category-cases.tsv`.
- **Movie and series details from TMDB** (all apps, optional): with your own free key from themoviedb.org (sign up, then Settings › API), a movie or series you open gets the poster, plot, genre, cast, director, running time, year and rating your provider left out. The provider's own details always win; TMDB only fills the blanks, and a title is matched only when the name (and year, if known) agree. The key goes in the settings panel (Windows), Settings › Movie & Series Details (Android, iPhone and iPad) or Settings › Movie details from TMDB (Roku). This product uses the TMDB API but is not endorsed or certified by TMDB.
- Xtream Codes login, converted to the provider's M3U and XMLTV URLs
- XMLTV TV guide, plain or `.gz`: what's on now, a progress bar and what's next for each channel
- **Reconnects by itself** (all apps): a live channel that drops is opened again, up to three times in a row before it
  gives up. The count starts over once it plays again.
- **Fast start** (all apps): the channel list from the last launch shows at once while the fresh one downloads
  behind it, and is swapped in quietly if it changed. The TV guide is kept too (Windows, Android, iPhone and iPad):
  it shows at once, and at start-up it is downloaded again only once it is 4 hours old; the Load / reload button always
  downloads it. Only the latest playlist's and guide's copies are kept, as cache files named by a hash of their
  address (which usually holds your password); on Windows the channel list is also encrypted for your Windows user.
- **Guide matching** (Windows, Android, iPhone and iPad): channels whose guide id is missing or written differently still get
  their guide, matched by name ("Sky Atlantic HD" → `SkyAtlantic.uk`), by a US station's call sign ("(KCAL)"), with the
  country from the group or name deciding between look-alikes. When two guide channels fit equally, none is used.
  Channels with no logo get the guide's. Episode details show with the programme: "New · S2 E5 · episode title ·
  category". (Roku gets its guide from the provider for each channel, so it needs no matching.)
- **Channel logos from iptv-org** (Windows, Android, iPhone and iPad, off by default; turn on in settings): channels that neither
  the playlist nor the guide gives a logo get one from the public [iptv-org](https://github.com/iptv-org/database)
  channel database, matched by guide id, call sign or name, and only within the channel's own country. The lists
  (about 14 MB) are downloaded at most once a week and kept as a small cache file; adult channels are left out.
- **Multiview** (Windows, Android, iPhone and iPad): up to four live channels at once in a 2×2 grid, with sound from
  one of them. On Windows: ▦ in the player bar or **V**; click a tile, then a channel in the list (or Page Up / Down)
  to put it there; double-click a tile to fill the player and back; ✕ removes one; **Esc** leaves, on the channel
  you were hearing. Each tile keeps its own backup streams. The number of tiles isn't capped, but most providers
  allow only one or two streams at once, so extra tiles may be refused. (Roku can only play one video at a time.)
- **TV guide grid** (button or **G**): channels × time over a 24-hour window, programmes on now highlighted,
  a now-line, programme details on click, double-click a current programme or click a channel name to watch.
  Scroll time with **Shift+wheel**, **←/→** or the bottom scrollbar; **Now** jumps back to the current time.
  It shows the category chosen in the sidebar and follows the search. Audio keeps playing while the guide is open.
- **Categories first** (Windows): the sidebar opens on All channels, Favorites, then sections and groups A–Z (with
  counts). Pick one to see its channels; a section's groups show as pills above its channels. Right-click a category to
  hide or move it; ⚙ › Hidden categories shows a hidden one again; **‹** or **Backspace** goes back.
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
  - Categories include **Recently added**; search filters the poster grid too.
  - The player gets a seek bar, pause/play and skip buttons (**Space**, **←** 10 s, **→** 30 s), and resumes movies,
    episodes and recordings where you left off ("Resume from 12:34"). **Esc** returns to the library.
  - No provider to test with? Run `python samples/mock-xtream.py` and sign in with server
    `http://127.0.0.1:8765`, username `demo`, password `demo`.
- **One search for everything** (all apps): channels, what's on now, movies and series together. On Windows the
  search box works from every section and lists what it finds under Channels, Movies and Series; on Android TV and
  Roku there's a **Search** tab; on phones and tablets it's the search button.
- Favorites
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
- Picture-in-picture on Android
