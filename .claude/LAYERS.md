## Layers: watchy-app (Flutter, flat `core/lib/`, setState)

Map of every file: `core/docs/app-map.md` → Files. Read only the rows your work order touches. All commands run from `core/`; if `flutter` is not on PATH use `~/fvm/versions/stable/bin/flutter`.

| Role | Paths (`core/`) | Pattern | Check |
| --- | --- | --- | --- |
| component | `lib/ui.dart` (shared widgets, palette `C`, `titleFont`), private leaf widgets inside screen files (`_GameRow`, `_FeedChip`, `_Detail`) | `StatelessWidget` with a `const` constructor; data and callbacks as parameters; interactive items wrap `Pressable` | `dart format <files> && flutter analyze <files>` |
| logic | `lib/api.dart`, `lib/models.dart`, `lib/streams.dart`, `lib/assets.dart`, `lib/updater.dart` | Plain Dart classes and top-level pure functions; `Api` passed by constructor; exceptions `ApiException`/`AuthException` | `dart format <files> && flutter analyze <files>` |
| screen | `lib/home.dart`, `lib/guide.dart`, `lib/player.dart`, `lib/setup.dart`, `lib/settings.dart` | `StatefulWidget` + `setState`; maps data to `ui.dart` widgets; keyboard via `Focus.onKeyEvent` | `dart format <files> && flutter analyze <files>` |
| wiring | `lib/main.dart` (`WatchyApp`, `Shell`, timers, `_play()`), `pubspec.yaml` assets/fonts, dart-defines | Shell owns tabs and navigation; `Navigator.push` only for the player | `flutter analyze` |
| platform | `macos/`, `windows/`, `linux/`, `ios/`, `android/`, `build_dmg.sh`, `packaging/`, `../.github/workflows/app.yml` → owned by `platform-engineer` | Stock Flutter runners plus documented edits | `flutter analyze` and the platform build in the work order |

**Contract format:** Dart signatures.
```dart
class FeedChip extends StatelessWidget { const FeedChip({super.key, required this.feed, required this.onTap, this.selected = false}); }
String streamUrl(String url, StreamFormat f);
// Shell: _play(Game g, {int feed = 0}) → Navigator.push(PlayerScreen(...))
```
**Component rules:** colours only from `C`, fonts from the theme or `titleFont`; every control reachable by keyboard focus (`Pressable`) with a visible focus state; `Semantics` labels on icon-only controls; hit targets ≥ 44 px on desktop, ≥ 48 dp once mobile ships; layouts must not assume a fixed window width for new code (current fixed widths are listed in `core/docs/app-map.md` → Mobile readiness).
**Logic rules:** check `mounted` after every `await` in State classes; cancel timers and dispose players/controllers; `DateTime` UTC in data, local only for display; never log the secret (`channelKey()`, `<url>`); prefs keys stay compatible (`username`, `password`, `secret`, `base`, `streamFormat`); platform checks through one helper, not scattered `Platform.isX`.
**Wiring rules:** no logic in `build()`; new assets registered in `pubspec.yaml`; dart-defines (`AUTH_URL`, `UPDATE_REPO`, `APP_VERSION`) only read in one place each.
**Integration check (tester):** `cd app && flutter analyze && flutter test`.

### QA: watchy-app
- **Levels and paths:** unit `core/test/<lib-name>_test.dart` (pure logic, like `streams_test.dart`); widget tests `core/test/<screen>_test.dart` with `pumpWidget` and a fake `Api`; goldens in `screens_test.dart` tagged `golden` (design-critical screens only, `--run-skipped`).
- **Doubles:** hand-written fakes (no mocktail dependency yet; adding it is the user's call); `SharedPreferences.setMockInitialValues`; fixtures via `File('../tests/fixtures/…')` (run from `core/`).
- **Required case kinds:** api covers success, 401 → AuthException, timeout, malformed playlist; widgets cover every listed state, keyboard activation, and `meetsGuideline(labeledTapTargetGuideline)` / `textContrastGuideline`.
- **Commands:** narrow `flutter test test/<file>_test.dart --reporter expanded` · full `flutter test` · goldens `flutter test --run-skipped --update-goldens test/screens_test.dart` · static `flutter analyze` · per-test coverage: none.
- **Flakiness:** `pumpAndSettle` with infinite animations (OSD, spinners), real `DateTime.now()` (inject a clock), unawaited futures, media_kit in tests (never construct a real `Player` in widget tests).
