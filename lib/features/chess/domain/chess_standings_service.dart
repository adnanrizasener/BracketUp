import '../../../data/chess_integration.dart';
import 'chess_elo_service.dart';
import 'chess_tiebreak_service.dart';

/// One player's derived results. Points are kept in half points so that all
/// comparisons are exact (1 = 2, ½ = 1, 0 = 0).
class ChessStanding {
  ChessStanding(this.player);
  final ChessPlayer player;
  int rank = 0;
  int startingRank = 0;
  int pointsHalf = 0;
  int wins = 0;
  int draws = 0;
  int losses = 0;
  int byes = 0;

  /// Buchholz in half points, Sonneborn-Berger in quarter points.
  int buchholzHalf = 0;
  int sonnebornBergerQuarter = 0;

  /// Opponents of completed games, with this player's result (2/1/0 half
  /// points), in round order.
  final List<(int opponent, int resultHalf)> games = [];

  int get played => wins + draws + losses;
  double get points => pointsHalf / 2;
  double get buchholz => buchholzHalf / 2;
  double get sonnebornBerger => sonnebornBergerQuarter / 4;

  int tieBreakValue(ChessTieBreak tieBreak) => switch (tieBreak) {
    // Same unit (quarter points) for both so the comparison is uniform.
    ChessTieBreak.buchholz => buchholzHalf * 2,
    ChessTieBreak.sonnebornBerger => sonnebornBergerQuarter,
  };
}

String formatChessPoints(double value) {
  if (value == value.roundToDouble()) return value.toStringAsFixed(1);
  final text = value.toStringAsFixed(2);
  return text.endsWith('0') ? text.substring(0, text.length - 1) : text;
}

abstract final class ChessStandingsService {
  static const winHalf = 2;
  static const drawHalf = 1;
  static const lossHalf = 0;

  /// A bye is worth one point (the win value) but is not a win.
  static const byeHalf = 2;

  /// Points per player (half points) from completed boards and byes only.
  static Map<int, int> pointsHalf(
    Iterable<int> playerIds,
    List<ChessRoundData> rounds,
  ) {
    final points = {for (final id in playerIds) id: 0};
    for (final round in rounds) {
      for (final board in round.boards) {
        final outcome = board.outcome;
        if (outcome == null) continue;
        if (board.isBye) {
          if (outcome == ChessOutcome.bye) {
            points[board.whitePlayerId] =
                (points[board.whitePlayerId] ?? 0) + byeHalf;
          }
          continue;
        }
        final (white, black) = resultHalf(outcome);
        points[board.whitePlayerId] =
            (points[board.whitePlayerId] ?? 0) + white;
        points[board.blackPlayerId!] =
            (points[board.blackPlayerId!] ?? 0) + black;
      }
    }
    return points;
  }

  static (int white, int black) resultHalf(ChessOutcome outcome) =>
      switch (outcome) {
        ChessOutcome.whiteWin => (winHalf, lossHalf),
        ChessOutcome.draw => (drawHalf, drawHalf),
        ChessOutcome.blackWin => (lossHalf, winHalf),
        ChessOutcome.bye => (byeHalf, 0),
      };

  /// Full standings, recalculated from scratch every time (results may change).
  ///
  /// Order: points, then the selected tie-breaks in their selected order, then
  /// the starting rank (Elo or draw), then player ID. Ranks are 1..N with no
  /// shared places, so the order is always deterministic.
  static List<ChessStanding> calculate(ChessTournamentInput input) {
    final rows = {
      for (final player in input.players) player.id: ChessStanding(player),
    };
    final start = ChessEloService.startingOrder(input.players, input.settings);
    for (var i = 0; i < start.length; i++) {
      rows[start[i].id]!.startingRank = i + 1;
    }
    final ordered = [...input.rounds]
      ..sort((a, b) => a.number.compareTo(b.number));
    for (final round in ordered) {
      for (final board in round.boards) {
        final outcome = board.outcome;
        if (outcome == null) continue;
        if (board.isBye) {
          final row = rows[board.whitePlayerId];
          if (row == null || outcome != ChessOutcome.bye) continue;
          row.byes++;
          row.pointsHalf += byeHalf;
          continue;
        }
        final white = rows[board.whitePlayerId];
        final black = rows[board.blackPlayerId!];
        if (white == null || black == null) continue;
        final (w, b) = resultHalf(outcome);
        _record(white, black.player.id, w);
        _record(black, white.player.id, b);
      }
    }
    ChessTiebreakService.apply(rows);
    final list = rows.values.toList()
      ..sort((a, b) {
        var order = b.pointsHalf.compareTo(a.pointsHalf);
        for (final tieBreak in input.settings.tieBreaks) {
          if (order != 0) break;
          order = b
              .tieBreakValue(tieBreak)
              .compareTo(a.tieBreakValue(tieBreak));
        }
        if (order == 0) order = a.startingRank.compareTo(b.startingRank);
        if (order == 0) order = a.player.id.compareTo(b.player.id);
        return order;
      });
    for (var i = 0; i < list.length; i++) {
      list[i].rank = i + 1;
    }
    return list;
  }

  static void _record(ChessStanding row, int opponent, int half) {
    row.pointsHalf += half;
    row.games.add((opponent, half));
    if (half == winHalf) {
      row.wins++;
    } else if (half == drawHalf) {
      row.draws++;
    } else {
      row.losses++;
    }
  }
}
