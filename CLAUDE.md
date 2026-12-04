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
```

## Architecture

BracketUp is an offline Flutter app (Android-first) for tracking friendly competitions. No network services.

- **Data layer (`lib/data/`)**
  - `tournament_database.dart` — single sqflite connection to `bracketup.db`. Schema is versioned (`schemaVersion = 3`) with additive migrations `_createVersion2` / `_createVersion3`; `onCreate` runs every version step in order. Foreign keys are enabled in `onConfigure`.
  - `tournament_repository.dart` — all reads/writes; multi-row operations run in transactions and hydrate `CompetitionPreview` aggregates (`tournament.dart`).
  - `standings.dart` — standings are **computed** from completed match results on every rebuild, never stored. Ranking rules differ per format (Season Tracker: 10-match eligibility, then PPM → score diff/match → win rate; League/Round Robin: points then explicit fallbacks; Free Play: win %).
  - `fixture_schedule.dart` — pure, deterministic fixture generation: roster (player-ID) order forms teams, circle method for League/Round Robin, roster-order byes for Knockout.
  - `chess_integration.dart` — contract only; no chess engine or store exists.
- **Session (`features/competition/presentation/preview_session.dart`)** — `PreviewSession` is a `ChangeNotifier` that owns loaded competitions and wraps the repository. Screens listen to it; state changes only after the repository write succeeds. `PreviewSession.demo()` provides in-memory reference data (no repository) used by widget tests.
- **UI** — `features/*` screens built on shared widgets in `shared/widgets/` (`AppScaffold`, `AppTable`, `ChoiceCard`, `InfoPanel`, …). `CompetitionScreen` has four tabs (Overview, Matches, Standings/Stats, Players) and a Final Results view.
- **Theme** — `ThemeController` persists the mode via `shared_preferences`; with no preferences instance it is in-memory only (as in most tests).

Tests use `sqflite_common_ffi` (`sqfliteFfiInit()` + `databaseFactoryFfi`) to run the real schema on the host. `docs/` describes persistence (v2), fixtures/schema v3 and the chess boundary in detail — read the relevant doc before changing those areas.

## Rules

- Run `flutter test` after every change; the work is not done until all tests pass.
- Fixtures must stay deterministic: the same player list must always produce the same fixtures (no shuffling, randomness or clock-dependent ordering).
- Do not modify the existing database schema or migrations. If a schema change is needed, add a new migration (v4) and bump `schemaVersion`.
