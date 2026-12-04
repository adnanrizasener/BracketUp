# Local tournament storage (Phase 2)

The Android app uses sqflite and the application database directory's `bracketup.db`.
There are no network services. `PreviewSession` owns the loaded tournament aggregates;
repository writes complete before the player/match lists are changed or navigation succeeds.
Standings are calculated from the loaded SQLite match results on each relevant rebuild.

## Schema version 2

- `tournaments`: original v1 columns and IDs, including game, format, team size, result mode,
  optional statistics, win/draw/loss points and completed flag.
- `players`: autoincrement ID, tournament ID, display name and normalized unique name key.
- `matches`: autoincrement ID, tournament ID, `scheduled`/`completed` status, UTC ISO date,
  optional home and away clubs. History sorts by date descending, then ID descending.
- `match_participants`: match ID, tournament ID, player ID, side (0 home / 1 away), and position.
  Composite foreign keys require both the match and player to belong to that tournament.
  A player can appear only once in a match.
- `match_results`: one row per completed match, linked by match ID and tournament ID;
  either non-negative integer home/away scores or a winning side, never both.

Foreign keys are enabled in `onConfigure`, before migrations or normal operations.
Creation of tournaments with their initial players, match/result/participant saves and edits,
player operations and deletion use transactions. Referenced players cannot be removed;
removing a tournament explicitly removes its matches before cascading its remaining rows.
Repository errors preserve their underlying cause and screens retain input for retry.
The result screen guards both in-flight and already successful saves; setup also guards
repeated Next presses. Identical teams may legitimately play multiple matches.

## Migration from version 1

`onUpgrade` creates the four new tables and imports each original JSON participant name
into `players` once, in roster order. It neither deletes nor recreates `tournaments` and
preserves tournament IDs/settings. The old `tournaments.players` column remains as a
legacy snapshot; after migration, player rows are authoritative. Reads never re-import it.
New tournament creation still supplies the legacy column because it is NOT NULL.

sqflite runs the schema callback in a transaction. A failed migration rolls back both
schema changes and the version change; it does not reset or delete data. Malformed legacy
JSON or conflicting legacy names cause a load error instead of silently discarding data.
Version 1 never stored matches, so historical in-memory results cannot be recovered.

## Statistics and ranking

For each completed non-chess result, calculate played, wins/draws/losses, scores for/against,
score difference, and configured win/draw/loss points. Scheduled or incomplete results do
not count. Winner-only results award points but do not invent numeric scores. In temporary
2v2 teams every participant receives their team's full result, scores and league points.
No standings table or cached totals are stored. Editing/deleting a result changes the next
calculation; the session notifies the existing screens after a successful operation.

- **Season Tracker:** the existing configuration requires 10 completed matches for eligibility.
  Eligible players rank first by points per match, then score difference per match, then
  win rate. Fraction comparisons use unrounded values. The existing ineligible section
  lists players with fewer than 10 matches. A season champion requires an eligible player.
- **League / Round Robin:** total league points descending. No tie-breaks were previously
  defined, so the explicit fallback is score difference descending, scores for descending,
  case-insensitive name ascending, then stable player ID ascending.
- **Free Play:** optional statistics rank by win percentage descending, matching the existing
  Win % column, then name and ID. There is no mandatory champion.
- Remaining Season Tracker ties use name then stable ID. No head-to-head rule is introduced.
- The approved five-column standings table is preserved; all computed totals are available
  from `Standing`, and the existing player profile uses its played/win/draw/loss totals.

## UI scope and verification

The existing player action after creation is Add Player. There are no existing player rename,
post-creation removal or match delete controls, so those repository operations are available
without adding controls or redesigning screens. Removing a draft player before creation
still removes them from the roster that gets saved. Match editing uses stable match IDs.

The generic match repository rejects chess saves; chess rounds, pairing/tie-break logic and
reference chess screens are unchanged. Knockout result history is persisted, but bracket
progression and automatic knockout champions are outside this phase. Scheduled status is
supported in storage; the existing result-entry flow creates completed matches.

Tests use real SQLite through sqflite_common_ffi on the host. They cover v1 migration and
rollback, player/match/result reopen persistence, CRUD/isolation, validation, transaction
rollback, history ordering, ranking rules, editing/deletion, and SQLite-backed UI save/edit,
retry, repeated-press protection and reload. Existing theme/navigation/layout tests remain.
Android force-stop/emulator-restart testing for Phase 2 must also be performed on a device.
