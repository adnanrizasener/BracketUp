import '../../../data/chess_integration.dart';

/// Structural rules shared by the engine and every store. Returns a message
/// for the first problem found, or null when the data is valid.
abstract final class ChessRoundValidation {
  static String? history(List<int> playerIds, List<ChessRoundData> rounds) {
    final roster = playerIds.toSet();
    if (roster.length != playerIds.length) {
      return 'A player appears twice in the tournament roster.';
    }
    final met = <(int, int)>{};
    for (var index = 0; index < rounds.length; index++) {
      final round = rounds[index];
      if (round.number != index + 1) {
        return 'Rounds must be numbered consecutively from 1.';
      }
      final error = _round(roster, round);
      if (error != null) return error;
      for (final game in round.games) {
        final key = _pairKey(game.whitePlayerId, game.blackPlayerId!);
        if (!met.add(key)) {
          return 'Round ${round.number} repeats a pairing from an earlier round.';
        }
      }
    }
    return null;
  }

  /// Rules for appending [round] after the saved [input] rounds.
  static String? newRound(ChessTournamentInput input, ChessRoundData round) {
    if (input.finished) return 'This tournament is completed.';
    final previous = history(input.playerIds, input.rounds);
    if (previous != null) return previous;
    if (input.rounds.any((saved) => !saved.complete)) {
      return 'Enter every result of the current round before generating the next round.';
    }
    if (round.number != input.rounds.length + 1) {
      return 'Round ${input.rounds.length + 1} is the next round.';
    }
    if (round.number > input.settings.rounds) {
      return 'All ${input.settings.rounds} rounds have been generated.';
    }
    if (round.games.any((game) => game.outcome != null)) {
      return 'A new round cannot contain results.';
    }
    return history(input.playerIds, [...input.rounds, round]);
  }

  /// Rules for changing results of a saved round.
  static String? results(
    ChessTournamentInput input,
    int roundNumber,
    Map<int, ChessOutcome?> results,
  ) {
    if (input.finished) {
      return 'This tournament is completed. Results are read-only.';
    }
    final round = input.rounds
        .where((r) => r.number == roundNumber)
        .firstOrNull;
    if (round == null) return 'Round $roundNumber does not exist.';
    final later = input.rounds.any((r) => r.number > roundNumber);
    for (final entry in results.entries) {
      final board = round.boards.where((b) => b.board == entry.key).firstOrNull;
      if (board == null) return 'Board ${entry.key} does not exist.';
      if (board.isBye) return 'A bye has no result to enter.';
      if (entry.value == ChessOutcome.bye) return 'Choose 1–0, ½–½ or 0–1.';
      if (entry.value == null && later) {
        return 'Round $roundNumber results cannot be cleared after the next round was generated.';
      }
    }
    return null;
  }

  static String? _round(Set<int> roster, ChessRoundData round) {
    final seen = <int>{};
    final boards = <int>{};
    var byes = 0;
    for (final board in round.boards) {
      if (board.board < 1 || !boards.add(board.board)) {
        return 'Round ${round.number} has invalid board numbers.';
      }
      for (final id in board.playerIds) {
        if (!roster.contains(id)) {
          return 'Round ${round.number} contains a player from another tournament.';
        }
        if (!seen.add(id)) {
          return 'A player appears more than once in round ${round.number}.';
        }
      }
      if (board.isBye) {
        byes++;
        if (board.outcome != ChessOutcome.bye) {
          return 'A bye must be recorded as a bye.';
        }
      } else if (board.outcome == ChessOutcome.bye) {
        return 'Only an unpaired player can receive a bye.';
      }
    }
    if (boards.length != round.boards.length ||
        (boards.isNotEmpty &&
            boards.reduce((a, b) => a > b ? a : b) != boards.length)) {
      return 'Round ${round.number} board numbers must run from 1.';
    }
    if (seen.length != roster.length) {
      return 'Every player must be paired or receive the bye in round ${round.number}.';
    }
    if (byes != (roster.length.isOdd ? 1 : 0)) {
      return 'Round ${round.number} must have ${roster.length.isOdd ? 'exactly one bye' : 'no bye'}.';
    }
    return null;
  }

  static (int, int) _pairKey(int a, int b) => a < b ? (a, b) : (b, a);
}
