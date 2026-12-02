import 'package:bracketup/data/chess_integration.dart';
import 'package:bracketup/features/chess/domain/chess_elo_service.dart';
import 'package:bracketup/features/chess/domain/chess_standings_service.dart';
import 'package:bracketup/features/chess/domain/swiss_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import 'chess_test_utils.dart';

const w = ChessOutcome.whiteWin;
const d = ChessOutcome.draw;
const b = ChessOutcome.blackWin;

void main() {
  const engine = SwissEngine();

  group('player counts', () {
    for (final count in [2, 4, 8, 16, 32]) {
      test('$count players: valid pairings, nobody unpaired, no bye', () {
        final rounds = ChessSettings.suggestedRounds(count);
        final input = simulate(
          chessPlayers(count),
          rounds: rounds,
          seed: count,
        );
        expect(input.rounds, hasLength(rounds));
        for (final round in input.rounds) {
          expect(round.bye, isNull);
          expect(round.games, hasLength(count ~/ 2));
          final ids = round.boards.expand((board) => board.playerIds).toList();
          expect(ids.toSet(), hasLength(count), reason: 'one game per player');
          expect(
            round.boards.map((board) => board.board),
            List.generate(count ~/ 2, (i) => i + 1),
          );
        }
        expect(pairsOf(input.rounds), hasLength(rounds * (count ~/ 2)));
      });
    }

    for (final count in [3, 5, 7, 9, 31]) {
      test('$count players: exactly one bye per round, never repeated', () {
        final rounds = ChessSettings.suggestedRounds(count);
        final input = simulate(
          chessPlayers(count),
          rounds: rounds,
          seed: count,
        );
        final byes = <int>[];
        for (final round in input.rounds) {
          expect(round.boards.where((board) => board.isBye), hasLength(1));
          expect(round.bye!.outcome, ChessOutcome.bye);
          expect(round.bye!.board, round.boards.length, reason: 'last board');
          byes.add(round.bye!.whitePlayerId);
        }
        expect(byes.toSet(), hasLength(byes.length));
        expect(pairsOf(input.rounds), hasLength(rounds * (count ~/ 2)));
      });
    }

    test(
      'long tournaments pair without repeats or stop with an explanation',
      () {
        final reached = <int, int>{};
        for (final count in [4, 6, 7, 8, 10, 11, 12, 16]) {
          var input = chessInput(
            chessPlayers(count),
            settings: ChessSettings(
              rounds: ChessSettings.maxRounds(count),
              drawSeed: count,
            ),
          );
          while (input.rounds.length < input.settings.rounds) {
            final result = engine.generateNextRound(input);
            if (!result.success) {
              expect(result.failure!.code, ChessPairingError.noValidPairing);
              expect(result.failure!.message, isNotEmpty);
              break;
            }
            input = chessInput(
              input.players,
              rounds: [
                ...input.rounds,
                withOutcomes(
                  result.round!,
                  (board) => board.board.isOdd ? w : d,
                ),
              ],
              settings: input.settings,
            );
          }
          reached[count] = input.rounds.length;
          expect(
            pairsOf(input.rounds),
            hasLength(input.rounds.length * (count ~/ 2)),
            reason: 'no rematch with $count players',
          );
          // The usual Swiss length (log2 N) is always reached.
          expect(
            input.rounds.length,
            greaterThanOrEqualTo(ChessSettings.suggestedRounds(count)),
          );
          final byes = [for (final r in input.rounds) ?r.bye?.whitePlayerId];
          expect(
            byes.toSet(),
            hasLength(byes.length),
            reason: '$count players',
          );
        }
        // ignore: avoid_print
        print('Rounds reached before no valid pairing remained: $reached');
      },
    );

    test('1 and 33 players are rejected', () {
      for (final count in [1, 33]) {
        final result = engine.generateNextRound(
          chessInput(
            chessPlayers(count),
            settings: const ChessSettings(rounds: 1),
          ),
        );
        expect(result.failure!.code, ChessPairingError.invalidPlayerCount);
        expect(result.failure!.message, contains('2-32'));
      }
    });
  });

  group('round rules', () {
    test('a new round needs every result of the previous round', () {
      final players = chessPlayers(4);
      final first = engine.generateNextRound(chessInput(players)).round!;
      final result = engine.generateNextRound(
        chessInput(players, rounds: [first]),
      );
      expect(result.failure!.code, ChessPairingError.previousRoundIncomplete);
      expect(result.failure!.message, contains('Round 1'));
    });

    test('the configured number of rounds cannot be exceeded', () {
      final input = simulate(
        chessPlayers(6),
        rounds: 2,
        settings: const ChessSettings(rounds: 2),
      );
      final result = engine.generateNextRound(input);
      expect(result.failure!.code, ChessPairingError.roundLimitReached);
    });

    test('completed tournaments and corrupt histories are rejected', () {
      final players = chessPlayers(4);
      expect(
        engine
            .generateNextRound(chessInput(players, finished: true))
            .failure!
            .code,
        ChessPairingError.tournamentFinished,
      );
      // Player 1 appears twice in one round.
      final corrupt = chessRound(1, [(1, 2, w), (1, 3, d)]);
      expect(
        engine
            .generateNextRound(chessInput(players, rounds: [corrupt]))
            .failure!
            .code,
        ChessPairingError.invalidHistory,
      );
    });

    test('rounds longer than the legal maximum are invalid settings', () {
      expect(const ChessSettings(rounds: 4).validate(4), isNotEmpty);
      expect(const ChessSettings(rounds: 3).validate(4), isEmpty);
      expect(const ChessSettings(rounds: 5).validate(5), isEmpty);
      expect(const ChessSettings(rounds: 0).validate(5), isNotEmpty);
      expect(const ChessSettings(rounds: 1).validate(33), isNotEmpty);
      expect(ChessSettings.maxRounds(2), 1);
      expect(ChessSettings.suggestedRounds(32), 5);
      expect(ChessSettings.suggestedRounds(5), 3);
    });
  });

  group('score groups and backtracking', () {
    test('round 2 pairs players with equal scores', () {
      final players = chessPlayers(
        8,
        elo: [2400, 2300, 2200, 2100, 2000, 1900, 1800, 1700],
      );
      final settings = const ChessSettings(
        rounds: 3,
        pairingMode: ChessPairingMode.elo,
      );
      final first = engine
          .generateNextRound(chessInput(players, settings: settings))
          .round!;
      // Higher seed always wins: four players on 1 point, four on 0.
      final played = withOutcomes(
        first,
        (board) => board.whitePlayerId < board.blackPlayerId! ? w : b,
      );
      final input = chessInput(players, rounds: [played], settings: settings);
      final points = ChessStandingsService.pointsHalf(input.playerIds, [
        played,
      ]);
      final second = engine.generateNextRound(input).round!;
      for (final game in second.games) {
        expect(points[game.whitePlayerId], points[game.blackPlayerId!]);
      }
      // Top half meets bottom half of the 1-point group, with colour swaps
      // preferred: seed 1 (white in round 1) meets seed 4 (black).
      expect(second.games.first.playerIds.toSet(), {1, 4});
    });

    test('players float to another score group when needed', () {
      // 3 players with a bye: 1 won, 2 lost, 3 had the bye (1 point each for
      // 1 and 3). 1 and 3 have not met; 2 must float or receive the bye.
      final players = chessPlayers(3);
      final input = chessInput(
        players,
        rounds: [
          chessRound(1, [(1, 2, w)], bye: 3),
        ],
        settings: const ChessSettings(rounds: 3),
      );
      final round = engine.generateNextRound(input).round!;
      expect(round.bye!.whitePlayerId, isNot(3));
      expect(pairsOf([round]), isNot(contains((1, 2))));
    });

    test('backtracking leaves a dead end and finds the valid pairing', () {
      // Index 0 prefers 1, but then 2-3 is impossible: it must take 2.
      final result = matchPreferences([
        [1, 2],
        [3],
        <int>[],
        <int>[],
      ]);
      expect(result.pairs, [(0, 2), (1, 3)]);
      expect(result.nodes, greaterThan(2));
      expect(
        matchPreferences([
          [1],
          <int>[],
          [3],
          <int>[],
        ]).pairs,
        [(0, 1), (2, 3)],
      );
      expect(
        matchPreferences([
          [1],
          <int>[],
          <int>[],
          <int>[],
        ]).pairs,
        isNull,
      );
    });

    test('the search budget stops instead of hanging', () {
      final full = [
        for (var i = 0; i < 31; i++) [for (var j = i + 1; j < 31; j++) j],
        <int>[],
        <int>[],
      ];
      final result = matchPreferences(full..removeLast(), budget: 50);
      expect(result.limitReached, isTrue);
      expect(result.pairs, isNull);
    });

    test('an unpairable round reports noValidPairing instead of a rematch', () {
      final players = chessPlayers(6);
      final input = chessInput(
        players,
        rounds: [
          chessRound(1, [(1, 2, d), (3, 4, d), (5, 6, d)]),
          chessRound(2, [(1, 3, d), (2, 5, d), (4, 6, d)]),
          chessRound(3, [(1, 6, d), (2, 4, d), (3, 5, d)]),
        ],
        settings: const ChessSettings(rounds: 5),
      );
      final result = engine.generateNextRound(input);
      expect(result.success, isFalse);
      expect(result.failure!.code, ChessPairingError.noValidPairing);
      expect(result.failure!.message, contains('repeat'));
    });

    test('32 players: every round is generated quickly or explained', () {
      final watch = Stopwatch()..start();
      var input = simulate(
        chessPlayers(32),
        rounds: 10,
        seed: 32,
        settings: const ChessSettings(rounds: 31, drawSeed: 32),
      );
      var generated = input.rounds.length;
      for (var r = generated; r < 31; r++) {
        final result = engine.generateNextRound(input);
        if (!result.success) {
          expect(result.failure!.code, ChessPairingError.noValidPairing);
          break;
        }
        generated++;
        input = chessInput(
          input.players,
          rounds: [...input.rounds, withOutcomes(result.round!, (_) => d)],
          settings: input.settings,
        );
      }
      watch.stop();
      expect(generated, greaterThanOrEqualTo(10));
      expect(watch.elapsed, lessThan(const Duration(seconds: 20)));
      expect(pairsOf(input.rounds), hasLength(input.rounds.length * 16));
    });
  });

  test('31 and 32 players to the round limit stay fast (stress)', () {
    for (final count in [31, 32]) {
      final watch = Stopwatch()..start();
      var input = chessInput(
        chessPlayers(count),
        settings: ChessSettings(
          rounds: ChessSettings.maxRounds(count),
          drawSeed: count,
        ),
      );
      var slowest = Duration.zero;
      var seed = 0;
      while (input.rounds.length < input.settings.rounds) {
        final round = Stopwatch()..start();
        final result = engine.generateNextRound(input);
        round.stop();
        if (round.elapsed > slowest) slowest = round.elapsed;
        if (!result.success) {
          expect(result.failure!.code, ChessPairingError.noValidPairing);
          break;
        }
        seed++;
        input = chessInput(
          input.players,
          rounds: [
            ...input.rounds,
            withOutcomes(
              result.round!,
              (board) => const [w, d, b][(board.board * 7 + seed) % 3],
            ),
          ],
          settings: input.settings,
        );
      }
      watch.stop();
      expect(
        pairsOf(input.rounds),
        hasLength(input.rounds.length * (count ~/ 2)),
      );
      expect(slowest, lessThan(const Duration(seconds: 5)), reason: '$count');
      // ignore: avoid_print
      print(
        '$count players: ${input.rounds.length} rounds in ${watch.elapsedMilliseconds} ms (slowest round ${slowest.inMilliseconds} ms)',
      );
    }
  });

  group('byes', () {
    test('the bye goes to the lowest-scored player without a bye', () {
      final players = chessPlayers(5);
      final input = chessInput(
        players,
        rounds: [
          chessRound(1, [(1, 2, w), (3, 4, w)], bye: 5),
        ],
        settings: const ChessSettings(rounds: 3),
      );
      final round = engine.generateNextRound(input).round!;
      // 2 and 4 have 0 points and no bye; 4 is ranked lower.
      expect([2, 4], contains(round.bye!.whitePlayerId));
      expect(round.bye!.whitePlayerId, isNot(5));
    });

    test('a second bye is only given when unavoidable, with a reason', () {
      final players = chessPlayers(5);
      final input = chessInput(
        players,
        rounds: [
          chessRound(1, [(2, 3, d), (4, 5, d)], bye: 1),
          chessRound(2, [(1, 4, d), (3, 5, d)], bye: 2),
          chessRound(3, [(1, 3, d), (2, 4, d)], bye: 5),
        ],
        settings: const ChessSettings(rounds: 5),
      );
      final result = engine.generateNextRound(input);
      expect(result.success, isTrue);
      final bye = result.round!.bye!.whitePlayerId;
      expect([1, 2, 5], contains(bye), reason: '3 and 4 cannot rest');
      expect(result.notes.single, contains('another bye'));
      expect(pairsOf([...input.rounds, result.round!]), hasLength(8));
    });

    test('a bye is worth one point and is not a win', () {
      final input = chessInput(
        chessPlayers(3),
        rounds: [
          chessRound(1, [(1, 2, w)], bye: 3),
        ],
      );
      final rows = ChessStandingsService.calculate(input);
      final bye = rows.singleWhere((row) => row.player.id == 3);
      expect(bye.points, 1);
      expect(bye.wins, 0);
      expect(bye.byes, 1);
      expect(bye.played, 0);
    });
  });

  group('starting order', () {
    test('Elo seeding: top half meets bottom half, unrated last', () {
      final players = chessPlayers(
        8,
        elo: [1500, 2200, null, 1800, 2000, null, 1900, 2100],
      );
      const settings = ChessSettings(
        rounds: 3,
        pairingMode: ChessPairingMode.elo,
        drawSeed: 11,
      );
      final order = ChessEloService.startingOrder(players, settings);
      expect(order.take(6).map((p) => p.elo), [
        2200,
        2100,
        2000,
        1900,
        1800,
        1500,
      ]);
      expect(order.skip(6).every((p) => p.elo == null), isTrue);
      final round = engine
          .generateNextRound(chessInput(players, settings: settings))
          .round!;
      final seeds = [for (final p in order) p.id];
      for (var i = 0; i < 4; i++) {
        expect(round.boards[i].playerIds.toSet(), {seeds[i], seeds[i + 4]});
      }
      // Board 1: top seed white; colours alternate down the boards.
      expect(round.boards[0].whitePlayerId, seeds[0]);
      expect(round.boards[1].blackPlayerId, seeds[1]);
    });

    test('random draw is reproducible and ignores Elo', () {
      final players = chessPlayers(10, elo: List.generate(10, (i) => 1000 + i));
      const one = ChessSettings(rounds: 3, drawSeed: 42);
      final a = ChessEloService.startingOrder(players, one);
      final again = ChessEloService.startingOrder(players, one);
      expect(a.map((p) => p.id), again.map((p) => p.id));
      final other = ChessEloService.startingOrder(
        players,
        one.copyWith(drawSeed: 43),
      );
      expect(a.map((p) => p.id), isNot(other.map((p) => p.id)));
      expect(
        a.map((p) => p.elo).toList(),
        isNot(List.generate(10, (i) => 1009 - i)),
      );
      final round1 = engine
          .generateNextRound(chessInput(players, settings: one))
          .round!;
      final round1Again = engine
          .generateNextRound(chessInput(players, settings: one))
          .round!;
      expect(
        round1.boards.map((x) => x.playerIds),
        round1Again.boards.map((x) => x.playerIds),
      );
    });

    test('invalid Elo values are rejected', () {
      expect(ChessSettings.validateElo(null), isNull);
      expect(ChessSettings.validateElo(1500), isNull);
      expect(ChessSettings.validateElo(99), isNotNull);
      expect(ChessSettings.validateElo(3501), isNotNull);
      expect(ChessSettings.parseElo('abc').$2, isNotNull);
      expect(ChessSettings.parseElo('').$1, isNull);
      expect(ChessSettings.parseElo(' 1850 ').$1, 1850);
    });
  });
}
