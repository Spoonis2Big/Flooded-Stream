# Flooded Stream for Android (phones, tablets and TVs)

One app for **Android phones and tablets, Android TV / Google TV and Fire TV**. It is a single APK / app bundle
with a single Play Store listing: at start-up it checks whether it is running on a TV and shows the TV interface
(D-pad focus, 10-foot layout) or the phone interface (touch). The manifest makes it installable on both: neither a
touchscreen nor the TV feature is required, and it has a `LEANBACK_LAUNCHER` entry and banner for the TV home screen.

**Status: builds, not yet tried on a device.** The screens have been checked as rendered screenshots. The shared core (playlist, guide and Xtream parsing) is ported from
`src/FadedStreamz.Core` and passes its unit tests; the app builds in debug and release and passes Android lint.
It has not been run on a phone, TV or emulator yet.

## What it does so far

| Phone | Tablet | TV |
|---|---|---|
| <img src="docs/screenshots/phone_home.png" width="220"> | <img src="docs/screenshots/tablet_home.png" width="360"> | <img src="docs/screenshots/tv_live.png" width="360"> |

The design follows the native iOS look: true black, layered grey cards, large bold titles, inset rounded groups,
one blue accent. Screenshots of every screen are in `docs/screenshots`.

- **Phone**: a tab bar with **Home** (continue watching, favorites row, categories), **Live TV** (large title,
  category pills that stay at the top, channels as a rounded group with logo, what's on, time and progress),
  **Search** (channels and programmes) and **Settings** (a grouped form). The player is full-screen landscape;
  tap for controls (close, favorite, previous / play-pause / next channel, programme progress), which fade after 4 s.
- **Tablet** (720 dp and wider): a sidebar with Home, the categories and Settings beside the content, like a split view.
- **TV**: categories in a sidebar, a large panel describing the focused channel (programme, time, description,
  up next), and rows that turn white and grow slightly when focused. In the player **▲ ▼** or the channel keys change
  channel, **OK** shows the info banner, play / pause works, **Back** returns to the list. **Long-press OK** on a
  channel adds a favorite.
- Channels without a logo (or while it loads) get a tile with their initials in a colour derived from the name.
- **Settings**: Xtream Codes login, or an M3U playlist URL plus an optional XMLTV guide URL.
  A `get.php` playlist URL is recognised as an Xtream login, as in the other apps.
- **Player** (Media3 / ExoPlayer): HLS and the plain MPEG-TS streams Xtream panels send, so unlike Roku no `.m3u8`
  rewriting is needed. Reconnects up to 3 times if a stream drops.
- The guide is kept for the next 24 hours only (phones and TV sticks have far less memory than a PC).

## Layout

| Path | Contents |
|---|---|
| `core/` | Plain Kotlin/JVM library shared by both interfaces: `M3uParser`, `XmltvParser`, `EpgIndex`, `XtreamAccount`, `XtreamLibrary` / `XtreamParser`, `PlaylistLibrary`, `Vod` models, `ChannelCatalog`, `SourceLoader`, `Http`. Unit-tested on the JVM. |
| `app/src/main/java/app/floodedstream/MainActivity.kt` | Picks the TV or phone interface |
| `…/AppViewModel.kt` | State shared by both interfaces: loading, categories, search, favorites, what's playing |
| `…/data/Settings.kt` | Settings and favorites (DataStore) |
| `…/ui/` | Shared: theme (colours, type scale), components (logo tiles, pills, grouped rows, search field), settings form, player |
| `…/phone/` | Phone and tablet: tab bar shell, Home, Live TV, Search, tablet split view, player |
| `…/tv/` | TV: sidebar, focused-channel panel, channel rows, player with info banner |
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

## Before publishing

- **Application id**: `app.floodedstream` is a placeholder. Change `applicationId` in `app/build.gradle.kts` to one
  based on a domain you own *before the first upload*; it can't change afterwards.
- **Signing**: create an upload key and a `signingConfig` for release builds; enrol in Play App Signing.
- **Play Store**: one listing, with the Android TV form factor turned on (needs TV screenshots and the banner).
  Google reviews TV apps by hand and checks D-pad navigation. IPTV players get extra scrutiny: describe it as a player
  that comes with no content, as the setup screen already says. Amazon's Appstore takes the same APK for Fire TV.
- **Credentials** are stored in the app's private DataStore, not yet encrypted (see the TODO in `Settings.kt`).

## Next steps

1. Try it on a phone and a TV (focus order and restoring focus on the TV are the
   likely rough edges).
2. TV guide grid (`GuideLayout` in the Windows app has the layout maths to port).
3. Movies and Series screens: the core already loads them (`AppViewModel.vodLibrary`); resume points.
4. Encrypt credentials with an Android Keystore key.
5. Local playlist files through the system file picker (`SourceLoader` already accepts `content://` URIs).
6. Picture-in-picture on phones; "Watch next" channel row on the Google TV home screen.
7. DVR: possible with a foreground service and exact alarms, but less dependable than on Windows because Android
   limits background work, so it comes last.
