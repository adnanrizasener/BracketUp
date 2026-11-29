# Phase 4 fixtures and rounds

## Supported workflows

League and Round Robin use a single round-robin cycle. The deterministic circle
method pairs each team once with every other team, with a rest/bye per round for
odd team counts. Knockout first rounds assign roster-order byes to reach the next
power-of-two bracket; Advance Round persists the next round only after all current
results are complete. There are exactly N-1 played matches in a finished N-team
knockout. Draws cannot advance. The final's winner, including all members of a 2v2
team, is displayed in Final Results after finishing.

Season Tracker and Free Play retain their manual match workflow, scoring and
optional statistics; they do not need automatic fixtures. Existing manual League,
Round Robin and Knockout histories retain their previous workflow and are not
reinterpreted as brackets. To generate fixtures, use a new tournament before any
matches are recorded, open Matches, then Generate Fixtures.

Roster order is stable player-ID order. For 2v2, consecutive roster players form
fixed teams for the schedule, confirmed before generation. A partial team blocks
generation; participants must form at least two complete teams. Renames keep IDs
and are safe; additions/removals are locked once fixtures exist. League statistics
continue using the established per-player scoring model.

## Schema v3

The v2-to-v3 migration only ALTERs matches to add nullable round_number and
fixture_slot, plus is_bye (default 0). A unique index on tournament_id,
round_number,fixture_slot prevents duplicate fixture positions. Legacy rows keep
NULL round/slot and every player, match, result and tournament ID is retained.
Versions 1 and 2 upgrade sequentially in sqflite's schema transaction. No database
reset or table rebuild occurs.

Rounds are represented by their persisted numbered match groups; slots order each
round. Existing composite foreign keys still link all assignments to players in
the same tournament. Fixture creation and progression each use one transaction.

To preserve the existing status constraint without rebuilding the matches table,
byes store status=scheduled and is_bye=1, and hydrate as status=bye. They have home
participants only and no match_results row. They never contribute played/wins or
points to standings. The is_bye flag is authoritative; completion checks use the
hydrated state. Normal fixtures store scheduled/completed as before. Unplayed
fixtures use an empty played_at sentinel: the screen displays round and status,
not an invented play date. Result entry assigns the real save timestamp.

## Integrity and limitations

Generation refuses any existing history, including completed/manual matches, and
never overwrites results. Generated assignments cannot be changed or deleted;
results remain editable until tournament completion. Once a knockout winner has
advanced, winner-changing edits are rejected even if the downstream round is only
scheduled. Score corrections retaining the winner remain permitted. Automatic
bracket rewind/reseeding is intentionally unsupported. A bracket cannot finish
before its final is played. Completed/archived tournaments reject every fixture
or result write. There is no automatic generation on load/restart.

There is no calendar scheduling, home-and-away return leg, team editor, or
third-place playoff. Chess contracts and integration responsibilities are documented
in chess-integration.md; no chess implementation or existing chess file changed.

## Emulator verification

1. Upgrade an installation containing v2 active and archived tournaments without
   clearing app data. Confirm rosters, scores, IDs/history and standings survive.
2. Create Football Round Robin 1v1 with four players. Open Matches, Generate
   Fixtures, confirm: three rounds/six scheduled matches. Retry/relaunch and verify
   no duplicates. Record a result through Edit Result, check standings, edit it,
   restart and verify scores and round positions.
3. Repeat with five players: five rounds, ten playable matches, five byes. Byes
   offer no Edit/Delete and award no points. Finish only after all playable matches.
4. Create 2v2 Round Robin with six players: confirm roster-order teams and three
   rounds (one bye per team). Five players must block generation with an explanation.
5. Create a five-player Knockout: three byes and one first-round match. Advance
   before recording a result must explain why it is blocked. Record the match,
   advance, restart, record both semifinals, advance and complete the final.
6. After advancing, attempt to change an earlier winner: reject and preserve the
   later round. Correct the earlier score without changing its winner: accept.
   Try a drawn result: reject. Try finishing before the final: reject.
7. Finish the bracket and restart: it appears only in Archive, shows the final's
   winner, retains all rounds and offers no result modification controls.
8. Check winner-only Custom Game Knockout and even-count brackets. Check Free Play
   and Season Tracker still allow manual add/edit/delete with existing scoring.
9. Check a legacy manually scored league: manual edits work and generation is not
   offered. Verify both themes and Android back navigation on small screens.
10. Open a saved Chess tournament: no new generated pairings or results; the
    existing screens remain available with an engine-unavailable explanation.
