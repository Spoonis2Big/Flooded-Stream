# Flooded Stream for Android (phones, tablets and TVs)

One app for **Android phones and tablets, Android TV / Google TV and Fire TV**. It is a single APK / app bundle
with a single Play Store listing: at start-up it checks whether it is running on a TV and shows the TV interface
(D-pad focus, 10-foot layout) or the phone interface (touch). The manifest makes it installable on both: neither a
touchscreen nor the TV feature is required, and it has a `LEANBACK_LAUNCHER` entry and banner for the TV home screen.

**Status: builds, not yet tried on a device.** The screens have been checked as rendered screenshots. The shared core (playlist, guide and Xtream parsing) is ported from
`src/FadedStreamz.Core` and passes its unit tests; the app builds in debug and release and passes Android lint.
It has not been run on a phone, TV or emulator yet.

## What it does so far

| Home | Movies | Details | Guide |
|---|---|---|---|
| <img src="docs/screenshots/phone_home.png" width="190"> | <img src="docs/screenshots/phone_movies.png" width="190"> | <img src="docs/screenshots/phone_series_details.png" width="190"> | <img src="docs/screenshots/phone_guide.png" width="190"> |

| Tablet | TV |
|---|---|
| <img src="docs/screenshots/tablet_home.png" width="400"> | <img src="docs/screenshots/tv_home.png" width="400"> |

The phone and tablet design takes its layout cues from UHF on iPhone and iPad: full-bleed artwork, a floating
capsule tab bar, frosted title pills and round buttons, grey section titles with "view all", and guide rows tinted
per channel. It keeps Flooded Stream's own name, icon and blue accent (`Brand.Accent` in `ui/Theme.kt`).
Screenshots of every screen are in `docs/screenshots`.

