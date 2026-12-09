# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Commands

```sh
flutter pub get
flutter analyze                                  # lints: package:flutter_lints
dart format lib test
flutter test                                     # full suite
flutter test test/standings_test.dart            # one file
flutter test --plain-name "Season Tracker"       # tests whose name matches
flutter test --dart-define=RENDER_PREVIEWS=true test/widget_test.dart  # writes preview PNGs to the system temp dir
flutter run
flutter run -d chrome --web-port 8080           # web; keep the port fixed, IndexedDB data is per origin
flutter build web
dart run sqflite_common_ffi_web:setup            # re-run after upgrading sqflite_common_ffi_web (writes web/sqlite3.wasm, web/sqflite_sw.js)
```

## Architecture

BracketUp is an offline Flutter app (Android-first, also built for web) for tracking friendly competitions. No network services; on web all data stays in the browser.

- **Data layer (`lib/data/`)**
  - `tournament_database.dart` — single sqflite connection to `bracketup.db`. Schema is versioned (`schemaVersion = 4`) with additive migrations `_createVersion2` / `_createVersion3` / `_createVersion4` (chess tables); `onCreate` runs every version step in order. Foreign keys are enabled in `onConfigure`.
  - `database_factory.dart` — conditional export picks the factory at compile time: sqflite on Android, `sqflite_common_ffi_web` (SQLite wasm in IndexedDB) on web. Keep `lib/` free of `dart:io`.
  - `tournament_backup.dart` — JSON backup (Settings → Export/Import): raw rows of every table per tournament, column whitelist in `_tables`, ids remapped on import. `TournamentRepository.importBackup` runs in one transaction and re-reads each imported tournament (plus chess history validation), so a bad file changes nothing. Duplicates (same name ignoring case/spaces, game, format) follow the user's choice: skip, keep both, replace. **When a migration adds a column or table, add it to `_tables`** or it is silently left out of backups. File dialogs go through `features/settings/backup_files.dart` (`file_picker`; web download, Android SAF).
  - `tournament_repository.dart` — all reads/writes; multi-row operations run in transactions and hydrate `CompetitionPreview` aggregates (`tournament.dart`).
  - `standings.dart` — standings are **computed** from completed match results on every rebuild, never stored. Ranking rules differ per format (Season Tracker: 10-match eligibility, then PPM → score diff/match → win rate; League/Round Robin: points then explicit fallbacks; Free Play: win %).
  - `fixture_schedule.dart` — pure, deterministic fixture generation: roster (player-ID) order forms teams, circle method for League/Round Robin, roster-order byes for Knockout.
  - `chess_integration.dart` — shared chess contract; the Swiss engine, stores and screens live in `features/chess/` (see `docs/chess-integration.md`).
- **Session (`features/competition/presentation/preview_session.dart`)** — `PreviewSession` is a `ChangeNotifier` that owns loaded competitions and wraps the repository. Screens listen to it; state changes only after the repository write succeeds. `PreviewSession.demo()` provides in-memory reference data (no repository) used by widget tests.
- **UI** — `features/*` screens built on shared widgets in `shared/widgets/` (`AppScaffold`, `AppTable`, `ChoiceCard`, `InfoPanel`, …). `CompetitionScreen` has four tabs (Overview, Matches, Standings/Stats, Players) and a Final Results view.
- **Theme** — `ThemeController` persists the mode via `shared_preferences`; with no preferences instance it is in-memory only (as in most tests).

Tests use `sqflite_common_ffi` (`sqfliteFfiInit()` + `databaseFactoryFfi`) to run the real schema on the host. `docs/` describes persistence (v2), fixtures/schema v3 and the chess boundary in detail — read the relevant doc before changing those areas.

## Rules

- Run `flutter test` after every change; the work is not done until all tests pass.
- Fixtures must stay deterministic: the same player list must always produce the same fixtures (no shuffling, randomness or clock-dependent ordering).
- Do not modify the existing database schema or migrations. If a schema change is needed, add a new migration (v5) and bump `schemaVersion`.
