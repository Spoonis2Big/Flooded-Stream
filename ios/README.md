# Flooded Stream for iPhone and iPad

A native SwiftUI app for **iPhone and iPad** (iOS / iPadOS 17 or later): one app, one App Store listing. It has the
same screens and design as the [Android phone and tablet app](../android/README.md): Home, Live TV, TV Guide,
Movies, Series, details pages, search and full-screen players.

**Status: runs in the iPhone and iPad simulators, not yet tried on a real device.** Every tab, the guide, search,
settings, live TV and movies have been tried against a mock provider (iOS 26.3). Not tried yet: a real provider, TMDB
with a real key, picture in picture and AirPlay. The shared core is ported from the Android app and is tested against
the same sample files.

## What it does

- **Tabs**: Home, Live TV, Series and Movies (only Home and Live TV when the source has no on-demand library), using
  the native tab bar, so iPad gets its top tab bar and sidebar. Settings and search are the round buttons top right.
  - **Home**: a swipeable hero of the newest movies and series (or channels on now), Continue watching
    (movies, episodes and recent channels), a TV Guide preview, colourful category cards and favorite channels.
  - **Live TV**: Continue watching, Favorites, a TV Guide preview and every category as a grid, A–Z. Look-alike
    groups are merged and groups fold into sections (Sports, News, Kids…); touch and hold a category to hide it or
    move it to another section.
  - **TV Guide**: a category menu in the title (with chips for the groups of a section), program search, and a timeline from the half hour before now to
    12 hours ahead. Drag sideways (or use ‹ Now ›) to move through time; all rows move together. Touch and hold a
    programme for its description and to add the channel to favorites.
  - **Movies / Series**: Continue watching, My list, Recently added and a row per category (A–Z, newest first; touch
    and hold a row's title to hide it), each with "View all" to a poster grid with its own filter.
  - **Settings › Hidden Categories** shows hidden categories again.
  - **Details**: full-bleed artwork, rating, year, length, genre, **Play** / **Resume from 41:12** / **Play Season 1:
    Episode 4**, play from the beginning, My list, plot, director, seasons and episodes with progress, cast.
  - **Search** across channels, what's on now, movies and series.
- **Players** are full screen (landscape on iPhone). Live: previous / next channel (also from the
  error message when a channel won't play), programme progress and what's next, favorite. Movies and episodes: seek bar, 10-second skips, the position saved every 10 s and on exit, and the
  next episode starting by itself. **AirPlay**, background audio and **picture in picture** (it starts when you
  leave the app while something plays).
- **Multiview**: up to four live channels at once in a 2×2 grid; the grid button in the live player opens it with
  the current channel. Tap a tile to hear it and show its buttons (full screen, change channel, remove); double-tap
  for full screen and back; **+** adds a channel from a picker with search and categories. Only one tile has sound,
  each keeps its own backup streams, and the tiles take no part in AirPlay or picture in picture. The number of tiles
  isn't capped by the provider's connection limit: most providers allow only one or two streams at once, so extra
  tiles may be refused. Close returns to the player on the channel being heard.
- **Settings**: Xtream Codes login, or an M3U playlist URL plus an optional XMLTV guide URL (plain or `.gz`).
  A `get.php` playlist URL is recognised as an Xtream login, as in the other apps. The login is kept in the
  **Keychain**. Also here: a TMDB key and "Fill missing logos" (both optional, see below).
- **The same tidying as the other apps** (rules and examples in the [main README](../README.md)): provider clutter
  is removed from names; a channel, movie or episode listed in several qualities is shown once, and when its stream
  won't play the next version is tried (versions AVPlayer can't open go last); channels with a missing or different
  guide id are matched to the guide by name or call sign; episode details show with the programme; missing logos come
  from the guide, or from iptv-org when turned on; and **TMDB**, with your own free key, fills in the posters, plots,
  cast and ratings your provider leaves out.
- Pull down on Home or Live TV to reload.
- **Fast start**: the channel list from the last launch shows at once while the fresh one downloads in the
  background (and replaces it only if it changed). With an Xtream login the live channels come from the account's
  API (`get_live_streams`), which is far smaller than its M3U: that one also lists every movie and episode. If the
  API doesn't answer, the M3U is used.

### Streams and formats

The player is Apple's AVPlayer. It plays HLS (`.m3u8`) and MP4 / MOV / M4V. Xtream panels send live channels as
plain MPEG-TS (`…/live/user/pass/123.ts`), which AVPlayer can't play, so the app asks for the same channel as HLS
(`…/123.m3u8`), as the Roku app does; nearly every panel serves both. Movies and episodes in **MKV, AVI** and similar
containers won't play; the details page warns when that's the case. Supporting them means bundling a player such as
VLCKit (MobileVLCKit), which would be the next step if your provider uses MKV a lot.

## Layout

| Path | Contents |
|---|---|
| `Core/` | Swift package `FloodedCore`, shared logic with no UI: `M3UParser`, `XMLTVParser` (streams large guides from disk), `EPGIndex`, `ChannelCatalog`, `XtreamAccount`, `XtreamLibrary` / `XtreamParser`, `PlaylistLibrary`, `Vod` models, `SourceLoader`, `HTTP`, `Gzip`, `StreamURL`, and the rules shared with the other apps: `TitleCleaner`, `Duplicates`, `ChannelMatcher`, `LogoDirectory`, `TMDBClient` (tested against the same files in `samples/`). Unit-tested; builds on macOS and Linux. |
| `FloodedStream/App/` | App entry point, `AppModel` (state shared by every screen: channels, guide, favorites, recent channels, movies and series, resume points, what's playing), orientation handling |
| `FloodedStream/Data/` | Settings (Keychain), favorites, recent channels and resume points (UserDefaults) |
| `FloodedStream/UI/` | Theme, frosted buttons and pills, cards, guide rows |
| `FloodedStream/Screens/` | Tabs and navigation, Home, Live TV, Guide, Movies / Series, Details, Search, Settings |
| `FloodedStream/Player/` | `PlayerController` (AVPlayer, reconnects live streams up to 3 times) and the live and on-demand players |
| `FloodedStream/Resources/` | Info.plist, app icon (made from `branding/logo.png`), accent colour |
| `FloodedStream.xcodeproj` | Generated by `tools/make_xcodeproj.py` |

## Build and run

You need a Mac with **Xcode 16** or later.

1. Open `ios/FloodedStream.xcodeproj`.
2. Pick an iPhone or iPad simulator and press Run (⌘R).
3. To run on your own iPhone or iPad: select the **FloodedStream** target → **Signing & Capabilities**, choose your
   team (a free Apple ID works for your own devices), connect the device and Run.

To try it without a provider, run `python samples/mock-xtream.py --lan` on the Mac and sign in with server
`http://<mac-ip>:8765` (or `http://localhost:8765` in the simulator), username `demo`, password `demo`.

Core tests: `cd ios/Core && swift test` (works on macOS and on Linux with a Swift toolchain).

After adding or removing a Swift file in `FloodedStream/`, either add it in Xcode or run
`python3 tools/make_xcodeproj.py` from the `ios` folder.

The **iOS** GitHub Actions workflow runs the core tests and builds the app for the simulator on every push that
touches `ios/`.

## Releases

iPhone releases are built on a Mac: GitHub's Mac runners are often too busy to pick the job up, so tags don't build
the iPhone app there (Windows and Android are still built and attached automatically).

**Unsigned .ipa** for sideloading (see below):

```bash
git fetch origin && git checkout v0.5.1      # the release's tag
ios/tools/make-ipa.sh
```

That writes `ios/dist/FloodedStream-ios-unsigned.ipa`. On GitHub open the release, click the pencil (Edit), drag the
file into the assets box and click **Update release**.

**TestFlight** from Xcode (needs the Apple Developer Program, $99/year, and the app created in App Store Connect,
steps 1–3 below): sign in under Xcode → Settings → Accounts, pick your team under the FloodedStream target's Signing &
Capabilities, choose *Any iOS Device*, then Product → **Archive** → Distribute App → **TestFlight & App Store**.

`.github/workflows/ios-release.yml` can still do both on GitHub when a Mac runner is free: Actions → **iOS release**
→ Run workflow, choosing the release's tag. Its TestFlight upload needs the API key secrets below.

### TestFlight from GitHub (needs the Apple Developer Program, $99/year)

GitHub archives a signed build and uploads it to App Store Connect; testers install it with Apple's TestFlight app.
Xcode on GitHub makes the certificate and provisioning profile itself, using an App Store Connect API key. Set up once:

1. **Join** the [Apple Developer Program](https://developer.apple.com/programs/). Your **Team ID** is under
   developer.apple.com → Account → Membership details.
2. **Register the bundle id**: developer.apple.com → Certificates, IDs & Profiles → Identifiers → **+** → App IDs →
   App, Bundle ID (explicit) `app.floodedstream`. If it's taken, use your own (e.g. `com.yourname.floodedstream`) and
   set it as a repository **variable** named `IOS_BUNDLE_ID` (Settings → Secrets and variables → Actions → Variables).
3. **Create the app**: [App Store Connect](https://appstoreconnect.apple.com) → Apps → **+** → New App: iOS, name
   "Flooded Stream" (any free name), that bundle id, SKU `floodedstream`.
4. **Make an API key**: App Store Connect → Users and Access → Integrations → App Store Connect API → Team Keys →
   **+**, access **Admin** (Xcode needs it to create the distribution certificate). Download the `.p8` file; Apple
   only lets you download it once. Note the **Key ID** and the **Issuer ID** shown above the list.
5. **Add four repository secrets** (Settings → Secrets and variables → Actions → **Secrets** tab → New repository
   secret):

   | Secret | Value |
   | --- | --- |
   | `APPSTORE_KEY_ID` | the Key ID |
   | `APPSTORE_ISSUER_ID` | the Issuer ID |
   | `APPSTORE_KEY_P8` | the whole `.p8` file opened in Notepad, including the `BEGIN`/`END` lines |
   | `APPLE_TEAM_ID` | the Team ID |

After the workflow runs, the upload appears in App Store Connect → your app → TestFlight once Apple has processed it
(10–30 minutes). To let a friend in: TestFlight → **External Testing** → **+** to make a group, add the build (the
first build of each version goes through Beta App Review, usually within a day), then turn on **Public Link** and send
them that link. They install TestFlight from the App Store and open the link. Builds expire after 90 days.

Without the secrets, this job is skipped with a notice and the rest of the release goes ahead.

### Unsigned .ipa (free)

`FloodedStream-ios-unsigned.ipa` (from `tools/make-ipa.sh`) goes on the GitHub Release. iPhones only run signed apps, so it is installed
with [Sideloadly](https://sideloadly.io) or [AltStore](https://altstore.io) from a computer, which sign it with the
installer's own (free) Apple ID:

1. Plug the iPhone into the computer, open Sideloadly, drop the `.ipa` in, enter an Apple ID and click Start.
2. On the iPhone: Settings → General → VPN & Device Management → trust that Apple ID; and on iOS 16 or later turn on
   Settings → Privacy & Security → Developer Mode (the phone restarts).

With a free Apple ID the app stops opening after 7 days until it is sideloaded again (AltStore can refresh it over
Wi-Fi). Favorites and settings are kept when you re-install the same app over it.

## Before publishing

- **Bundle identifier**: `app.floodedstream` is a placeholder. Change `BUNDLE_ID` in `tools/make_xcodeproj.py` (and
  regenerate) or the target's Bundle Identifier in Xcode to one based on a domain you own, before the first upload.
- **Apple Developer Program** membership is needed for TestFlight and the App Store (see Releases above).
- **App Review**: IPTV players get extra scrutiny. Describe it as a player that comes with no content (the settings
  screen already says so), and give the reviewer a working test login, e.g. the mock server on a public host.
- **App Transport Security** is relaxed (`NSAllowsArbitraryLoads`) because providers serve over plain http; explain
  that in the review notes.
- Screenshots: 6.9" iPhone and 13" iPad sizes.

## Next steps

1. Run it on a real iPhone and iPad with a real provider, especially picture in picture, AirPlay and background audio.
2. MKV and other containers through VLCKit.
3. Local playlist files through the Files app (`SourceLoader` already reads local files).
4. Top Shelf / Apple TV (tvOS) version: the core package already builds for tvOS.
