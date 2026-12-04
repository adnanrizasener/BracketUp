# Chess integration boundary (Phase 4)

`lib/data/chess_integration.dart` is an unregistered contract, not a chess engine.
The existing chess screens and teammate files are unchanged. Production screens
currently show no pairings/results for saved chess tournaments. Reference fixtures
are only used by the existing demo/test session. No sports fixture API accepts Chess.

## Inputs and outputs

The application supplies a saved tournament ID, stable player IDs, ordered prior
rounds and boards, explicit chess outcomes, engine-specific rule strings, and a
storage revision. The engine supplies the next round (numbered from 1, unique board
numbers from 1, white/black IDs or an explicit bye), and rankings with decimal points
and named tie-break values. Null outcome means unplayed, never a draw. A bye has
no black player and an explicit bye outcome. The engine owns bye eligibility,
Swiss pairing, colors, scoring, tie-breaks, round limits and final eligibility.

## Persistence adapter responsibilities for the integration phase

Implement ChessRoundStore with additive SQLite tables for rounds, boards and
outcomes. Use composite foreign keys to tournament/player IDs, unique tournament
round numbers and round board numbers. A player may appear once per round.
Validate all IDs belong to that tournament, boards contain distinct players, and
bye shape/outcome is consistent. Save an entire round transactionally, checking
expectedRevision to reject stale writes; retries must not duplicate rounds.
Reopen must reproduce inputs exactly, including null outcomes and byes. Preserve
all existing sports and legacy chess tournament rows. Sports match_results must
not encode chess points as goals or fabricated integer scores.

Reject saves for completed/archived tournaments. Reject upstream edits that would
invalidate later saved rounds; the engine must validate any permitted correction.
Do not recompute saved pairings on restart. Future presentation wiring should load
ChessRoundStore data into the existing screens, keep unavailable engine actions
disabled, and render only engine-provided pairings/rankings. Database and engine
errors must leave the prior round intact and show a retryable message.

No engine or store implementation is included in Phase 4. Chess persistence and
screen wiring can be added behind these contracts once teammate code is available.
