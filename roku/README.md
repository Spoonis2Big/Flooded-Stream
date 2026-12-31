# Flooded Stream for Roku

A Roku version of Flooded Stream, written in BrightScript and SceneGraph (Roku apps can't run .NET or libVLC,
so this is a separate app; the parsing logic is ported from `src/FadedStreamz.Core`).

**Status: works on a Roku TV with an Xtream Codes login** (loading channels and playing them was confirmed on a
device). The TV guide, Movies and Series, search and the player improvements are newer and not yet tried on a
device: the code compiles and lints clean, and the parsing passes its off-device tests and runs against the mock
server's real answers.

## What it does

Sections along the top (**▲** from the top of a list, or **Back**, gets there; **◀ ▶** switch, **▼** enters):

- **Live TV**: categories on the left (Search, All channels, Favorites, then sections and groups A–Z, with counts),
  channels on the right with number, logo, what's on now and a progress bar. Look-alike groups ("Sports HD",
  "Sports (Backup)") are merged, and groups are folded into sections (Sports, News, Kids…); **OK** on a section
  shows its groups. **OK** on a channel plays, **\*** adds or removes a favorite; **\*** on a category opens a menu
  to hide it or move it to another section.
  Search finds channels by name or by the programme on now.
- **TV Guide**: a grid of the category chosen in Live TV, 2 hours across, with the now-line and the focused
  programme's details. **◀ ▶** programmes, **▲ ▼** channels, **◀◀ ▶▶** page, **Replay** back to now, **OK** watches.
- **Movies** and **Series**: Search, Recently added and the provider's categories A–Z (look-alikes merged, **\***
  hides one), as poster grids, newest first. A movie opens
  its details with **Play** or **Resume from 12:34**; a series opens its seasons and episodes (with how far each was
  watched). The next episode starts by itself when one ends.
- **Search**: channels, what's on now, movies and series at once, with what was found per kind on the left.
- **Settings**: Xtream Codes login or M3U playlist URL, whether the app opens by playing the last channel, and
  showing hidden categories again and putting moved ones back.

While watching live TV: **▲ ▼** change channel, **\*** shows the channel banner (now / next with progress),
**Replay** goes back to the previous channel, **Back** returns to the list on the channel you were watching.
If a stream drops it reconnects up to 3 times before giving up.

