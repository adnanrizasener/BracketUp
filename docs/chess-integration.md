# Chess module (Simplified Swiss)

Chess tournaments use a Simplified Swiss system: 2-32 players, offline, stored
in the app's SQLite database. Layers follow the architecture guide:
UI -> `ChessController` (application service) -> `SwissEngine` and pure
services -> `ChessRoundStore` (SQLite) . Engines never touch SQLite or Flutter.

| File | Responsibility |
| --- | --- |
| `lib/data/chess_integration.dart` | Shared contract: players, boards, rounds, outcomes, `ChessRoundStore` |
| `lib/features/chess/domain/chess_settings.dart` | Rounds, pairing mode, tie-break order, draw seed, validation |
| `lib/features/chess/domain/swiss_engine.dart` | Bye choice, score groups, backtracking, error codes |
| `lib/features/chess/domain/chess_color_service.dart` | Colour history, preferences, colour assignment |
| `lib/features/chess/domain/chess_elo_service.dart` | Starting order (Elo or seeded draw) |
| `lib/features/chess/domain/chess_standings_service.dart` | Points, W/D/L, byes, ranking |
| `lib/features/chess/domain/chess_tiebreak_service.dart` | Buchholz, Sonneborn-Berger |
| `lib/features/chess/domain/chess_round_validation.dart` | Structural rules shared by engine and stores |
| `lib/features/chess/data/sqlite_chess_store.dart` | SQLite store (transactions, `expectedRevision`) |
| `lib/features/chess/data/memory_chess_store.dart` | Same rules in memory (reference/demo session, tests) |
| `lib/features/chess/application/chess_controller.dart` | Generate round, save results/settings/Elo, derived state |
| `lib/features/chess/presentation/chess_*_screen.dart` | Overview, Pairings, Round Details, Standings, Settings, Players, Final Results |

## Settings

* Rounds: 1 to the maximum without repeat games (N-1 for even N, N for odd
  N). "Recommended" = ceil(log2 N). Rounds can be raised or lowered later, but
  never below the rounds already generated.
* Round 1 pairing: Elo seeding or random draw. The draw uses a stored seed, so
  the order is reproducible after a restart. Locked after round 1.
* Tie-breaks: Buchholz -> Sonneborn-Berger, Sonneborn-Berger -> Buchholz,
  only one of them, or none. May change at any time (standings recalculate).
* Elo: optional, whole number 100-3500, seeding only. No rating updates in
  v1.0. Editable until round 1 is generated.

## Starting order (Elo)

Elo mode: rated players by Elo (highest first); equal ratings keep their drawn
order; unrated players follow all rated players, in drawn order. Random mode:
the seeded draw only; Elo is ignored. The architecture guide does not define a
rule for unrated players; this is the documented choice.

## Swiss pairing

1. Validate players (2-32), history (no duplicate player in a round, every
   player paired or on bye, no rematch, at most one bye), settings and the
   round limit. The previous round must be complete. Failures return a
   `ChessPairingError` code and a message for the organiser.
2. Rank players by points, then starting rank.
3. Odd field: bye candidates are ordered by fewest byes, lowest points, lowest
   rank. The first candidate for which the rest can be paired gets the bye.
   A second bye is only given when no player without a bye works; a note
   explains why.
4. Depth-first backtracking pairs the highest-ranked unpaired player first.
   Candidate order: smallest score difference (an "absolute" colour clash
   counts as half a point), smallest colour clash, the opposite half of the
   score group, the fold partner (position + half the group), rank. Players
   float to other score groups when needed. Rematches are never generated.
5. One-round lookahead: while more rounds follow, a pairing that would leave
   the next round impossible to pair is avoided when another exists.
6. Failed sub-sets are memoised (bitmask) and the search has node budgets
   (200 000 plain, 120 000 lookahead per round), so it cannot hang. 32 players
   pair to the 31-round limit in tens of milliseconds in the test suite.
7. Boards: most points first; the bye is the last board number.

A late round can still be impossible to pair without a repeat (a known Swiss
limit). The engine then returns `noValidPairing` and nothing is saved.

## Colours

The colour history is the white/black columns of saved boards; byes are not
part of it. Preference = -2 x (whites - blacks), +/-1 for the last colour,
+/-2 after two identical colours in a row. On a board the player with the
stronger white preference gets white; ties go to whoever had black last, then
the higher-ranked player gets white on odd boards. Colour is only an
optimisation and never blocks an otherwise valid pairing.

## Scoring and tie-breaks

Win 1, draw 1/2, loss 0, bye 1 (stored as 2 half points; not a win, not a
game played). Values are kept in half/quarter points so all comparisons are
exact.

* Buchholz: sum of the current points of every opponent actually played.
  Byes add nothing (no virtual opponent). Pending games add nothing.
* Sonneborn-Berger: opponent's points for a win, half of them for a draw.
  Byes add nothing.
* Opponent totals include their bye points.

These follow the common definitions and are not claimed to be equivalent to
the official FIDE calculation. Order: points, selected tie-breaks in order,
starting rank, player ID (always deterministic, no shared places). The
champion is rank 1 of the final standings.

## Storage (schema v4, additive)

`players.elo` (nullable), `chess_settings` (rounds, pairing_mode, tie_breaks,
draw_seed, revision), `chess_rounds` (unique tournament/number),
`chess_boards` (round, board, white_id, black_id, result; unique white/black
per round), `chess_byes` (one per round, awarded half points). Composite
foreign keys bind every player to the tournament; deleting a tournament
cascades. Existing chess tournaments receive default settings during the
migration; no other row is changed.

Every write runs in one transaction, re-validates the stored state and checks
`expectedRevision` (incremented by every chess write). A repeated or stale
request is rejected and the screen reloads, so a double tap cannot create a
duplicate round. Saved pairings are never recomputed on reopen. Completed
tournaments reject every write; finishing requires every generated game to
have a result. Results may be corrected while the tournament is active
(standings recalculate); a result of an earlier round cannot be cleared once
a later round exists. The roster is locked after round 1.
