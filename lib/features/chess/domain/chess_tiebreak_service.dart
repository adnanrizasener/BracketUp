import 'chess_standings_service.dart';

/// Tie-breaks used by BracketUp. They follow the common definitions but are
/// NOT claimed to be equivalent to the official FIDE calculation:
///
/// * Buchholz: sum of the current total points of every opponent actually
///   played (completed games only). A bye adds nothing: no virtual opponent is
///   used. Unplayed (pending) games add nothing.
/// * Sonneborn-Berger: for every completed game, the opponent's current total
///   points for a win, half of them for a draw, nothing for a loss. A bye adds
///   nothing.
///
/// Opponent totals include points the opponent received from byes, because
/// they are part of the opponent's tournament score.
abstract final class ChessTiebreakService {
  static void apply(Map<int, ChessStanding> rows) {
    for (final row in rows.values) {
      var buchholz = 0;
      var sonneborn = 0;
      for (final (opponent, result) in row.games) {
        final opponentHalf = rows[opponent]?.pointsHalf ?? 0;
        buchholz += opponentHalf;
        // Quarter points: a win adds 2x the opponent's half points, a draw 1x.
        if (result == ChessStandingsService.winHalf) {
          sonneborn += opponentHalf * 2;
        } else if (result == ChessStandingsService.drawHalf) {
          sonneborn += opponentHalf;
        }
      }
      row.buchholzHalf = buchholz;
      row.sonnebornBergerQuarter = sonneborn;
    }
  }
}
