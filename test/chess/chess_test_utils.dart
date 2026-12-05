import 'dart:math' as math;

import 'package:bracketup/data/chess_integration.dart';
import 'package:bracketup/features/chess/domain/chess_round_validation.dart';
import 'package:bracketup/features/chess/domain/swiss_engine.dart';
import 'package:flutter_test/flutter_test.dart';

List<ChessPlayer> chessPlayers(int count, {List<int?>? elo}) => [
  for (var i = 0; i < count; i++)
    ChessPlayer(id: i + 1, name: 'P${i + 1}', elo: elo?[i]),
];

ChessTournamentInput chessInput(
  List<ChessPlayer> players, {
  List<ChessRoundData> rounds = const [],
  ChessSettings? settings,
  bool finished = false,
}) => ChessTournamentInput(
  tournamentId: 1,
  players: players,
  rounds: rounds,
  settings:
      settings ??
      ChessSettings(
        rounds: ChessSettings.maxRounds(players.length),
        drawSeed: 3,
      ),
  revision: rounds.length,
  finished: finished,
);

ChessRoundData withOutcomes(
  ChessRoundData round,
  ChessOutcome Function(ChessBoardData board) outcome,
) => ChessRoundData(
  number: round.number,
  boards: [
    for (final board in round.boards)
      board.isBye ? board : board.withOutcome(outcome(board)),
  ],
);

/// Builds a round from explicit (white, black) games and an optional bye.
ChessRoundData chessRound(
  int number,
  List<(int, int, ChessOutcome?)> games, {
  int? bye,
}) => ChessRoundData(
  number: number,
  boards: [
    for (var i = 0; i < games.length; i++)
      ChessBoardData(
        board: i + 1,
        whitePlayerId: games[i].$1,
        blackPlayerId: games[i].$2,
        outcome: games[i].$3,
      ),
    if (bye != null)
      ChessBoardData(
        board: games.length + 1,
        whitePlayerId: bye,
        outcome: ChessOutcome.bye,
      ),
  ],
);

/// Generates and plays [rounds] rounds with seeded random results, checking
/// every generated round against the shared structural rules.
ChessTournamentInput simulate(
  List<ChessPlayer> players, {
  required int rounds,
  ChessSettings? settings,
  int seed = 1,
  SwissEngine engine = const SwissEngine(),
}) {
  final random = math.Random(seed);
  var input = chessInput(
    players,
    settings: settings ?? ChessSettings(rounds: rounds, drawSeed: seed),
  );
  for (var r = 0; r < rounds; r++) {
    final result = engine.generateNextRound(input);
    expect(result.success, isTrue, reason: '${result.failure}');
    final round = result.round!;
    expect(ChessRoundValidation.newRound(input, round), isNull);
    final played = withOutcomes(
      round,
      (_) => const [
        ChessOutcome.whiteWin,
        ChessOutcome.draw,
        ChessOutcome.blackWin,
      ][random.nextInt(3)],
    );
    input = chessInput(
      players,
      rounds: [...input.rounds, played],
      settings: input.settings,
    );
  }
  return input;
}

Set<(int, int)> pairsOf(List<ChessRoundData> rounds) => {
  for (final round in rounds)
    for (final game in round.games)
      game.whitePlayerId < game.blackPlayerId!
          ? (game.whitePlayerId, game.blackPlayerId!)
          : (game.blackPlayerId!, game.whitePlayerId),
};
