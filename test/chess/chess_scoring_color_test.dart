import 'package:bracketup/data/chess_integration.dart';
import 'package:bracketup/features/chess/domain/chess_color_service.dart';
import 'package:bracketup/features/chess/domain/chess_standings_service.dart';
import 'package:bracketup/features/chess/domain/swiss_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import 'chess_test_utils.dart';

const w = ChessOutcome.whiteWin;
const d = ChessOutcome.draw;
const b = ChessOutcome.blackWin;

ChessStanding row(List<ChessStanding> rows, int id) =>
    rows.singleWhere((r) => r.player.id == id);

void main() {
  group('scoring', () {
    test('win 1, draw ½, loss 0, bye 1 (not a win)', () {
      final input = chessInput(
        chessPlayers(5),
        rounds: [
          chessRound(1, [(1, 2, w), (3, 4, d)], bye: 5),
        ],
      );
      final rows = ChessStandingsService.calculate(input);
      expect(row(rows, 1).points, 1);
      expect(row(rows, 2).points, 0);
      expect(row(rows, 3).points, 0.5);
      expect(row(rows, 4).points, 0.5);
      expect(row(rows, 5).points, 1);
      expect(
        [row(rows, 1).wins, row(rows, 2).losses, row(rows, 3).draws],
        [1, 1, 1],
      );
      expect(row(rows, 5).wins, 0);
      expect(row(rows, 5).byes, 1);
      expect(formatChessPoints(0.5), '0.5');
      expect(formatChessPoints(2), '2.0');
      expect(formatChessPoints(0.75), '0.75');
    });

    test('unplayed games count nothing', () {
      final input = chessInput(
        chessPlayers(4),
        rounds: [
          chessRound(1, [(1, 2, null), (3, 4, b)]),
        ],
      );
      final rows = ChessStandingsService.calculate(input);
      expect(row(rows, 1).played, 0);
      expect(row(rows, 4).points, 1);
    });

    test('Buchholz and Sonneborn-Berger by hand', () {
      // R1: 1-2 1-0, 3-4 ½-½. R2: 1-3 ½-½, 4-2 1-0.
      // Points: 1=1.5, 2=0, 3=1, 4=1.5
      final input = chessInput(
        chessPlayers(4),
        rounds: [
          chessRound(1, [(1, 2, w), (3, 4, d)]),
          chessRound(2, [(1, 3, d), (4, 2, w)]),
        ],
      );
      final rows = ChessStandingsService.calculate(input);
      expect(
        [
          for (final id in [1, 2, 3, 4]) row(rows, id).points,
        ],
        [1.5, 0, 1, 1.5],
      );
      // Buchholz: sum of opponents' points.
      expect(row(rows, 1).buchholz, 1); // 2 (0) + 3 (1)
      expect(row(rows, 2).buchholz, 3); // 1 (1.5) + 4 (1.5)
      expect(row(rows, 3).buchholz, 3); // 4 (1.5) + 1 (1.5)
      expect(row(rows, 4).buchholz, 1); // 3 (1) + 2 (0)
      // Sonneborn-Berger: beaten opponents' points + half of drawn ones'.
      expect(row(rows, 1).sonnebornBerger, 0.5); // 0 + 1/2
      expect(row(rows, 2).sonnebornBerger, 0);
      expect(row(rows, 3).sonnebornBerger, 1.5); // 1.5/2 + 1.5/2
      expect(row(rows, 4).sonnebornBerger, 0.5); // 1/2 + 0
    });

    test('byes add nothing to Buchholz but count in opponents totals', () {
      // R1: 1-2 1-0, 3 bye. R2: 3-1 1-0, 2 bye.
      final input = chessInput(
        chessPlayers(3),
        rounds: [
          chessRound(1, [(1, 2, w)], bye: 3),
          chessRound(2, [(3, 1, w)], bye: 2),
        ],
      );
      final rows = ChessStandingsService.calculate(input);
      expect(row(rows, 3).points, 2);
      expect(row(rows, 3).buchholz, 1); // only opponent 1 (1 point)
      expect(row(rows, 1).buchholz, 3); // 2 (1, from bye) + 3 (2)
      expect(row(rows, 3).sonnebornBerger, 1);
      expect(row(rows, 1).sonnebornBerger, 1); // beat 2 who has 1 point
    });

    test('ties are broken by the selected tie-breaks, in order', () {
      // 1 and 4 both have 1.5 points; BH equal (1); SB equal (0.5).
      // 2 and 3: different points. Build a case where BH and SB disagree:
      // R1: 1-2 1-0, 3-4 1-0, 5-6 ½-½. R2: 1-3 0-1, 4-5 1-0, 2-6 1-0.
      // R3: 1-6 1-0, 2-4 0-1, 3-5 ½-½.
      final rounds = [
        chessRound(1, [(1, 2, w), (3, 4, w), (5, 6, d)]),
        chessRound(2, [(1, 3, b), (4, 5, w), (2, 6, w)]),
        chessRound(3, [(1, 6, w), (2, 4, b), (3, 5, d)]),
      ];
      List<int> order(List<ChessTieBreak> tieBreaks) => [
        for (final r in ChessStandingsService.calculate(
          chessInput(
            chessPlayers(6),
            rounds: rounds,
            settings: ChessSettings(rounds: 5, tieBreaks: tieBreaks),
          ),
        ))
          r.player.id,
      ];
      final rows = ChessStandingsService.calculate(
        chessInput(chessPlayers(6), rounds: rounds),
      );
      // Independent check of the sort for every selection.
      for (final option in ChessSettings.tieBreakOptions) {
        final ids = order(option);
        for (var i = 1; i < ids.length; i++) {
          final a = row(rows, ids[i - 1]);
          final c = row(rows, ids[i]);
          expect(a.pointsHalf, greaterThanOrEqualTo(c.pointsHalf));
          if (a.pointsHalf != c.pointsHalf) continue;
          for (final tieBreak in option) {
            final va = a.tieBreakValue(tieBreak);
            final vc = c.tieBreakValue(tieBreak);
            expect(va, greaterThanOrEqualTo(vc), reason: '$option $ids');
            if (va != vc) break;
          }
        }
      }
      // Here players 1, 3 and 4 share 2 points; BH and SB order them
      // differently, so the selected order matters.
      expect(row(rows, 1).points, 2);
      expect(row(rows, 3).points, 2.5);
      expect(row(rows, 4).points, 2);
      expect(
        order([ChessTieBreak.buchholz]).indexOf(1) <
            order([ChessTieBreak.buchholz]).indexOf(4),
        row(rows, 1).buchholzHalf > row(rows, 4).buchholzHalf,
      );
      expect(
        order([ChessTieBreak.sonnebornBerger]).indexOf(1) <
            order([ChessTieBreak.sonnebornBerger]).indexOf(4),
        row(rows, 1).sonnebornBergerQuarter >
            row(rows, 4).sonnebornBergerQuarter,
      );
    });

    test('identical inputs give identical, fully deterministic ranks', () {
      final input = chessInput(chessPlayers(6));
      final a = ChessStandingsService.calculate(input);
      final again = ChessStandingsService.calculate(input);
      expect(a.map((r) => r.player.id), again.map((r) => r.player.id));
      expect(a.map((r) => r.rank), [1, 2, 3, 4, 5, 6]);
      // No results: starting rank decides.
      expect(a.map((r) => r.startingRank), [1, 2, 3, 4, 5, 6]);
    });

    test('changing a result recalculates points and tie-breaks', () {
      final players = chessPlayers(4);
      final before = chessInput(
        players,
        rounds: [
          chessRound(1, [(1, 2, w), (3, 4, w)]),
        ],
      );
      final after = chessInput(
        players,
        rounds: [
          chessRound(1, [(1, 2, b), (3, 4, w)]),
        ],
      );
      final first = ChessStandingsService.calculate(before);
      final second = ChessStandingsService.calculate(after);
      expect(row(first, 1).points, 1);
      expect(row(second, 1).points, 0);
      expect(row(second, 2).points, 1);
      expect(row(second, 2).sonnebornBerger, 0);
      expect(first.first.player.id, isNot(second.first.player.id));
    });
  });

  group('colours', () {
    test('history skips byes and records order', () {
      final histories = ChessColorService.histories(
        [1, 2, 3],
        [
          chessRound(2, [(2, 1, d)], bye: 3),
          chessRound(1, [(1, 2, w)], bye: 3),
        ],
      );
      expect(histories[1]!.colors, [ChessColor.white, ChessColor.black]);
      expect(histories[2]!.colors, [ChessColor.black, ChessColor.white]);
      expect(histories[3]!.colors, isEmpty);
      expect(histories[3]!.whitePreference, 0);
    });

    test('preferences favour balance and avoid a third identical colour', () {
      final twoWhites = ChessColorHistory([ChessColor.white, ChessColor.white]);
      final mixed = ChessColorHistory([ChessColor.black, ChessColor.white]);
      final twoBlacks = ChessColorHistory([ChessColor.black, ChessColor.black]);
      expect(twoWhites.whitePreference, lessThan(0));
      expect(twoBlacks.whitePreference, greaterThan(0));
      expect(twoWhites.streak, 2);
      // A player with two whites gets black against a balanced player.
      expect(ChessColorService.higherGetsWhite(twoWhites, mixed, 1), isFalse);
      expect(ChessColorService.higherGetsWhite(twoBlacks, mixed, 2), isTrue);
      // Two players who both need black clash; opposite needs do not.
      expect(ChessColorService.penalty(twoWhites, twoWhites), greaterThan(0));
      expect(ChessColorService.penalty(twoWhites, twoBlacks), 0);
      // Without history the higher seed alternates by board.
      final none = ChessColorHistory();
      expect(ChessColorService.higherGetsWhite(none, none, 1), isTrue);
      expect(ChessColorService.higherGetsWhite(none, none, 2), isFalse);
    });

    test('generated tournaments stay balanced', () {
      for (final count in [8, 9, 16]) {
        final input = simulate(
          chessPlayers(count),
          rounds: 5,
          seed: count + 100,
        );
        final histories = ChessColorService.histories(
          input.playerIds,
          input.rounds,
        );
        var streaks = 0;
        var imbalance = 0;
        for (final history in histories.values) {
          // Colour is optimised after legality, so a forced exception is
          // possible, but never worse than one extra colour per 5 games.
          expect(history.balance.abs(), lessThanOrEqualTo(3));
          imbalance += history.balance.abs();
          for (var i = 2; i < history.colors.length; i++) {
            if (history.colors[i] == history.colors[i - 1] &&
                history.colors[i] == history.colors[i - 2]) {
              streaks++;
            }
          }
        }
        expect(imbalance / count, lessThanOrEqualTo(1.25), reason: '$count');
        // Colour balance is a preference, not a hard rule; it must stay rare.
        expect(streaks, lessThanOrEqualTo(count ~/ 4), reason: '$count');
        final byes = [for (final r in input.rounds) ?r.bye?.whitePlayerId];
        for (final id in byes) {
          expect(histories[id]!.colors.length, 5 - 1);
        }
      }
    });

    test('an absolute colour clash is avoided when an alternative exists', () {
      // After two rounds of draws: 1 and 2 had black twice, 3 and 4 white
      // twice. Pairing 1-2 is legal but both need white.
      final input = chessInput(
        chessPlayers(6),
        rounds: [
          chessRound(1, [(3, 1, d), (4, 2, d), (5, 6, d)]),
          chessRound(2, [(4, 1, d), (6, 2, d), (3, 5, d)]),
        ],
        settings: const ChessSettings(rounds: 5),
      );
      final round = simulateNext(input);
      expect(pairsOf([round]), isNot(contains((1, 2))));
      final whites = {for (final board in round.games) board.whitePlayerId};
      expect(whites, containsAll([1, 2]));
      expect(whites.intersection({3, 4}), isEmpty);
    });

    test('colour wishes never block an otherwise valid pairing', () {
      // Everyone had white twice in a row is impossible; build the closest
      // case: 4 players, 1 and 2 both strongly need black but may only play
      // each other. The engine still pairs them.
      final input = chessInput(
        chessPlayers(4),
        rounds: [
          chessRound(1, [(1, 3, d), (2, 4, d)]),
          chessRound(2, [(1, 4, d), (2, 3, d)]),
        ],
      );
      final histories = ChessColorService.histories(
        input.playerIds,
        input.rounds,
      );
      expect(histories[1]!.streak, 2);
      expect(histories[2]!.streak, 2);
      final round = simulateNext(input);
      expect(pairsOf([round]), {(1, 2), (3, 4)});
    });
  });
}

ChessRoundData simulateNext(ChessTournamentInput input) {
  final result = const SwissEngine().generateNextRound(input);
  expect(result.success, isTrue, reason: '${result.failure}');
  return result.round!;
}