- **Phone and tablet**: a floating tab bar with **Home**, **Live TV**, **Series** and **Movies** (only Home and
  Live TV when the source has no on-demand library); settings and search are the round buttons top right.
  - **Home**: a swipeable hero of the newest movies and series (or channels on now, when there are none) with
    **More info**, then Continue watching (movies, episodes and recent channels), a TV Guide preview, colourful
    category cards and favorite channels.
  - **Live TV**: Continue watching, Favorites, a TV Guide preview and every category as a two-column grid, A–Z.
    Look-alike groups are merged and groups fold into sections (Sports, News, Kids…); long-press a category to hide it
    or move it to another section.
  - **TV Guide**: a category menu (with chips for the groups of a section), program search, and a timeline from the half hour before now, 12 hours ahead,
    that scrolls sideways for all channels together; the part of each programme already aired is shaded.
  - **Movies / Series**: Continue watching, My list, Recently added and a row per category (A–Z, newest first;
    long-press a row's title to hide it), each with "view all" to a poster grid with its own filter.
  - **Settings › Hidden Categories** shows hidden categories again.
  - **Details**: full-bleed poster, rating, year, length, genre, **Play** / **Resume from 41:12** / **Play Season 1:
    Episode 4**, play from the beginning, add to My list, plot, director, seasons and episodes with progress, cast.
  - **Search** across channels, what's on now, movies and series.
  - **Players** are full-screen landscape. Live: previous / next channel and programme progress. Movies and episodes:
    seek bar, 10-second skips, the position saved every 10 s and on exit, and the next episode starting by itself.
  - Tablets get the same screens with larger cards and more grid columns.
- **TV**: the logo and a glass tab capsule at the top (**Home**, **Live TV**, **Guide**, **Movies**, **Series**,
  **Settings**); moving onto a tab opens it and **Back** goes from the content to the tabs, then to Home.
  Cards and buttons turn white (or get a white outline) and grow slightly when focused.
  - **Home**: a large hero describing whatever is focused (artwork on the right), then Continue watching,
    Favorite channels and the recently added movies and series.
  - **Live TV**: categories and channel search on the left (A–Z; a section lists its groups when opened), channel
    cards on the right with what is on now. **Long-press OK** on a channel adds a favorite, on a category
    hides it or moves it to another section.
  - **Guide**: 2½ hours per screen, programmes tinted with the channel's colour; the focused programme is described
    at the top.
  - **Search**: channels, what's on now, movies and series together.
  - **Movies / Series**: a hero, then rows per category (A–Z, newest first; **long-press OK** on a poster hides its
    row's category); details with Resume / From the start / My list, seasons
    and episodes.
  - Players: live **▲ ▼** or the channel keys change channel, **OK** shows the info banner. Movies and episodes:
    **OK** pauses, **◀ ▶** skip 10 s, rewind / fast-forward 30 s, the next-track key plays the next episode.
- **Multiview**: up to four live channels at once in a 2×2 grid. Only one tile has sound; each keeps its own
  backup streams. The number of tiles isn't capped by the provider's connection limit or the device: when the
  hardware video decoders are all busy (TV sticks often have one or two), Android's software decoders take over,
  which costs more CPU. Most providers allow only one or two streams at once, so extra tiles may be refused.
  - **Phone and tablet**: the grid button in the player opens it with the current channel. Tap a tile to hear it and
    show its buttons (full screen, change channel, remove); double-tap for full screen and back; **+** adds a channel
    from a picker with search and categories. Close returns to the player on the channel being heard.
  - **TV**: **▶** or **Menu** in the player opens it. The arrows move between tiles and the sound follows;
    **OK** fills the screen with a tile (and back); **hold OK** or **Menu** changes or removes its channel; **OK**
    on an empty tile adds one. **Back** leaves full screen, then multiview.
- Channels without a logo (or while it loads) get a tile with their initials in a colour derived from the name.
- **Settings**: Xtream Codes login, or an M3U playlist URL plus an optional XMLTV guide URL.
  A `get.php` playlist URL is recognised as an Xtream login, as in the other apps.
- **Fast start**: the channel list from the last launch shows at once while the fresh one downloads in the
  background (and replaces it only if it changed). With an Xtream login the live channels come from the account's
  API (`get_live_streams`), which is far smaller than its M3U: that one also lists every movie and episode. If the
  API doesn't answer, the M3U is used.
- **Player** (Media3 / ExoPlayer): HLS and the plain MPEG-TS streams Xtream panels send, so unlike Roku no `.m3u8`
  rewriting is needed. Reconnects up to 3 times if a stream drops.
- The guide is kept for the next 24 hours only (phones and TV sticks have far less memory than a PC).

## Layout

| Path | Contents |
|---|---|
| `core/` | Plain Kotlin/JVM library shared by both interfaces: `M3uParser`, `XmltvParser`, `EpgIndex`, `XtreamAccount`, `XtreamLibrary` / `XtreamParser`, `PlaylistLibrary`, `Vod` models, `ChannelCatalog`, `SourceLoader`, `Http`. Unit-tested on the JVM. |
| `app/src/main/java/app/floodedstream/MainActivity.kt` | Picks the TV or phone interface |
| `…/AppViewModel.kt` | State shared by both interfaces: channels, guide, favorites, recent channels, movies and series, details, resume points, what's playing |
| `…/data/` | Settings, favorites, recent channels and resume points (DataStore) |
| `…/ui/` | Shared: theme, glass pills / buttons / tab bar (`Glass.kt`), cards and guide rows (`Cards.kt`), components, settings form, player |
| `…/phone/` | Phone and tablet: shell and navigation, Home, Live TV, Guide, Movies / Series, Details, Search, live and VOD players |
| `…/tv/` | TV: tab bar, Home, Live TV, Guide, Movies / Series and details, live and VOD players |
| `app/src/test/…/ScreenshotTests.kt` | Renders every screen with sample data (Robolectric + Roborazzi) |
| `app/src/main/res/` | Launcher icons and TV banner, made from `branding/logo.png` |

## Build and run

You need Android Studio (or the Android SDK command-line tools with platform 36) and JDK 17 or later.

1. Open the `android` folder in Android Studio and let it sync. It creates `local.properties` with your SDK path.
2. Run the `app` configuration on a phone, or on an Android TV emulator (Device Manager → TV → 1080p).
   For a Fire TV or Android TV device: turn on developer options and ADB debugging, then `adb connect <device-ip>`.
3. From the command line: `./gradlew :app:assembleDebug` builds `app/build/outputs/apk/debug/app-debug.apk`.

To try it without a provider, run `python samples/mock-xtream.py --lan` on your PC and sign in with server
`http://<pc-ip>:8765`, username `demo`, password `demo` (on the Android emulator, `http://10.0.2.2:8765`).

Core tests, which need no Android SDK: `./gradlew :core:test`.

Screenshots of every screen, without a device: `./gradlew :app:testDebugUnitTest`, then look in
`app/build/outputs/roborazzi`. Copy them to `docs/screenshots` when the design changes.

## Release builds

The debug APK (Build → Build APK(s)) installs and works everywhere, but it is larger and slower (no R8) and is
signed with your PC's own debug key. A **release** build is smaller and faster, and is what the stores take. It is
signed with your own key, which stays on your PC:

1. **Make a key, once.** In Android Studio: Build → Generate Signed App Bundle or APK → APK → Next →
   **Create new…**. Save it somewhere outside the repository (e.g. `C:\Users\you\keys\floodedstream.jks`), with alias
   `floodedstream`, and choose passwords. Then cancel the wizard: the build does the signing from here on.
   Or from a terminal, with the `keytool` that comes with Android Studio (`…\Android Studio\jbr\bin\keytool.exe`):
   `keytool -genkeypair -keystore floodedstream.jks -alias floodedstream -keyalg RSA -keysize 2048 -validity 10000`
2. **Tell the build where it is**: create `android/keystore.properties` (git ignores it, so it is never committed):
   ```properties
   storeFile=C:/Users/you/keys/floodedstream.jks
   storePassword=your store password
   keyAlias=floodedstream
   keyPassword=your key password
   ```
   Use forward slashes in the path.
3. **Build**: choose the `release` variant (View → Tool Windows → Build Variants), then Build → Build APK(s); or
   `./gradlew :app:assembleRelease`. The APK is `app/build/outputs/apk/release/app-release.apk`. For the Play Store,
   build an app bundle instead: `./gradlew :app:bundleRelease` (`app/build/outputs/bundle/release/app-release.aab`).

**Back up the key file and its passwords.** Every update must be signed with the same key: without it, devices
can't update the app (only uninstall and reinstall, losing favorites and settings), and a Play Store listing can't
be updated unless you use Play App Signing. Without `keystore.properties`, release builds come out unsigned
(`app-release-unsigned.apk`), which Android won't install.

### Releases on GitHub

`.github/workflows/android-build.yml` builds the APK on GitHub. Pushing a tag such as `v0.2.0` attaches a signed
`FloodedStream-android.apk` to that GitHub Release, next to the Windows zip. The same APK installs on phones, tablets,
Android TV and Fire TV. Branch builds put the APK under the run's *Artifacts*.

GitHub signs it with your key, which you give it once as four repository secrets: on GitHub, open the repository's
**Settings → Secrets and variables → Actions → New repository secret**, and add:

| Secret | Value |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | the `.jks` file as text: in PowerShell, `[Convert]::ToBase64String([IO.File]::ReadAllBytes("C:\Users\you\keys\floodedstream.jks")) \| Set-Clipboard`, then paste |
| `ANDROID_KEYSTORE_PASSWORD` | the store password |
| `ANDROID_KEY_ALIAS` | `floodedstream` |
| `ANDROID_KEY_PASSWORD` | the key password |

Use the same key as on your PC, so APKs from either place update each other. Without the secrets, branch builds make
a debug APK and tag builds stop with an error instead of publishing an unsigned app. Before each release, raise
`versionCode` and set `versionName` in `app/build.gradle.kts` to match the tag; Android won't install an APK whose
`versionCode` is lower than the installed one.

**Installing it:** on a phone, open the link, download the APK, and allow *Install unknown apps* for the browser
when asked. On Fire TV, install the *Downloader* app, turn on Settings → My Fire TV → Developer options → Install
unknown apps for Downloader (if Developer options is missing, open My Fire TV → About and click the device name
seven times), and type the APK link into Downloader.

## Before publishing

- **Application id**: `app.floodedstream` is a placeholder. Change `applicationId` in `app/build.gradle.kts` to one
  based on a domain you own *before the first upload*; it can't change afterwards.
- **Signing**: release builds are signed with your key (see Release builds above). Enrol in Play App Signing, so
  Google keeps the key that signs what users download and yours is only the upload key, which can be reset if lost.
- **Play Store**: one listing, with the Android TV form factor turned on (needs TV screenshots and the banner).
  Google reviews TV apps by hand and checks D-pad navigation. IPTV players get extra scrutiny: describe it as a player
  that comes with no content, as the setup screen already says. Amazon's Appstore takes the same APK for Fire TV.
- **Credentials** are stored in the app's private DataStore, not yet encrypted (see the TODO in `Settings.kt`).

## Next steps

1. Try it on a phone and a TV (focus order and restoring focus on the TV are the
   likely rough edges).
2. Encrypt credentials with an Android Keystore key.
3. Local playlist files through the system file picker (`SourceLoader` already accepts `content://` URIs).
4. Picture-in-picture on phones; "Watch next" channel row on the Google TV home screen.
5. DVR: possible with a foreground service and exact alarms, but less dependable than on Windows because Android
   limits background work, so it comes last.