Guide data and Movies / Series need an Xtream Codes login (or a `get.php` playlist URL, which is turned into one).
With a plain M3U playlist you get Live TV only.
Not possible on Roku: DVR recording (apps can't write video to storage) and local playlist files (URLs only).

### Look

The same theme as the Android app (and, in time, the Windows one), laid out for a TV remote: true black, layered
grey rounded cards, Flooded Stream blue as the only accent and red only for LIVE. The sections sit in a glass capsule
at the top; the focused row, button or programme turns white with dark text, and the focused poster grows inside a
white ring. Posters have rounded corners and their rating in the corner; guide rows are tinted per channel (the same
colour as on Android), with the part of the programme on now that has already aired shaded. Channels without a logo
get their initials on a coloured tile. **Not yet checked on a device**: the layout was written blind, so spacing may
need adjusting once it's seen on a TV.

SceneGraph has no rounded rectangles, so the shapes are small white 9-patch images in `images/ui/` (drawn by
`scripts/make-images.py`) tinted with `blendColor`; the colours are listed in `components/lib/Theme.brs`.

## Things that work differently from the desktop app

- **Live streams are played as HLS.** Roku can't play the continuous MPEG-TS streams Xtream panels send by
  default, so Xtream channels use `…/live/user/pass/<id>.m3u8`, and M3U entries at `…/live/….ts` are rewritten to
  `.m3u8` (Xtream panels serve both). Other `.ts` streams may not play.
- **Guide data comes per channel** from Xtream's `get_short_epg` (the next 12 programmes), loaded for the channels
  on screen, 4 at a time. The full XMLTV file is too big for a Roku's memory. The guide grid can scroll as far
  ahead as that data goes.
- **Movies and Series are loaded one category at a time** (`get_vod_streams&category_id=…`). Recently added and
  search download the whole list, so they're slower with big libraries.
- **Fast start.** The channel list from the last launch (already tidied and merged) is kept in `cachefs:` and shown
  at once; the fresh list downloads behind it and is swapped in quietly if it changed, keeping the category you're
  on. With an Xtream login, the login check, the categories and the channels download at the same time.
- **Big playlists.** Roku devices have little memory. A very large plain M3U (tens of thousands of entries) may be
  slow or fail; an Xtream login is much lighter.
- **Plain-text labels.** Roku's built-in fonts lack symbols like ★ ▶ ◀ … and draw them as empty boxes, so the
  app uses words in its hints and small images for the favorite star and the playing mark.
- **Settings aren't encrypted.** The registry is private to the app, but Roku has nothing like Windows DPAPI.
  It also holds only about 16 KB, so resume points are kept for the 50 most recent movies and episodes.

## Run it on your Roku

1. Turn on developer mode: on the remote press **Home ×3, Up ×2, Right, Left, Right, Left, Right**, accept the
   agreement and set a password. Note the IP address it shows.
2. Install the tooling (Node.js 18 or later): `cd roku` then `npm install`.
3. Either
   - `npm run package`, open `http://<roku-ip>` in a browser, sign in as `rokudev` with your password, and upload
     `out/flooded-stream.zip`; or
   - `npx bsc --deploy --host <roku-ip> --password <password>` to build and install in one step.
4. To see logs and errors while it runs: `telnet <roku-ip> 8085` (or use the BrightScript Language extension for
   VS Code, which also gives breakpoints).

To try everything without a provider, run the mock server on your PC with `python samples/mock-xtream.py --lan`
and sign in on the Roku with server `http://<pc-ip>:8765`, username `demo`, password `demo`. It has live channels
with made-up guide data, movies and series, all playing public test streams.

## Develop

| Command | Does |
|---|---|
| `npm run lint` | Compile-checks every file (BrighterScript) and lints it (bslint) |
| `npm test` | Runs `tests/ParserTests.brs` off-device in the brs interpreter (M3U, Xtream, guide data, movies and series) |
| `npm run package` | Builds `out/flooded-stream.zip` for sideloading |

## Layout

| Path | Contents |
|---|---|
| `manifest` | App title, version, icons, splash screen |
| `source/main.brs` | Entry point: creates the screen and `MainScene` |
| `components/MainScene` | Sections, details page and player; channel up/down, reconnecting, resume points; overlays |
| `components/TabBar` | The section tabs |
| `components/PillItem` | Capsule rows and buttons (categories, seasons, settings, Play) |
| `components/LiveScreen`, `ChannelListItem` | Live TV: categories, search, channel rows with now playing |
| `components/GuideScreen` | TV guide grid |
| `components/VodScreen`, `PosterItem` | Movies / Series poster grids |
| `components/SearchScreen` | Search across channels, movies and series |
| `components/VodDetailsScreen`, `EpisodeItem` | Movie or series details, seasons and episodes |
| `components/InfoBanner` | Channel banner over live TV |
| `components/SetupScreen` | Settings: Xtream login / M3U URL, start-up option |
| `components/tasks/` | Background work: `LoadSourceTask` (channels), `EpgTask` (guide data), `VodTask` (movies, series) |
| `components/lib/` | Shared code: `M3uParser`, `Xtream`, `Epg`, `Vod`, `Catalog`, `Categories` (merging, sections, A–Z, hidden categories), `SourceLoader`, `EpgClient`, `Http`, `Settings`, `Util`, `Theme` (colours, channel tints, initials) |
| `tests/` | Off-device tests for `components/lib` |
| `images/` | Icons and splash screens, made from the desktop app's icon |

## Next steps

1. Try the new sections on a device and fix what turns up (most likely: which remote keys the video player keeps
   for itself, how the guide grid feels, and speed with large libraries).
2. Guide data for plain M3U playlists from a (small) XMLTV file.
3. Continue watching row, favorites for movies and series, subtitle and audio track choice.
