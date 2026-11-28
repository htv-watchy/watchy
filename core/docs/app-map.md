# watchy-app app map

The one map of this codebase. Agents read the section their work order names instead of exploring. app-bridge keeps it current; anyone who adds a file, key or rule adds one line here.

Flutter app for macOS, Windows and Linux today; iOS and Android next. The project is in **`mac/`** (package `watchy_mac`). Shared: `public/` art (symlinked as `mac/assets/public`), `tests/fixtures/{playlist.m3u,guide.xml}` (secret `TESTSECRET`).

## Toolchain
- pubspec sdk `>=3.5.0 <4.0.0`; lock pins dart ≥3.13, flutter ≥3.44. `flutter` may not be on PATH: use `~/fvm/versions/stable/bin/flutter` (3.50.1 stable). CI: subosito/flutter-action stable.
- Deps: http 1.6.0, shared_preferences 2.5.6, flutter_svg 2.3.2, media_kit 1.2.6, media_kit_video 2.0.7, media_kit_libs_video 1.0.7 (libmpv + FFmpeg; already pulls ios/android libs). Dev: flutter_test, flutter_lints ^5.0.0.
- **None of:** window_manager, path_provider, url_launcher, a state library, a router, build_runner/freezed. Adding a dependency needs the user's approval.
- `analysis_options.yaml`: flutter_lints/flutter.yaml, excludes build/**, macos/**, linux/**, windows/**. `dart_test.yaml`: tag `golden` skipped by default (clock-dependent); goldens need `--run-skipped`.

## Files (flat `lib/`, no `lib/features/`, no `lib/theme/`)
| File | Owns |
| --- | --- |
| `lib/main.dart` | `main()`: `MediaKit.ensureInitialized()`, `Api(SharedPreferences)`. `WatchyApp` (StatefulWidget) swaps SetupScreen ↔ Shell (sign-out callback carries an error). `Shell`: Home/Guide tabs (int), header (wordmark, tabs, update button, error text, clock, refresh, settings, sign out), timers (reload 2 min, repaint 30 s, update check 6 h), `_play()` pushes PlayerScreen with a fade PageRouteBuilder |
| `lib/api.dart` | `Api` (auth, prefs, `_get`, `channels()`, `guide()`), `ApiException`/`AuthException`, `parseM3U`, `parseXmltv`, `parseXmltvTime` (regex, no xml package) |
| `lib/models.dart` | Channel, Programme (c/s/e/t/d/soon), Game, Role + `feedRole()`, `buildGames()` (group by game, live first, home before away) |
| `lib/streams.dart` | `StreamFormat` (auto/fmp4/ts), `preferredFormat(os)`, `streamUrl()` (fMP4 inserts `/fmp4/` after `/{secret}/` only for `ch_[0-9a-f]+`), `channelKey()`, `Streams` (pref `streamFormat`, per-session memory of the working format) |
| `lib/player.dart` | `PlayerScreen`: full-window media_kit Player + `Video(NoVideoControls)`. OSD auto-hide, retry backoff [0,1,2,4,5] s in a 60 s window, failure classification by HTTP-probing the manifest (401/403 re-auth, 404/5xx format fallback once), same-game provider chips. On iOS/Android (`touchPlatform()`) it draws `PhonePlayerControls` (`player_controls.dart`, Figma `21:500`): tap toggles controls, ±10 s, scrubber + live edge (`atLiveEdge`, `seekTarget`), feed chips with Home/Away feed, Stream format sheet; phones lock landscape and go immersive while it is open |
| `lib/home.dart` | `HomeView`: desktop ListView of `_GameRow` (320×180 MatchupArt + `_FeedChip` per feed); phone/tablet `TouchHome` (hero carousel, Live now / Up next / favourite-team rails of `RailCard`, See all sheet) |
| `lib/game_sheet.dart` | `showGameSheet` / `GameSheet` / `BroadcastRow` (phone bottom sheet, tablet dialog); `gameName`, `whenLabel`, `gameProgress`, `feedLabel` |
| `lib/guide.dart` | `GuideView`: grid of 30-min slots ×6, 280 px label column, now-line, `_Detail` header updated on focus/hover |
| `lib/setup.dart` | `SetupScreen`: sign-in card |
| `lib/approve.dart` | `ApproveScreen` (phones, Figma `38:1610`): approve or deny a TV sign-in from a scanned `key.zuxi.me/link?code=…` (`Api.lookupDevice`/`approveDevice`, Bearer device token); pops `'signout'` on 401. `WatchyApp` feeds it from `app_links` (iOS/Android only) and holds a code until sign-in finishes |
| `lib/settings.dart` | `Appearance` enum + `AppearanceSetting` (pref `appearance`) + `appearance` ValueNotifier; `showSettings()` dialog: Appearance theme and Playback stream-format SegmentedButtons |
| `lib/updater.dart` | `appVersion`, `Update`, `isNewer()`, `Updater.check()`, `installUpdate()`, per-platform `_apply()` (dart:io Process, then `exit(0)`) |
| `lib/ui.dart` | Palette **`WatchyColors`** (`context.c`), `AlwaysDark`, `titleFont`, `watchyTheme()`, `fmtTime()` (12 h); widgets `Wordmark`, `LiveBadge`, `assetImage()`, `ProviderAvatar`, `MatchupArt`, `Pressable` (FocusableActionDetector + ActivateIntent, hover/focus lift and outline, ensureVisible) |
| `lib/icons.dart` | `Ph`: Phosphor Regular `IconData` per concept (home, guide, settings, play, pause, back, retry, update, …), font `assets/fonts/Phosphor-Regular.ttf`. phosphor_flutter 2.1.0 doesn't compile on Flutter 3.50 (`IconData` is final), so the font is vendored |
| `lib/assets.dart` | NHL team set, `teamLogo`/`matchupImage` paths, `providerLogo()` regex table → `assets/public/providers/*.webp\|svg` |
| `test/streams_test.dart` | URL rewrite, channelKey, platform table, `Streams.choose` with `SharedPreferences.setMockInitialValues` |
| `test/theme_test.dart` | Palette spot values, `watchyTheme` per brightness, Appearance pref round-trip, System/Light/Dark resolution, `AlwaysDark`, LiveBadge on-colours |
| `test/type_test.dart` | Type role sizes (Desktop, Phone), families/weights/tracking, `forWidth`, `context.type` |
| `test/screens_test.dart` | Parser assertions on fixtures (9 channels, 18 programmes, 9 soon) + goldens home/guide, Dark and Light, at 2880×1800 dpr 2 → `test/goldens/{home,guide}{,_light}.png` |

## Patterns
- State: StatefulWidget + `setState` everywhere; one `ValueNotifier` for update progress. No Provider/Riverpod/Bloc, no DI: `Api` is passed down by constructor.
- Navigation: `Navigator.push` for the player only; Home/Guide is an int tab in Shell; dialogs via `showDialog`.
- Keyboard: player Esc/Backspace back, Up/PgUp and Down/PgDn change stream, Space pause, Enter retry/OSD (`Focus.onKeyEvent`). Elsewhere `Pressable` with autofocus on the first item (TV-style arrow nav). Mouse hover drives OSD and cursor hiding.
- Theme (task A3): Ice palette `WatchyColors` ThemeExtension in `ui.dart` (`WatchyColors.dark` / `.light` from `watchy/tokens/watchy.tokens.json`), read with `context.c.<role>` (bg, surface, surfaceHi, stroke, strokeStrong, text, dim, faint, accent, accentDim, onAccent, live, onLive, soon, onSoon, error, focus, scrim). `watchyTheme(brightness, type)`; `MaterialApp` gets light `theme`, dark `darkTheme` and `themeMode` from `appearance` (ValueNotifier in `settings.dart`, pref `appearance`: system/light/dark, default system). `AlwaysDark` pins Dark for the player and anything over video or artwork (MatchupArt, Home art tile). No static colour class: never hardcode palette colours. Fonts (task A2): PT Sans default `bodyFont` (400/700), Barlow Condensed SemiBold `titleFont` (600) for titles and matchups, Anxler wordmark (`mac/assets/fonts`; OFL/MIT texts in `docs/fonts/`). Text uses type roles: `context.type.<role>` (`WatchyType` ThemeExtension in `ui.dart`: display, title1–3, matchup, matchupS, bodyL, body, bodyS, caption, labelL, label, labelS, labelXS, overline, badge, code), Desktop sizes at ≥600 px and Phone sizes below (set by `MaterialApp.builder` in `main.dart`). Icons: `Ph.<concept>` in `icons.dart` (Phosphor Regular font bundled as `Phosphor`; no Material icons). Sizes and the concept table: `watchy/docs/design/foundations/fonts-and-icons.md`.
- Style: terse long lines, type roles via `context.type` (no inline font sizes), Dart 3 records/patterns; relative imports inside `lib/`, `package:watchy_mac/` in tests.

## Data flow
- Auth: `Api.authUrl` = `String.fromEnvironment('AUTH_URL', default 'https://tv.zuxi.me/auth/key')`; POST `{username,password}` → `{secret, base?, error?}`; 401 → `AuthException`.
- SharedPreferences keys: username, password (plaintext), secret, base, streamFormat, appearance. `signedIn` = secret, base and password present. `refresh()` re-logs in on launch and on a bad key; `channels()` retries once after refresh.
- Fetch: GET `{base}/{secret}/playlist.m3u` and `guide.xml`, UTF-8, 20 s timeout. Guide is optional (failure keeps the previous guide). Names split on " · " into game and provider; "AWY @ HOM" gives teams.
- Updater: `UPDATE_REPO` (default htv-watchy/watchy-app) releases/latest vs `APP_VERSION` (default 0.0.0 = never update). Assets (`updateAssetMatcher`): `-setup.exe` (Windows), `.dmg` (macOS: bash script with hdiutil+ditto swaps the .app), `-x86_64.AppImage` (Linux, only if `$APPIMAGE` is set), and for package installs (`$WATCHY_PACKAGE` set by the `/usr/bin/watchy` wrapper) `-linux-amd64.deb` / `-linux-x86_64.rpm` / `-linux-x86_64.pkg.tar.zst`, installed by `packageInstallCommand` (pkexec + apt-get, dnf or pacman), then `/usr/bin/watchy` relaunches once the old process exits. These asset names are a release contract. Phones (`phoneUpdaterSupported()`, off with `--dart-define=STORE_BUILD=true`, set on the AAB): check on launch, ask once per launch (`askToUpdate`), keep the header update button. Android picks `-android.apk`, downloads it into `cache/updates/` and opens the system installer through MainActivity's `tech.fenna.watchy/update` channel (`REQUEST_INSTALL_PACKAGES`, FileProvider `${applicationId}.updates`); if "Install unknown apps" is off it opens that setting and retries on resume. iOS picks `-ios.ipa` but opens `itms-services://` with the Pages manifest (`UPDATE_IOS_MANIFEST`, default https://htv-watchy.github.io/watchy-app/manifest.plist) via url_launcher.

## Platforms and packaging
- `macos/`: stock runner, PRODUCT_NAME Watchy, bundle id `me.watchy.mac`, deployment target 13.5 (the passkeys plugin needs it), app-sandbox=false, network.client (Debug also server + jit).
- `ios/`, `android/`: see Mobile readiness.
- `windows/`: BINARY_NAME Watchy, 1280×720 "Watchy". `linux/`: binary `watchy`, APPLICATION_ID `me.watchy.watchy` (Wayland app_id / X11 WM_CLASS; the desktop entry `packaging/me.watchy.watchy.desktop`, icons and `me.watchy.watchy.metainfo.xml` carry the same name so docks match the window), single instance (a second launch presents the open window), 1280×800, min 400×560. Ice GTK header bar on GNOME and Wayland (WM title bar on other X11 WMs), painted by CSS in `my_application.cc`; `lib/linux_window.dart` `LinuxTitleBar` (in MaterialApp.builder) sends `setDark` on the `tech.fenna.watchy/window` channel when the appearance changes. Accels: Ctrl+Q / Ctrl+W quit, F11 full screen. Updater relaunch on Linux waits for the old pid (`linuxRelaunchArgs`) because of the single instance. Needs libmpv-dev, libsecret-1-dev.
- `build_dmg.sh <ver>`: build, sign inside-out (hardened runtime), notarize; env MACOS_CERT_P12_BASE64, MACOS_CERT_PASSWORD, APPLE_ID, APPLE_APP_PASSWORD, APPLE_TEAM_ID; without them ad-hoc signs → `dist/Watchy-<v>-macos.dmg`.
- `packaging/installer.iss`: Inno Setup, per-user, CloseApplications=force, relaunch after silent install. `packaging/build_appimage.sh`: linuxdeploy + appimagetool → AppImage + tar.gz; `watchy.desktop`. `packaging/build_linux_packages.sh` + `nfpm.yaml` (nfpm v2.49.0): .deb, .rpm and pacman .pkg.tar.zst from the AppImage's `build/AppDir` (app in `/opt/watchy`, bundled libs in `/opt/watchy/deps`, wrapper `/usr/bin/watchy` sets LD_LIBRARY_PATH and WATCHY_PACKAGE); CI job `linux-packages` installs each on Ubuntu 22.04/24.04, Fedora and Arch and fails on any `ldd` "not found". The macOS DMG is universal; CI fails if arm64 is missing.
- CI `.github/workflows/app.yml`: PRs build all three at 0.0.0; dispatch publishes v<ver>. Windows CI replaces the symlink with a copy of `public/` and runs no tests.

## Mobile readiness
`ios/` and `android/` exist (task A1): bundle id / applicationId / namespace `tech.fenna.watchy` (was `me.watchy.app` until A10; desktop ids unchanged), display name Watchy, iOS 15.0 (Podfile added by hand), Android minSdk 24 + INTERNET. `gradlew` and the wrapper jar are gitignored by the template; Flutter regenerates them. CI (`app.yml`) builds `android` (debug APK) and `ios` (unsigned debug) on PRs as artifacts only. Manual release runs with the phone secrets build a signed APK and an Ad Hoc/Enterprise IPA (`packaging/ios_signing.sh`: temp keychain, `ios/Flutter/Signing.xcconfig` included by `Release.xcconfig`, ExportOptions) and attach `Watchy-<v>-android.apk`, `Watchy-<v>-ios.ipa`, `manifest.plist`; `install-page` deploys the itms-services install page to GitHub Pages (`packaging/ios_ota.sh`). Android release signing reads `ANDROID_KEYSTORE_PATH` etc. from the environment, else debug key. Phone jobs never block the desktop release (A10, `docs/phone-signing.md`). Done: `updaterSupported()` gates the desktop updater (Process, exit) to macos/windows/linux, and `phoneUpdaterSupported()` turns on the phone path (Data flow → Updater); `preferredFormat()` → fMP4 on ios/android. Still to rework (tasks/mobile-tasks.md A2–A10): fixed widths (320 px cards, 280 px guide column, 460 px dialogs, 36 px paddings); desktop cursor handling; plaintext password in prefs; bundle ids differ per platform.

## Tests
Fixtures via `File('../tests/fixtures/…')`, so run from `mac/`. The guide fixture is time-shifted so 2026-10-23T02:00Z = now. Goldens load fonts (PT Sans, Barlow Condensed, Phosphor, Anxler) from `assets/fonts` and MaterialIcons from `$FLUTTER_ROOT` (default /opt/flutter). Phone player controls: `test/player_controls_test.dart`. No widget tests yet for the player route, setup, settings, updater or api networking.

## Parity twins (shared logic; see parity-checker)
| Logic | here | watchy-web | watchy-tv |
| --- | --- | --- | --- |
| M3U / XMLTV parse | `lib/api.dart` parseM3U, parseXmltv, parseXmltvTime | `src/lib/m3u.ts`, `xmltv.ts` | `android/…/Api.kt` · `tizen/js/app.js` |
| Games / feed order | `lib/models.dart` buildGames, feedRole | `src/lib/games.ts` | `Models.kt` · app.js buildGames, role |
| Matchup art, provider logos, teams | `lib/assets.dart` | `src/lib/matchup.ts`, `providers.ts`, `teams.ts` | `Assets.kt` · app.js matchupImg, RULES |
| Stream formats | `lib/streams.dart` | — | `Streams.kt` · app.js preferredFormat/chooseFormat/streamUrl |
Sibling checkouts live at `../watchy-web` and `../watchy-tv` (`~/Developer/htv-org/`).

## Hard rules
- Never build a stream key into the app. Logs never contain the secret: use `channelKey()` and replace URLs with `<url>`.
- Keep release asset names stable (updater contract).
